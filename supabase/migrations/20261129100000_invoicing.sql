-- Zirr Invoice: what JoFotara needs to know about a company, its customers, items, invoices and credit invoices.
--
-- Every Zirr product shares one Supabase project and one login (zirr-starter docs/PLATFORM.md). The company, its
-- people and its subscription come from the shared `zirr` core (20261129000000_zirr_core.sql); everything Zirr Invoice
-- adds lives in the `invoice` schema. Every policy checks zirr.can_use(company_id, 'invoice'): the signed-in person
-- belongs to the company and its Zirr Invoice subscription is open. JoFotara keys live in a table no app role can
-- read; only the Edge Functions, with the service role, use them.

create schema if not exists invoice;
grant usage on schema invoice to authenticated, service_role;
alter default privileges in schema invoice grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema invoice grant all on tables to service_role;

-- ---------------------------------------------------------------- the company, as JoFotara knows it

-- Name, tax number, phone and address belong to the company in zirr.companies, for every product. What only
-- invoicing needs is kept here, one row per company that runs Zirr Invoice.
create table invoice.company_settings (
  company_id uuid primary key references zirr.companies on delete cascade,
  -- The income-source sequence (تسلسل مصدر الدخل) the invoices are issued under.
  income_source text not null check (income_source ~ '^[0-9]{1,15}$'),
  -- Set by the invoice-invoice-jofotara-link Edge Function once a Client ID and Secret Key are stored.
  jofotara_linked boolean not null default false,
  created_at timestamptz not null default now()
);

alter table invoice.company_settings enable row level security;
create policy "company_settings: members read" on invoice.company_settings
  for select to authenticated using (zirr.can_use(company_id, 'invoice'));
-- Changed through create_company, add_to_company and update_company, never by a direct write.
revoke insert, update, delete on invoice.company_settings from authenticated;

-- The seller: one row per company the signed-in person invoices for. Reads through the policies of both tables.
create view invoice.companies with (security_invoker = true) as
  select c.id, c.name, c.tax_number, s.income_source, c.phone, c.address, s.jofotara_linked, c.created_at
  from zirr.companies c join invoice.company_settings s on s.company_id = c.id;

revoke insert, update, delete on invoice.companies from authenticated;

-- Makes a company with the signed-in person as its owner and starts its Zirr Invoice trial, in one step.
create function invoice.create_company(name text, tax_number text, income_source text, phone text default null, address text default null)
returns setof invoice.companies
language plpgsql security definer set search_path = '' as $$
declare
  made zirr.companies;
begin
  if coalesce(trim(create_company.tax_number), '') = '' then
    raise exception 'JoFotara needs the company''s tax number' using errcode = '23514';
  end if;
  made := zirr.create_company(create_company.name, 'invoice', create_company.tax_number, create_company.phone, create_company.address);
  insert into invoice.company_settings (company_id, income_source) values (made.id, trim(create_company.income_source));
  return query select * from invoice.companies where id = made.id;
end $$;

-- Starts Zirr Invoice for a company that already runs another Zirr product: same company, same people, no move.
create function invoice.add_to_company(company uuid, income_source text)
returns setof invoice.companies
language plpgsql security definer set search_path = '' as $$
begin
  if (select tax_number from zirr.companies where id = company) is null then
    raise exception 'JoFotara needs the company''s tax number' using errcode = '23514';
  end if;
  perform zirr.add_product(company, 'invoice');
  insert into invoice.company_settings (company_id, income_source) values (company, trim(add_to_company.income_source))
    on conflict (company_id) do nothing;
  return query select * from invoice.companies where id = company;
end $$;

-- Saves the seller's details. Owners and admins only; the JoFotara flag is the Edge Function's.
create function invoice.update_company(
  id uuid, name text, tax_number text, income_source text, phone text default null, address text default null
) returns setof invoice.companies
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not zirr.is_owner(update_company.id, true) then
    raise exception 'only an owner or admin changes the company' using errcode = '42501';
  end if;
  update zirr.companies set name = trim(update_company.name), tax_number = trim(update_company.tax_number),
    phone = nullif(trim(update_company.phone), ''), address = nullif(trim(update_company.address), '')
    where zirr.companies.id = update_company.id;
  update invoice.company_settings set income_source = trim(update_company.income_source)
    where company_id = update_company.id;
  return query select * from invoice.companies c where c.id = update_company.id;
