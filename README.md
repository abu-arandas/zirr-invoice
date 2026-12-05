# Zirr Invoice · زِرّ للفوترة

**Zirr by [Arandas Tech](https://arandas.tech)**, a software company in Amman, Jordan.

E-invoicing for companies in Jordan. Zirr Invoice issues sales-tax invoices and credit invoices, sends each one to
**JoFotara** (the Income and Sales Tax Department's national e-invoicing system) and keeps the QR code it returns.
Arabic first, English too, on phone, tablet, desktop and web, with **Zirr Agent** built in. Built from
[zirr-starter](https://github.com/abu-arandas/zirr-starter): Flutter with GetX on Supabase.

## What the MVP does

| Area | What it does |
|---|---|
| Company | Set up once with the tax number and income-source sequence; owners link JoFotara with the Client ID and Secret Key |
| Customers and items | Buyer ID type (tax number, national ID, personal number), governorate, prices before tax, sales tax 16%, exempt or zero-rated |
| Invoices | Cash or on credit, lines with discounts, totals to the fils, numbered INV-000001 with the invoice counter (ICV) |
| JoFotara | Checks every rule it can before sending, builds the UBL 2.1 XML, sends it, stores cleared / rejected and the QR code |
| Credit invoices | Correct a cleared invoice; the database refuses credits beyond the original |
| Dashboard | Cleared sales and sales tax this month, invoices waiting, rejections |
| Zirr Agent | Answers about the company's invoices in Arabic or English and drafts invoices from plain words |

**JoFotara has no sandbox.** Until a company links its keys, sending checks the invoice and marks it *Ready to send*.
Once linked, the same button sends it for real. See [supabase/functions/README.md](supabase/functions/README.md).

## Run it

Flutter 3.50.0. It runs on your own Supabase project ([docs/SETUP.md](docs/SETUP.md)):

```bash
cp .env.example .env            # fill in, never commit
flutter pub get
flutter run -d chrome --dart-define=SUPABASE_URL=https://<project>.supabase.co --dart-define=SUPABASE_ANON_KEY=<publishable key>
```

Then deploy the three Edge Functions and their secrets: [supabase/functions/README.md](supabase/functions/README.md).

## Checks

GitHub Actions is paused on this account, so run these before every merge (CI runs the same when it is back):

```bash
dart format --output=none --set-exit-if-changed lib tool test
flutter analyze
flutter test
tool/check_layers.sh
node tool/check_arabic.mjs
node --experimental-strip-types --test supabase/functions/_shared/ubl_test.ts
PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres tool/check_sql.sh
flutter build web --release --wasm --dart-define=SUPABASE_URL=https://placeholder.supabase.co --dart-define=SUPABASE_ANON_KEY=sb_publishable_placeholder_for_ci
```

## Docs

- [ARCHITECTURE.md](ARCHITECTURE.md): folders, rules, tenancy, GetX, layout (the Zirr house structure)
- [supabase/functions/README.md](supabase/functions/README.md): JoFotara, Zirr Agent, secrets and deploys
- [docs/SETUP.md](docs/SETUP.md): Supabase project, keys, SQL tests
- [docs/DEPLOY.md](docs/DEPLOY.md): web, Android and iPhone builds
- [docs/DEPENDENCIES.md](docs/DEPENDENCIES.md): every package and why it is here
