-- Zirr Invoice: companies, their people, customers, items, invoices and credit invoices, ready for JoFotara.
--
-- Tenancy: every row belongs to a company, and every policy checks that the signed-in person is a member of it
-- (ARCHITECTURE.md, Tenancy). JoFotara keys live in a table no app role can read; only the Edge Functions, with the
-- service role, use them.

-- ---------------------------------------------------------------- companies and their people

create table public.companies (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 200),
  -- The seller's tax number (الرقم الضريبي), as JoFotara knows it.
  tax_number text not null check (tax_number ~ '^[0-9]{6,15}$'),
  -- The income-source sequence (تسلسل مصدر الدخل) the invoices are issued under.
  income_source text not null check (income_source ~ '^[0-9]{1,15}$'),
  phone text check (phone is null or phone ~ '^[0-9]{9,14}$'),
  address text check (address is null or length(address) <= 300),
  -- Set by the jofotara-link Edge Function once a Client ID and Secret Key are stored.
  jofotara_linked boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.company_members (
  company_id uuid not null references public.companies on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role text not null default 'accountant' check (role in ('owner', 'accountant')),
  created_at timestamptz not null default now(),
  primary key (company_id, user_id)
);

create index company_members_user on public.company_members (user_id);

-- Whether the signed-in person belongs to [company]. Security definer, so policies on company_members can use it
-- without recursing into their own policy.
create function public.is_member(company uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.company_members where company_id = company and user_id = (select auth.uid()))
$$;

create function public.is_owner(company uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.company_members where company_id = company and user_id = (select auth.uid()) and role = 'owner'
  )
$$;

-- Creates a company with the signed-in person as its owner, in one step. The only way a company is made.
create function public.create_company(name text, tax_number text, income_source text, phone text default null, address text default null)
returns public.companies
language plpgsql security definer set search_path = '' as $$
declare
  made public.companies;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  insert into public.companies (name, tax_number, income_source, phone, address)
    values (trim(create_company.name), trim(create_company.tax_number), trim(create_company.income_source),
            nullif(trim(create_company.phone), ''), nullif(trim(create_company.address), ''))
    returning * into made;
  insert into public.company_members (company_id, user_id, role) values (made.id, (select auth.uid()), 'owner');
  return made;
end $$;

revoke all on function public.create_company from public, anon;
grant execute on function public.create_company to authenticated;

alter table public.companies enable row level security;
alter table public.company_members enable row level security;

create policy "companies: members read" on public.companies
  for select to authenticated using (public.is_member(id));
create policy "companies: owners change" on public.companies
  for update to authenticated using (public.is_owner(id)) with check (public.is_owner(id));
-- No insert policy (create_company makes them) and no delete policy (a company is closed by support, not the app).

-- Owners may change the profile, never the JoFotara flag, which only the Edge Function sets.
revoke update on public.companies from authenticated;
grant update (name, tax_number, income_source, phone, address) on public.companies to authenticated;

create policy "company_members: members read their company" on public.company_members
  for select to authenticated using (public.is_member(company_id));
create policy "company_members: owners add" on public.company_members
  for insert to authenticated with check (public.is_owner(company_id));
create policy "company_members: owners remove others" on public.company_members
  for delete to authenticated using (public.is_owner(company_id) and user_id <> (select auth.uid()));

-- ---------------------------------------------------------------- JoFotara keys: no app role can read them

create table public.jofotara_links (
  company_id uuid primary key references public.companies on delete cascade,
  client_id text not null,
  secret_key text not null,
  linked_by uuid references auth.users on delete set null,
  linked_at timestamptz not null default now()
);

alter table public.jofotara_links enable row level security;
-- No policies on purpose, and no grants: only the service role (the Edge Functions) reaches this table.
revoke all on public.jofotara_links from anon, authenticated;

-- ---------------------------------------------------------------- customers and items

create table public.customers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies on delete cascade,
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

