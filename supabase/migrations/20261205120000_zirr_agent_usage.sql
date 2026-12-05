-- Zirr Agent usage, shared by every product: each agent request is counted here before Claude is asked, so one
-- person or one company cannot run up the Claude bill. A product's agent calls zirr.agent_take with the caller's own
-- sign-in (no service role) and asks Claude only when it answers ok.
--
-- Limits, over the last 24 hours: 30 requests per person and 100 per company, across all its products. Haiku 5.5
-- answers a request for about one US cent, so a company at its limit costs about a dollar a day. Raise them here
-- (a new migration) when a plan includes more.

create table if not exists zirr.agent_usage (
  id bigint generated always as identity primary key,
  company_id uuid not null references zirr.companies on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  product text not null references zirr.products,
  at timestamptz not null default now()
);

create index if not exists agent_usage_company_at on zirr.agent_usage (company_id, at);
create index if not exists agent_usage_user_at on zirr.agent_usage (user_id, at);
create index if not exists agent_usage_product on zirr.agent_usage (product);

alter table zirr.agent_usage enable row level security;
revoke all on zirr.agent_usage from anon, authenticated;
-- A company's people may see its usage (for a "requests left today" line); only agent_take writes it.
grant select on zirr.agent_usage to authenticated;
create policy "agent_usage: members read" on zirr.agent_usage
  for select to authenticated using (zirr.is_member(company_id));
grant all on zirr.agent_usage to service_role;

-- Counts one Zirr Agent request for the signed-in person in [company]'s [product], if the limits allow it.
-- Answers {ok: true, used, limit} or {ok: false, reason: 'person' | 'company', used, limit}; raises 42501 when the
-- person may not use the product for that company.
create or replace function zirr.agent_take(company uuid, product text) returns jsonb
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
declare
  person_limit constant int := 30;
  company_limit constant int := 100;
  me uuid := (select auth.uid());
  mine int;
  theirs int;
begin
  if me is null or not zirr.can_use(company, agent_take.product) then
    raise exception 'not allowed to use this product for this company' using errcode = '42501';
  end if;
  -- One request at a time per company, so two at once cannot both take the last place.
  perform pg_advisory_xact_lock(hashtextextended('zirr-agent:' || company::text, 0));
  delete from zirr.agent_usage u where u.company_id = company and u.at < now() - interval '30 days';
  select count(*) filter (where u.user_id = me), count(*) into mine, theirs
    from zirr.agent_usage u where u.company_id = company and u.at > now() - interval '24 hours';
  if mine >= person_limit then
    return jsonb_build_object('ok', false, 'reason', 'person', 'used', mine, 'limit', person_limit);
  end if;
  if theirs >= company_limit then
    return jsonb_build_object('ok', false, 'reason', 'company', 'used', theirs, 'limit', company_limit);
  end if;
  insert into zirr.agent_usage (company_id, user_id, product) values (company, me, agent_take.product);
  return jsonb_build_object('ok', true, 'used', mine + 1, 'limit', person_limit);
end $$;

revoke all on function zirr.agent_take from public, anon;
grant execute on function zirr.agent_take to authenticated;
