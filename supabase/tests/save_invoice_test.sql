-- The 2026-12-02 fixes (20261202000000_invoice_fixes.sql): save_invoice in one step, lines and customers stay
-- inside their company, credit invoices keep the original's customer and type, and a changed `ready` invoice is a
-- draft again. Two new companies, C (Caro) and D (Dana), so earlier tests' rows do not matter.

reset role;
insert into auth.users (id) values ('33333333-3333-3333-3333-333333333333'), ('44444444-4444-4444-4444-444444444444');

set role authenticated;
set request.jwt.sub = '44444444-4444-4444-4444-444444444444';
select id from invoice.create_company('Dana Supplies', '777777777', '1') \gset d_
select set_config('test.d_id', :'d_id', false) \gset ignore_
insert into invoice.customers (company_id, name) values (:'d_id', 'Dana customer') returning id as cust \gset d_
select set_config('test.d_cust', :'d_cust', false) \gset ignore_
select invoice.save_invoice(null, :'d_id', '{"payment": "cash"}', '[{"description": "Paper", "quantity": 1, "unit_price": 5}]') as inv \gset d_
select set_config('test.d_inv', :'d_inv', false) \gset ignore_

set request.jwt.sub = '33333333-3333-3333-3333-333333333333';
select id from invoice.create_company('Caro Engineering', '666666666', '1') \gset c_
select set_config('test.c_id', :'c_id', false) \gset ignore_
insert into invoice.customers (company_id, name) values (:'c_id', 'Caro customer') returning id as cust \gset c_
select set_config('test.c_cust', :'c_cust', false) \gset ignore_

do $$
declare
  c uuid := current_setting('test.c_id')::uuid;
  inv uuid;
  row invoice.invoices;
begin
  -- A new invoice with its lines, in one call.
  inv := invoice.save_invoice(null, c,
    jsonb_build_object('customer_id', current_setting('test.c_cust'), 'payment', 'receivable', 'issue_date', '2026-12-01', 'note', ' hi '),
    '[{"description": "Design", "quantity": 2, "unit_price": 100, "discount": 10},
      {"description": "Books", "quantity": 1, "unit_price": 7.5, "tax_category": "Z", "tax_rate": 0}]');
  select * into row from invoice.invoices where id = inv;
  assert row.issue_date = '2026-12-01' and row.note = 'hi' and row.kind = 'invoice', 'saved the header';
  assert row.subtotal = 207.5 and row.discount_total = 10 and row.tax_total = 30.4 and row.total = 227.9,
    'totals from the lines, got ' || row.total;
  assert (select string_agg(description, ',' order by position) from invoice.invoice_lines where invoice_id = inv) = 'Design,Books', 'lines in order';

  -- Saving again replaces the lines.
  perform invoice.save_invoice(inv, c, jsonb_build_object('customer_id', current_setting('test.c_cust'), 'payment', 'receivable'),
    '[{"description": "Design", "quantity": 1, "unit_price": 100}]');
  assert (select count(*) from invoice.invoice_lines where invoice_id = inv) = 1, 'the old lines are gone';
  assert (select total from invoice.invoices where id = inv) = 116, 'totals follow';

  -- A bad line rolls the whole save back: the invoice keeps its saved line.
  begin
    perform invoice.save_invoice(inv, c, jsonb_build_object('customer_id', current_setting('test.c_cust'), 'payment', 'receivable'),
      '[{"description": "Design", "quantity": 0, "unit_price": 100}]');
    raise exception 'saved a line with no quantity';
  exception when check_violation then null;
  end;
  assert (select count(*) from invoice.invoice_lines where invoice_id = inv) = 1, 'a failed save lost the lines';

  -- Another company's customer cannot go on the invoice (it is not even visible, but its id may be known).
  begin
    perform invoice.save_invoice(inv, c, jsonb_build_object('customer_id', current_setting('test.d_cust'), 'payment', 'receivable'), '[]');
    raise exception 'put another company''s customer on an invoice';
  exception when check_violation then null;
  end;

  -- Another company's invoice cannot be saved over.
  begin
    perform invoice.save_invoice(current_setting('test.d_inv')::uuid, c, '{}', '[]');
    raise exception 'saved over another company''s invoice';
  exception when no_data_found then null;
  end;

  -- A line cannot be moved onto another company's invoice.
  begin
    update invoice.invoice_lines set invoice_id = current_setting('test.d_inv')::uuid where invoice_id = inv;
    raise exception 'moved a line onto another company''s invoice';
  exception when insufficient_privilege then null;
  end;
  perform set_config('test.c_inv', inv::text, false);
end $$;

-- ------------------------------------------------ checked and ready, then changed: a draft again
reset role;
update invoice.invoices set status = 'ready' where id = current_setting('test.c_inv')::uuid;
set role authenticated;
set request.jwt.sub = '33333333-3333-3333-3333-333333333333';

do $$
declare
  inv uuid := current_setting('test.c_inv')::uuid;
begin
  update invoice.invoices set note = 'same lines, new note' where id = inv;
  assert (select status from invoice.invoices where id = inv) = 'draft', 'a changed ready invoice is a draft again';
end $$;

reset role;
update invoice.invoices set status = 'ready' where id = current_setting('test.c_inv')::uuid;
set role authenticated;
set request.jwt.sub = '33333333-3333-3333-3333-333333333333';

do $$
declare
  inv uuid := current_setting('test.c_inv')::uuid;
begin
  update invoice.invoice_lines set quantity = 2 where invoice_id = inv;
  assert (select status from invoice.invoices where id = inv) = 'draft', 'changed lines make a ready invoice a draft again';
end $$;

-- ------------------------------------------------ credit invoices mirror the original
reset role;
update invoice.invoices set status = 'cleared' where id = current_setting('test.c_inv')::uuid;
set role authenticated;
set request.jwt.sub = '33333333-3333-3333-3333-333333333333';

do $$
declare
  c uuid := current_setting('test.c_id')::uuid;
  inv uuid := current_setting('test.c_inv')::uuid;
  crn uuid;
begin
  begin
    perform invoice.save_invoice(null, c, jsonb_build_object('original_id', inv, 'payment', 'cash', 'customer_id', current_setting('test.c_cust'),
      'return_reason', 'Returned'), '[{"description": "Design", "quantity": 1, "unit_price": 100}]');
    raise exception 'a credit changed the payment type';
  exception when check_violation then null;
  end;
  crn := invoice.save_invoice(null, c, jsonb_build_object('original_id', inv, 'payment', 'receivable', 'customer_id', current_setting('test.c_cust'),
    'return_reason', 'Returned'), '[{"description": "Design", "quantity": 1, "unit_price": 100}]');
  assert (select kind from invoice.invoices where id = crn) = 'credit', 'a credit invoice';
  assert (select total from invoice.invoices where id = crn) = 116, 'credit total';
end $$;

reset role;
