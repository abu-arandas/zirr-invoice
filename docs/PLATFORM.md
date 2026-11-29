# One backend for every Zirr product

Every Zirr product runs on **one Supabase project** with **one Supabase Auth**. A company signs in once, and when
it adds a product, that product finds the same company, the same people and the same data. Nothing is moved.

## The shared project

| | |
|---|---|
| Project | `ERP` (ref `ufczuhyignnvbrzalaqv`), Frankfurt (eu-central-1), Free plan |
| URL | `https://ufczuhyignnvbrzalaqv.supabase.co` |
| Auth | one user table for every product; the email is the person's Zirr login |

Free-plan limits that matter: 500 MB database, 1 GB file storage, 50,000 monthly active users, 500,000 Edge
Function calls a month, and the project pauses after a week with no traffic. One project for all products means
one pause to watch, not five.

## Schemas

| Schema | Owner repo | What is in it |
|---|---|---|
| `zirr` | zirr-starter (`supabase/migrations/20261129000000_zirr_core.sql`) | companies, their people, which products each runs |
| `public` | zirr-retail | Zirr ERP. It came first and keeps `public` until it is made multi-company |
| `commerce` | zirr-boutique | Zirr Commerce, the online shop |
| `invoice` | zirr-invoice | Zirr Invoice, JoFotara e-invoicing |
| `pos` | zirr-pos | Zirr POS cloud sync |
| `starter` | zirr-starter | the sample notes table; a new product renames it to its own code |

The schema name is the product's code in `zirr.products`. Each schema has to be listed under **Project Settings →
Data API → Exposed schemas** before an app can reach it.

## The rules every product follows

1. **Its own schema.** Every table, view and function the product adds lives in its schema, never in `public`.
   The Flutter app opens Supabase with `PostgrestClientOptions(schema: Brand.dbSchema)`; Edge Functions pass
   `{ db: { schema: '<code>' } }` to `createClient`.
2. **Companies come from `zirr`.** A business product's rows carry `company_id uuid references zirr.companies`, and
   every policy checks `zirr.can_use(company_id, '<code>')`: the person belongs to the company and its subscription
   is open. Make a company with `zirr.create_company(name, '<code>', ...)`; add a product to a company with
   `zirr.add_product(company, '<code>')`.
3. **Roles inside a product stay inside it.** `zirr.company_members.role` is owner, admin or member. Cashier,
   accountant and the like belong to the product's own tables.
4. **Nothing runs on every sign-up.** One Auth serves every product, so a trigger on `auth.users` would act for
   people who never used yours. Make a product's own profile row when the person first opens the product (an
   `ensure_profile` function), or only when the sign-up says it came from your product
   (`raw_user_meta_data ->> 'product'`).
5. **Edge Functions carry the product's name** (`invoice-agent`, not `zirr-agent`), and so do their secrets
   (`COMMERCE_ALLOWED_ORIGIN`), since all products share one list of each.
6. **Migrations are recorded per product.** zirr-retail keeps the Supabase CLI history. Every other product
   applies its files by hand (SQL editor or the Supabase connector) and records each in `zirr.migrations`:
   `insert into zirr.migrations (product, version, name) values ('<code>', '<file prefix>', '<file name>')`.
   File prefixes are timestamps, so they never collide.
7. **Storage buckets carry the product's name too** (`commerce-products`), with policies on `storage.objects`
   that check the bucket.

## Starting a new product

Copy zirr-starter, then in `lib/config/brand.dart` set `dbSchema` to the new product's code, rename the `starter`
schema in `supabase/migrations`, add the product to `zirr.products` if it is not there, and expose the schema.
The core migration is already applied to the shared project: copy it, do not change it, so `tool/check_sql.sh`
keeps testing your policies against the real core. Changes to the core are made in zirr-starter first.

## A client who wants their own project

A large client, or a licensed copy handed to an agency, can still get a project of its own: run the core
migration, then the products' migrations, in that order. Nothing in a product assumes it shares a project.