end $$;

revoke all on function invoice.create_company, invoice.add_to_company, invoice.update_company from public, anon;
grant execute on function invoice.create_company, invoice.add_to_company, invoice.update_company to authenticated;

-- ---------------------------------------------------------------- JoFotara keys: no app role can read them

create table invoice.jofotara_links (
  company_id uuid primary key references zirr.companies on delete cascade,
  client_id text not null,
  secret_key text not null,
  linked_by uuid references auth.users on delete set null,
  linked_at timestamptz not null default now()
);

alter table invoice.jofotara_links enable row level security;
-- No policies on purpose, and no grants: only the service role (the Edge Functions) reaches this table.
revoke all on invoice.jofotara_links from anon, authenticated;

-- ---------------------------------------------------------------- customers and items

create table invoice.customers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references zirr.companies on delete cascade,
  name text not null check (length(trim(name)) between 1 and 200),
  -- How JoFotara identifies the buyer: national number (NIN), personal number (PN) or tax number (TN).
  id_type text not null default 'TN' check (id_type in ('NIN', 'PN', 'TN')),
  id_number text check (id_number is null or id_number ~ '^[0-9]{1,20}$'),
  phone text check (phone is null or phone ~ '^[0-9]{9,14}$'),
  postal_code text check (postal_code is null or length(postal_code) <= 5),
  -- ISO 3166-2 governorate code, such as JO-AM (Amman).
  city_code text check (city_code is null or city_code ~ '^JO-[A-Z]{2}$'),
  created_at timestamptz not null default now()
);

create index customers_company_name on invoice.customers (company_id, name);

create table invoice.items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references zirr.companies on delete cascade,
  name text not null check (length(trim(name)) between 1 and 200),
  unit_price numeric(14, 3) not null check (unit_price >= 0),
  -- S: general sales tax at tax_rate; Z: exempt; O: zero-rated.
  tax_category text not null default 'S' check (tax_category in ('S', 'Z', 'O')),
  tax_rate numeric(5, 2) not null default 16 check (tax_rate between 0 and 100),
  created_at timestamptz not null default now(),
  check (tax_category = 'S' or tax_rate = 0)
);

create index items_company_name on invoice.items (company_id, name);

alter table invoice.customers enable row level security;
alter table invoice.items enable row level security;

create policy "customers: members read" on invoice.customers for select to authenticated using (zirr.can_use(company_id, 'invoice'));
create policy "customers: members add" on invoice.customers for insert to authenticated with check (zirr.can_use(company_id, 'invoice'));
create policy "customers: members change" on invoice.customers
  for update to authenticated using (zirr.can_use(company_id, 'invoice')) with check (zirr.can_use(company_id, 'invoice'));
create policy "customers: members delete" on invoice.customers for delete to authenticated using (zirr.can_use(company_id, 'invoice'));

create policy "items: members read" on invoice.items for select to authenticated using (zirr.can_use(company_id, 'invoice'));
create policy "items: members add" on invoice.items for insert to authenticated with check (zirr.can_use(company_id, 'invoice'));
create policy "items: members change" on invoice.items
  for update to authenticated using (zirr.can_use(company_id, 'invoice')) with check (zirr.can_use(company_id, 'invoice'));
create policy "items: members delete" on invoice.items for delete to authenticated using (zirr.can_use(company_id, 'invoice'));

-- ---------------------------------------------------------------- invoices

