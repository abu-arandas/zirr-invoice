-- Zirr Invoice fixes found in the 2026-12-02 audit. Apply after 20261129100000_invoicing.sql and record it in
-- zirr.migrations (product 'invoice'). Nothing here drops or deletes: policies are altered, functions replaced.
--
--  1. A line could be moved onto another company's invoice by changing its invoice_id (the change policy did not
--     check the invoice's company), and the totals trigger would then rewrite that invoice's totals.
--  2. An invoice could name another company's customer.
--  3. A credit invoice must keep the customer and the cash/receivable type of the invoice it corrects (JoFotara reads
--     the credit's type from the original), so neither may change.
--  4. Changing an invoice that was checked and marked `ready` left it `ready`; it goes back to `draft` until it is
--     checked again.
--  5. Saving an invoice was three requests (header, delete lines, insert lines): a failure in between lost the lines.
--     save_invoice does it in one transaction, with the caller's own rights (row-level security still applies).

-- ---------------------------------------------------------------- 1. lines stay on their own company's invoices
alter policy "invoice_lines: members change" on invoice.invoice_lines
  using (zirr.can_use(company_id, 'invoice'))
  with check (
    zirr.can_use(company_id, 'invoice') and exists (select 1 from invoice.invoices i where i.id = invoice_id and i.company_id = invoice_lines.company_id)
  );

-- ---------------------------------------------------------------- 2, 3 and 4: what an invoice row may say
create or replace function invoice.check_invoice() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  original invoice.invoices;
begin
  if new.customer_id is not null
     and not exists (select 1 from invoice.customers c where c.id = new.customer_id and c.company_id = new.company_id) then
    raise exception 'the customer belongs to another company' using errcode = '23514';
  end if;
  if new.kind = 'credit' then
    select * into original from invoice.invoices where id = new.original_id;
    if found and (new.customer_id is distinct from original.customer_id or new.payment <> original.payment) then
      raise exception 'a credit invoice keeps the customer and payment type of the invoice it corrects' using errcode = '23514';
    end if;
  end if;
  if tg_op = 'UPDATE' and old.status = 'ready' and new.status = 'ready'
     and (new.customer_id, new.payment, new.issue_date, new.note, new.return_reason)
         is distinct from (old.customer_id, old.payment, old.issue_date, old.note, old.return_reason) then
    new.status := 'draft';
  end if;
  return new;
end $$;

create trigger invoices_check before insert or update on invoice.invoices for each row execute function invoice.check_invoice();

-- Changed lines also send a `ready` invoice back to draft.
create or replace function invoice.total_invoice() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  parent uuid := coalesce(new.invoice_id, old.invoice_id);
begin
  update invoice.invoices i set
    subtotal = t.subtotal, discount_total = t.discount_total, tax_total = t.tax_total, total = t.subtotal - t.discount_total + t.tax_total,
    status = case when i.status = 'ready' then 'draft' else i.status end
  from (
    select coalesce(sum(round(quantity * unit_price, 3)), 0) as subtotal, coalesce(sum(discount), 0) as discount_total,
           coalesce(sum(tax), 0) as tax_total
    from invoice.invoice_lines where invoice_id = parent
  ) t
  where i.id = parent and i.status <> 'cleared';
  return null;
end $$;

-- Trigger functions are not for calling over the API.
revoke all on function invoice.check_invoice, invoice.total_invoice from public, anon, authenticated;

-- ---------------------------------------------------------------- 5. one save, one transaction
-- fields: customer_id, payment, issue_date (yyyy-mm-dd), note, original_id (new credit invoices), return_reason.
-- lines: [{description, quantity, unit_price, discount, tax_category, tax_rate}] in order. Returns the invoice id.
create or replace function invoice.save_invoice(id uuid, company uuid, fields jsonb, lines jsonb)
returns uuid
language plpgsql security invoker set search_path = '' as $$
#variable_conflict use_column
declare
  saved uuid := save_invoice.id;
begin
  if jsonb_typeof(save_invoice.lines) is distinct from 'array' then
    raise exception 'lines must be a list' using errcode = '22023';
  end if;
  if saved is null then
    insert into invoice.invoices (company_id, kind, customer_id, payment, issue_date, note, original_id, return_reason)
    values (
      save_invoice.company,
      case when fields->>'original_id' is null then 'invoice' else 'credit' end,
      (fields->>'customer_id')::uuid,
      coalesce(fields->>'payment', 'receivable'),
      coalesce((fields->>'issue_date')::date, current_date),
      nullif(trim(fields->>'note'), ''),
      (fields->>'original_id')::uuid,
      nullif(trim(fields->>'return_reason'), '')
    )
    returning invoice.invoices.id into saved;
  else
    update invoice.invoices set
      customer_id = (fields->>'customer_id')::uuid,
      payment = coalesce(fields->>'payment', payment),
      issue_date = coalesce((fields->>'issue_date')::date, issue_date),
      note = nullif(trim(fields->>'note'), ''),
      return_reason = coalesce(nullif(trim(fields->>'return_reason'), ''), return_reason)
    where invoice.invoices.id = saved and company_id = save_invoice.company;
    if not found then raise exception 'invoice not found' using errcode = 'P0002'; end if;
    delete from invoice.invoice_lines where invoice_id = saved;
  end if;
  insert into invoice.invoice_lines (invoice_id, company_id, position, description, quantity, unit_price, discount, tax_category, tax_rate)
  select saved, save_invoice.company, l.ord::int, trim(l.value->>'description'), (l.value->>'quantity')::numeric,
         (l.value->>'unit_price')::numeric, coalesce((l.value->>'discount')::numeric, 0), coalesce(l.value->>'tax_category', 'S'),
         coalesce((l.value->>'tax_rate')::numeric, 16)
  from jsonb_array_elements(save_invoice.lines) with ordinality as l(value, ord);
  return saved;
end $$;

revoke all on function invoice.save_invoice from public, anon;
grant execute on function invoice.save_invoice to authenticated;
