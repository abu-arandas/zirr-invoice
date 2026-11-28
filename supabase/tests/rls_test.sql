-- Row-level security and the invoice rules. Runs as the API's own role, since a superuser skips RLS.
-- Two companies, A (Ahmad) and B (Basma): neither can see or change the other's records, nobody can read the
-- JoFotara keys, and a cleared invoice never changes.

insert into auth.users (id) values ('11111111-1111-1111-1111-111111111111'), ('22222222-2222-2222-2222-222222222222');

do $$
declare
  open_tables text := (select string_agg(tablename, ', ') from pg_tables where schemaname = 'public' and not rowsecurity);
begin
  assert open_tables is null, 'tables without row-level security: ' || open_tables;
end $$;

-- ------------------------------------------------ A makes a company, a customer, an item and an invoice
set role authenticated;
set request.jwt.sub = '11111111-1111-1111-1111-111111111111';

select id from public.create_company('Ahmad Trading', '123456789', '1') \gset a_
select set_config('test.a_id', :'a_id', false) \g /dev/null
insert into public.customers (company_id, name, id_type, id_number) values (:'a_id', 'Customer One', 'TN', '987654321');
insert into public.items (company_id, name, unit_price) values (:'a_id', 'Consulting hour', 50);
insert into public.invoices (company_id, customer_id) select :'a_id', id from public.customers;
select id as inv from public.invoices \gset a_
insert into public.invoice_lines (invoice_id, company_id, position, description, quantity, unit_price, discount)
  values (:'a_inv', :'a_id', 1, 'Consulting', 3, 50, 10), (:'a_inv', :'a_id', 2, 'Travel', 1, 20.5, 0);

do $$
declare
  inv public.invoices := (select i from public.invoices i);
begin
  assert (select role from public.company_members) = 'owner', 'the maker owns the company';
  assert inv.number = 'INV-000001' and inv.counter = 1, 'the first invoice is INV-000001, got ' || inv.number;
  assert inv.subtotal = 170.5, 'subtotal is 3 x 50 + 20.5, got ' || inv.subtotal;
  assert inv.discount_total = 10, 'discount total is 10';
  assert inv.tax_total = 25.68, 'tax is 16% of 160.5, got ' || inv.tax_total;
  assert inv.total = 186.18, 'total is 160.5 + 25.68, got ' || inv.total;
  assert inv.status = 'draft', 'a new invoice is a draft';
end $$;

-- The app cannot set the status, totals or JoFotara's answer.
do $$
begin
  begin
    update public.invoices set status = 'cleared';
    raise exception 'set an invoice''s status from the app';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.invoices set total = 1;
    raise exception 'set an invoice''s total from the app';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.companies set jofotara_linked = true;
    raise exception 'set the JoFotara flag from the app';
  exception when insufficient_privilege then null;
  end;
  begin
    perform * from public.jofotara_links;
    raise exception 'read the JoFotara keys from the app';
  exception when insufficient_privilege then null;
  end;
end $$;

-- ------------------------------------------------ B sees and changes none of it
set request.jwt.sub = '22222222-2222-2222-2222-222222222222';
select id from public.create_company('Basma Labs', '555555555', '2') \gset b_

do $$
declare
  changed int;
begin
  assert (select count(*) from public.companies) = 1, 'sees another company';
  assert (select count(*) from public.customers) = 0, 'sees another company''s customers';
  assert (select count(*) from public.items) = 0, 'sees another company''s items';
  assert (select count(*) from public.invoices) = 0, 'sees another company''s invoices';
  assert (select count(*) from public.invoice_lines) = 0, 'sees another company''s invoice lines';
  assert (select count(*) from public.company_members) = 1, 'sees another company''s people';
  update public.customers set name = 'Taken';
  get diagnostics changed = row_count;
  assert changed = 0, 'changed another company''s customers';
  delete from public.invoices;
  get diagnostics changed = row_count;
  assert changed = 0, 'deleted another company''s invoices';
end $$;

do $$
begin
  insert into public.customers (company_id, name) values (current_setting('test.a_id')::uuid, 'Planted');
  raise exception 'added a customer to another company';
exception when insufficient_privilege then null;
end $$;

-- ------------------------------------------------ JoFotara clears A's invoice (the Edge Function, as the service role)
reset role;
update public.invoices set status = 'cleared', jofotara_qr = 'qr', submitted_at = now() where id = :'a_inv';

set role authenticated;
set request.jwt.sub = '11111111-1111-1111-1111-111111111111';

do $$
begin
  begin
    update public.invoices set note = 'changed' where status = 'cleared';
    raise exception 'changed a cleared invoice';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.invoice_lines set quantity = 9;
    raise exception 'changed a cleared invoice''s lines';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.invoices where status = 'cleared';
    -- the policy keeps cleared invoices out of reach, so nothing is deleted
    assert (select count(*) from public.invoices where status = 'cleared') = 1, 'deleted a cleared invoice';
  end;
end $$;

-- A credit invoice for part of it is fine; credits beyond the original are refused.
insert into public.invoices (company_id, kind, original_id, return_reason, customer_id)
  select company_id, 'credit', id, 'Returned one hour', customer_id from public.invoices where id = :'a_inv';
select id as crn from public.invoices where kind = 'credit' \gset a_
insert into public.invoice_lines (invoice_id, company_id, position, description, quantity, unit_price)
  values (:'a_crn', :'a_id', 1, 'Consulting', 1, 50);

do $$
begin
  assert (select number from public.invoices where kind = 'credit') = 'CRN-000002', 'credit invoices share the counter';
  assert (select total from public.invoices where kind = 'credit') = 58, 'credit total is 50 + 16%';
  begin
    insert into public.invoice_lines (invoice_id, company_id, position, description, quantity, unit_price)
      select id, company_id, 2, 'Too much', 10, 50 from public.invoices where kind = 'credit';
    set constraints all immediate;
    raise exception 'credited more than the invoice';
  exception when check_violation then null;
  end;
end $$;

-- ------------------------------------------------ signed-out visitors get nothing
reset role;
set role anon;

do $$
begin
  perform count(*) from public.invoices;
  raise exception 'signed-out visitors can read invoices';
exception when insufficient_privilege then null;
end $$;

reset role;