create table invoice.invoices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references zirr.companies on delete cascade,
  -- The invoice counter (ICV): 1, 2, 3... per company, set by a trigger. The invoice number is made from it.
  counter integer not null,
  number text not null,
  -- The UUID sent to JoFotara: made once, and the same on every retry so an invoice is never cleared twice.
  uuid uuid not null default gen_random_uuid() unique,
  kind text not null default 'invoice' check (kind in ('invoice', 'credit')),
  customer_id uuid references invoice.customers on delete restrict,
  payment text not null default 'receivable' check (payment in ('cash', 'receivable')),
  issue_date date not null default current_date,
  note text check (note is null or length(note) <= 1000),
  -- A credit invoice points at the invoice it corrects and says why.
  original_id uuid references invoice.invoices on delete restrict,
  return_reason text check (return_reason is null or length(return_reason) <= 300),
  -- Totals in JOD, kept by a trigger from the lines.
  subtotal numeric(14, 3) not null default 0,
  discount_total numeric(14, 3) not null default 0,
  tax_total numeric(14, 3) not null default 0,
  total numeric(14, 3) not null default 0,
  -- draft: being written. ready: checked and waiting for the JoFotara link. cleared / rejected: JoFotara's answer.
  status text not null default 'draft' check (status in ('draft', 'ready', 'cleared', 'rejected')),
  jofotara_qr text,
  jofotara_uuid text,
  jofotara_message text,
  submitted_at timestamptz,
  created_by uuid default auth.uid() references auth.users on delete set null,
  created_at timestamptz not null default now(),
  unique (company_id, counter),
  check ((kind = 'credit') = (original_id is not null)),
  check (kind = 'invoice' or return_reason is not null)
);

create index invoices_company_created on invoice.invoices (company_id, created_at desc);
create index invoices_original on invoice.invoices (original_id) where original_id is not null;

create table invoice.invoice_lines (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references invoice.invoices on delete cascade,
  company_id uuid not null references zirr.companies on delete cascade,
  position integer not null,
  description text not null check (length(trim(description)) between 1 and 300),
  quantity numeric(14, 3) not null check (quantity > 0),
  unit_price numeric(14, 3) not null check (unit_price >= 0),
  discount numeric(14, 3) not null default 0 check (discount >= 0),
  tax_category text not null default 'S' check (tax_category in ('S', 'Z', 'O')),
  tax_rate numeric(5, 2) not null default 16 check (tax_rate between 0 and 100),
  -- Line amounts, rounded to fils (3 decimals) the way JoFotara checks them.
  net numeric(14, 3) generated always as (round(quantity * unit_price - discount, 3)) stored,
  tax numeric(14, 3) generated always as (round(round(quantity * unit_price - discount, 3) * tax_rate / 100, 3)) stored,
  check (tax_category = 'S' or tax_rate = 0),
  check (discount <= quantity * unit_price),
  unique (invoice_id, position)
);

create index invoice_lines_invoice on invoice.invoice_lines (invoice_id, position);

-- Numbers each new invoice: counter = the company's last + 1, number = INV-000001 or CRN-000001.
create function invoice.number_invoice() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.company_id::text, 0));
  select coalesce(max(counter), 0) + 1 into new.counter from invoice.invoices where company_id = new.company_id;
  new.number := (case when new.kind = 'credit' then 'CRN-' else 'INV-' end) || lpad(new.counter::text, 6, '0');
  return new;
end $$;

create trigger invoices_number before insert on invoice.invoices for each row execute function invoice.number_invoice();

-- A cleared invoice is a tax document: it never changes and is never deleted. A credit invoice corrects it.
create function invoice.guard_invoice() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if old.status <> 'draft' then raise exception 'only a draft invoice can be deleted' using errcode = '42501'; end if;
    return old;
  end if;
  if old.status = 'cleared' then raise exception 'a cleared invoice cannot change' using errcode = '42501'; end if;
  return new;
end $$;

create trigger invoices_guard before update or delete on invoice.invoices for each row execute function invoice.guard_invoice();

-- Lines change until the invoice is cleared.
create function invoice.guard_invoice_lines() returns trigger
language plpgsql set search_path = '' as $$
declare
  parent uuid := coalesce(new.invoice_id, old.invoice_id);
  state text;
begin
  select status into state from invoice.invoices where id = parent;
  -- The invoice itself is being deleted (a draft): its lines go with it.
  if state is null then return coalesce(new, old); end if;
  if state = 'cleared' then raise exception 'the lines of a cleared invoice cannot change' using errcode = '42501'; end if;
  return coalesce(new, old);