create index customers_company_name on public.customers (company_id, name);

create table public.items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies on delete cascade,
  name text not null check (length(trim(name)) between 1 and 200),
  unit_price numeric(14, 3) not null check (unit_price >= 0),
  -- S: general sales tax at tax_rate; Z: exempt; O: zero-rated.
  tax_category text not null default 'S' check (tax_category in ('S', 'Z', 'O')),
  tax_rate numeric(5, 2) not null default 16 check (tax_rate between 0 and 100),
  created_at timestamptz not null default now(),
  check (tax_category = 'S' or tax_rate = 0)
);

create index items_company_name on public.items (company_id, name);

alter table public.customers enable row level security;
alter table public.items enable row level security;

create policy "customers: members read" on public.customers for select to authenticated using (public.is_member(company_id));
create policy "customers: members add" on public.customers for insert to authenticated with check (public.is_member(company_id));
create policy "customers: members change" on public.customers
  for update to authenticated using (public.is_member(company_id)) with check (public.is_member(company_id));
create policy "customers: members delete" on public.customers for delete to authenticated using (public.is_member(company_id));

create policy "items: members read" on public.items for select to authenticated using (public.is_member(company_id));
create policy "items: members add" on public.items for insert to authenticated with check (public.is_member(company_id));
create policy "items: members change" on public.items
  for update to authenticated using (public.is_member(company_id)) with check (public.is_member(company_id));
create policy "items: members delete" on public.items for delete to authenticated using (public.is_member(company_id));

-- ---------------------------------------------------------------- invoices

create table public.invoices (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies on delete cascade,
  -- The invoice counter (ICV): 1, 2, 3... per company, set by a trigger. The invoice number is made from it.
  counter integer not null,
  number text not null,
  -- The UUID sent to JoFotara: made once, and the same on every retry so an invoice is never cleared twice.
  uuid uuid not null default gen_random_uuid() unique,
  kind text not null default 'invoice' check (kind in ('invoice', 'credit')),
  customer_id uuid references public.customers on delete restrict,
  payment text not null default 'receivable' check (payment in ('cash', 'receivable')),
  issue_date date not null default current_date,
  note text check (note is null or length(note) <= 1000),
  -- A credit invoice points at the invoice it corrects and says why.
  original_id uuid references public.invoices on delete restrict,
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

create index invoices_company_created on public.invoices (company_id, created_at desc);
create index invoices_original on public.invoices (original_id) where original_id is not null;

create table public.invoice_lines (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.invoices on delete cascade,
  company_id uuid not null references public.companies on delete cascade,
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

create index invoice_lines_invoice on public.invoice_lines (invoice_id, position);

-- Numbers each new invoice: counter = the company's last + 1, number = INV-000001 or CRN-000001.
create function public.number_invoice() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.company_id::text, 0));
  select coalesce(max(counter), 0) + 1 into new.counter from public.invoices where company_id = new.company_id;
  new.number := (case when new.kind = 'credit' then 'CRN-' else 'INV-' end) || lpad(new.counter::text, 6, '0');
  return new;
end $$;

create trigger invoices_number before insert on public.invoices for each row execute function public.number_invoice();

-- A cleared invoice is a tax document: it never changes and is never deleted. A credit invoice corrects it.
create function public.guard_invoice() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if old.status <> 'draft' then raise exception 'only a draft invoice can be deleted' using errcode = '42501'; end if;
    return old;
  end if;
  if old.status = 'cleared' then raise exception 'a cleared invoice cannot change' using errcode = '42501'; end if;
  return new;
end $$;

create trigger invoices_guard before update or delete on public.invoices for each row execute function public.guard_invoice();

-- Lines change until the invoice is cleared.
create function public.guard_invoice_lines() returns trigger
language plpgsql set search_path = '' as $$
declare
  parent uuid := coalesce(new.invoice_id, old.invoice_id);
  state text;
