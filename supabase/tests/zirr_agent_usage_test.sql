-- Zirr Agent usage: a person gets 30 requests a day and a company 100, a request counts before Claude is asked, and
-- nobody can count against, read or write another company's usage.

insert into auth.users (id) values
  ('bbbbbbbb-0000-0000-0000-000000000001'), -- owner of Gamma
  ('bbbbbbbb-0000-0000-0000-000000000002'), -- owner of Delta
  ('bbbbbbbb-0000-0000-0000-000000000003'); -- member of Gamma

set role authenticated;
set request.jwt.sub = 'bbbbbbbb-0000-0000-0000-000000000001';

do $$
declare
  g zirr.companies;
  r jsonb;
begin
  g := zirr.create_company('Gamma Supplies', 'invoice');
  perform set_config('test.gamma', g.id::text, false);
  r := zirr.agent_take(g.id, 'invoice');
  assert (r ->> 'ok')::boolean and (r ->> 'used')::int = 1 and (r ->> 'limit')::int = 30, 'the first request is counted: ' || r::text;
  for i in 2..30 loop r := zirr.agent_take(g.id, 'invoice'); end loop;
  assert (r ->> 'ok')::boolean and (r ->> 'used')::int = 30, 'thirty requests a day are allowed';
  r := zirr.agent_take(g.id, 'invoice');
  assert not (r ->> 'ok')::boolean and r ->> 'reason' = 'person', 'the thirty-first is refused for the person: ' || r::text;
  assert (select count(*) from zirr.agent_usage) = 30, 'a refused request is not counted';
  begin
    perform zirr.agent_take(g.id, 'hr');
    raise exception 'used a product the company does not have';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into zirr.agent_usage (company_id, user_id, product) values (g.id, 'bbbbbbbb-0000-0000-0000-000000000001', 'invoice');
    raise exception 'wrote usage directly';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from zirr.agent_usage;
    raise exception 'cleared usage directly';
  exception when insufficient_privilege then null;
  end;
end $$;

-- The company limit: yesterday's requests no longer count, and a company stops at 100 whoever asks.
reset role;
insert into zirr.company_members (company_id, user_id) values (current_setting('test.gamma')::uuid, 'bbbbbbbb-0000-0000-0000-000000000003');
update zirr.agent_usage set at = now() - interval '25 hours';
insert into zirr.agent_usage (company_id, user_id, product)
  select current_setting('test.gamma')::uuid, 'bbbbbbbb-0000-0000-0000-000000000001', 'invoice' from generate_series(1, 99);
update zirr.agent_usage set at = now() - interval '40 days' where id = (select min(id) from zirr.agent_usage);
set role authenticated;
set request.jwt.sub = 'bbbbbbbb-0000-0000-0000-000000000003';

do $$
declare
  r jsonb;
begin
  r := zirr.agent_take(current_setting('test.gamma')::uuid, 'invoice');
  assert (r ->> 'ok')::boolean and (r ->> 'used')::int = 1, 'another person of the company still has their own allowance: ' || r::text;
  r := zirr.agent_take(current_setting('test.gamma')::uuid, 'invoice');
  assert not (r ->> 'ok')::boolean and r ->> 'reason' = 'company' and (r ->> 'used')::int = 100, 'the company stops at 100: ' || r::text;
  assert (select count(*) from zirr.agent_usage) = 129, 'members read their company''s usage, and usage older than 30 days is cleared';
end $$;

set request.jwt.sub = 'bbbbbbbb-0000-0000-0000-000000000002';

do $$
declare
  d zirr.companies;
begin
  d := zirr.create_company('Delta Foods', 'invoice');
  assert (select count(*) from zirr.agent_usage) = 0, 'reads another company''s usage';
  begin
    perform zirr.agent_take(current_setting('test.gamma')::uuid, 'invoice');
    raise exception 'counted a request against another company';
  exception when insufficient_privilege then null;
  end;
  assert (zirr.agent_take(d.id, 'invoice') ->> 'ok')::boolean, 'another company is not held up by Gamma''s limit';
end $$;

reset role;
set request.jwt.sub = '';
set role anon;
do $$ begin
  perform zirr.agent_take(current_setting('test.gamma')::uuid, 'invoice');
  raise exception 'anon counted a request';
exception when insufficient_privilege then null;
end $$;
reset role;