end $$;

create trigger invoice_lines_guard before insert or update or delete on invoice.invoice_lines
  for each row execute function invoice.guard_invoice_lines();

-- Keeps an invoice's totals equal to the sum of its lines.
create function invoice.total_invoice() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  parent uuid := coalesce(new.invoice_id, old.invoice_id);
begin
  update invoice.invoices i set
    subtotal = t.subtotal, discount_total = t.discount_total, tax_total = t.tax_total, total = t.subtotal - t.discount_total + t.tax_total
  from (
    select coalesce(sum(round(quantity * unit_price, 3)), 0) as subtotal, coalesce(sum(discount), 0) as discount_total,
           coalesce(sum(tax), 0) as tax_total
    from invoice.invoice_lines where invoice_id = parent
  ) t
  where i.id = parent and i.status <> 'cleared';
  return null;
end $$;

create trigger invoice_lines_total after insert or update or delete on invoice.invoice_lines
  for each row execute function invoice.total_invoice();

-- A credit invoice corrects a cleared invoice of the same company, and all credits together never exceed it.
create function invoice.check_credit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  original invoice.invoices;
  credited numeric;
begin
  if new.kind <> 'credit' then return new; end if;
  select * into original from invoice.invoices where id = new.original_id;
  if original.company_id is distinct from new.company_id or original.kind <> 'invoice' then
    raise exception 'a credit invoice corrects an invoice of the same company' using errcode = '23514';
  end if;
  if original.status <> 'cleared' then raise exception 'only a cleared invoice can be credited' using errcode = '23514'; end if;
  select coalesce(sum(total), 0) into credited from invoice.invoices where original_id = new.original_id and kind = 'credit';
  if credited > original.total then
    raise exception 'credits (%) exceed the original invoice (%)', credited, original.total using errcode = '23514';
  end if;
  return new;
end $$;

create constraint trigger invoices_credit_cap after insert or update on invoice.invoices
  deferrable initially deferred for each row execute function invoice.check_credit();

alter table invoice.invoices enable row level security;
alter table invoice.invoice_lines enable row level security;

create policy "invoices: members read" on invoice.invoices for select to authenticated using (zirr.can_use(company_id, 'invoice'));
create policy "invoices: members add" on invoice.invoices for insert to authenticated with check (zirr.can_use(company_id, 'invoice'));
create policy "invoices: members change" on invoice.invoices
  for update to authenticated using (zirr.can_use(company_id, 'invoice')) with check (zirr.can_use(company_id, 'invoice'));
create policy "invoices: members delete drafts" on invoice.invoices
  for delete to authenticated using (zirr.can_use(company_id, 'invoice') and status = 'draft');

create policy "invoice_lines: members read" on invoice.invoice_lines for select to authenticated using (zirr.can_use(company_id, 'invoice'));
create policy "invoice_lines: members add" on invoice.invoice_lines
  for insert to authenticated with check (
    zirr.can_use(company_id, 'invoice') and exists (select 1 from invoice.invoices i where i.id = invoice_id and i.company_id = invoice_lines.company_id)
  );
create policy "invoice_lines: members change" on invoice.invoice_lines
  for update to authenticated using (zirr.can_use(company_id, 'invoice')) with check (zirr.can_use(company_id, 'invoice'));
create policy "invoice_lines: members delete" on invoice.invoice_lines for delete to authenticated using (zirr.can_use(company_id, 'invoice'));

-- The app writes what a person types. Numbers, totals, status and JoFotara's answer come from the database and the
-- Edge Function only.
revoke insert, update on invoice.invoices from authenticated;
grant insert (company_id, kind, customer_id, payment, issue_date, note, original_id, return_reason) on invoice.invoices to authenticated;
grant update (customer_id, payment, issue_date, note, return_reason) on invoice.invoices to authenticated;

-- The schema is not granted to anon at all, so signed-out visitors reach nothing here.
revoke all on invoice.company_settings, invoice.customers, invoice.items, invoice.invoices, invoice.invoice_lines from anon;