begin
  select status into state from public.invoices where id = parent;
  -- The invoice itself is being deleted (a draft): its lines go with it.
  if state is null then return coalesce(new, old); end if;
  if state = 'cleared' then raise exception 'the lines of a cleared invoice cannot change' using errcode = '42501'; end if;
  return coalesce(new, old);
end $$;

create trigger invoice_lines_guard before insert or update or delete on public.invoice_lines
  for each row execute function public.guard_invoice_lines();

-- Keeps an invoice's totals equal to the sum of its lines.
create function public.total_invoice() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  parent uuid := coalesce(new.invoice_id, old.invoice_id);
begin
  update public.invoices i set
    subtotal = t.subtotal, discount_total = t.discount_total, tax_total = t.tax_total, total = t.subtotal - t.discount_total + t.tax_total
  from (
    select coalesce(sum(round(quantity * unit_price, 3)), 0) as subtotal, coalesce(sum(discount), 0) as discount_total,
           coalesce(sum(tax), 0) as tax_total
    from public.invoice_lines where invoice_id = parent
  ) t
  where i.id = parent and i.status <> 'cleared';
  return null;
end $$;

create trigger invoice_lines_total after insert or update or delete on public.invoice_lines
  for each row execute function public.total_invoice();

-- A credit invoice corrects a cleared invoice of the same company, and all credits together never exceed it.
create function public.check_credit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  original public.invoices;
  credited numeric;
begin
  if new.kind <> 'credit' then return new; end if;
  select * into original from public.invoices where id = new.original_id;
  if original.company_id is distinct from new.company_id or original.kind <> 'invoice' then
    raise exception 'a credit invoice corrects an invoice of the same company' using errcode = '23514';
  end if;
  if original.status <> 'cleared' then raise exception 'only a cleared invoice can be credited' using errcode = '23514'; end if;
  select coalesce(sum(total), 0) into credited from public.invoices where original_id = new.original_id and kind = 'credit';
  if credited > original.total then
    raise exception 'credits (%) exceed the original invoice (%)', credited, original.total using errcode = '23514';
  end if;
  return new;
end $$;

create constraint trigger invoices_credit_cap after insert or update on public.invoices
  deferrable initially deferred for each row execute function public.check_credit();

alter table public.invoices enable row level security;
alter table public.invoice_lines enable row level security;

create policy "invoices: members read" on public.invoices for select to authenticated using (public.is_member(company_id));
create policy "invoices: members add" on public.invoices for insert to authenticated with check (public.is_member(company_id));
create policy "invoices: members change" on public.invoices
  for update to authenticated using (public.is_member(company_id)) with check (public.is_member(company_id));
create policy "invoices: members delete drafts" on public.invoices
  for delete to authenticated using (public.is_member(company_id) and status = 'draft');

create policy "invoice_lines: members read" on public.invoice_lines for select to authenticated using (public.is_member(company_id));
create policy "invoice_lines: members add" on public.invoice_lines
  for insert to authenticated with check (
    public.is_member(company_id) and exists (select 1 from public.invoices i where i.id = invoice_id and i.company_id = invoice_lines.company_id)
  );
create policy "invoice_lines: members change" on public.invoice_lines
  for update to authenticated using (public.is_member(company_id)) with check (public.is_member(company_id));
create policy "invoice_lines: members delete" on public.invoice_lines for delete to authenticated using (public.is_member(company_id));

-- The app writes what a person types. Numbers, totals, status and JoFotara's answer come from the database and the
-- Edge Function only.
revoke insert, update on public.invoices from authenticated;
grant insert (company_id, kind, customer_id, payment, issue_date, note, original_id, return_reason) on public.invoices to authenticated;
grant update (customer_id, payment, issue_date, note, return_reason) on public.invoices to authenticated;

revoke all on public.companies, public.company_members, public.customers, public.items, public.invoices, public.invoice_lines from anon;
