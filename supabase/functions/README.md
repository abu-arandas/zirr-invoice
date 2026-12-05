# Edge Functions

Every Zirr product shares one Supabase project, so each function's name starts with the product's code.

| Function | What it does | Who may call it |
|---|---|---|
| `invoice-jofotara-submit` | Checks an invoice, builds its UBL 2.1 XML, sends it to JoFotara, stores cleared / rejected and the QR code | Members of the invoice's company |
| `invoice-jofotara-link` | Stores or removes a company's JoFotara Client ID and Secret Key | The company's owner |
| `invoice-agent` | Zirr Agent: answers about the company's invoices and drafts invoices | Members of the company |

`_shared/ubl.ts` (the XML and the checks) and `_shared/jofotara.ts` (sending and reading the answer) are plain
TypeScript with tests: `node --experimental-strip-types --test supabase/functions/_shared/ubl_test.ts`.

## Deploy

```bash
# The shared Zirr project already has the zirr core. Apply supabase/migrations/2026*_invoic*.sql, oldest first, in the
# SQL editor and record it in zirr.migrations (product 'invoice'); expose the `invoice` schema under Data API.
supabase link --project-ref <ref>
supabase secrets set ANTHROPIC_API_KEY=... ZIRR_AGENT_MODEL=claude-haiku-5-5
supabase functions deploy invoice-jofotara-submit
supabase functions deploy invoice-jofotara-link
supabase functions deploy invoice-agent
```

`SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are given to every function by Supabase.

## JoFotara: what the code follows

Checked on 2026-11-28, and again on 2026-12-02, against the ISTD developer guide v1.5 as summarised by
[Qoyod's developer notes](https://www.qoyod.com/en/learn/jofotara-api-endpoint/) and the open-source
[JoFotara PHP SDK](https://packagist.org/packages/jafar-albadarneh/jofotara). The official guide itself (Arabic PDF
from the ISTD portal) should be read once more before the first live invoice.

- `POST https://backend.jofotara.gov.jo/core/invoices/` with headers `Client-Id`, `Secret-Key`, and JSON
  `{"invoice": "<base64 of the UBL 2.1 XML>"}`.
- `EINV_STATUS` decides acceptance, not HTTP 200. `SUBMITTED` and `ALREADY_SUBMITTED` count as cleared;
  `EINV_QR` is stored as the QR code. 400 is a rejection (`EINV_RESULTS` / `EINV_MESSAGE`), 403 bad keys,
  500 tax number or sequence, 504 JoFotara unreachable. A network or key error leaves the invoice to send again.
- ProfileID `reporting:1.0`; the opening `<Invoice>` tag on one line; amounts to 3 decimals; no negatives.
- InvoiceTypeCode `388` (`381` for a credit), with `name` = trade type, payment (1 cash, 2 receivable) and family
  (2 general sales tax): `012` or `022`. Income invoices (no GST) and special sales tax are not in the MVP.
- The invoice UUID is made once and reused on every retry, so a resend cannot clear an invoice twice.
- Credit invoices carry a `BillingReference` to the original number, UUID and total, and the reason. They keep the
  original's customer and cash/receivable type (the database refuses a change), and each line must be one of the
  original's lines at the same price, never a larger quantity (`problems` in `ubl.ts`).
- Tax categories: `S` general sales tax at its rate, `Z` exempt (معفى), `O` zero-rated; both last two at rate 0.
- A cash invoice of JOD 10,000 or more needs the customer. The ISTD text says "above 10,000"; asking at exactly
  10,000 is the safe side.
- `ALREADY_SUBMITTED` returns the original QR code. If none comes back, the invoice still shows as cleared.
- Amount attributes use `currencyID="JO"`, as in the ISTD samples (`CURRENCY_ATTR` in `ubl.ts`).

**No sandbox.** ISTD offers no test environment. Without stored keys, `invoice-jofotara-submit` checks the invoice and marks
it `ready`. The first live test: link the keys, send one small invoice dated today, then credit it in full.

**Getting the keys:** in the JoFotara portal (portal.jofotara.gov.jo), open Device linking (ربط الأجهزة), choose the
income-source sequence, and copy the Client ID and Secret Key into Zirr Invoice → Settings → JoFotara. Each
sequence has its own pair.

## Zirr Agent

Uses the Claude API through `@anthropic-ai/sdk`, model `claude-opus-5-5` at low effort by default; set
`ZIRR_AGENT_MODEL` to change it (for example `claude-haiku-5-5`, about forty times cheaper per token, if answers
hold up). It reads only what the caller can see (row-level security), never saves or sends, and returns drafts for
the person to review. Without `ANTHROPIC_API_KEY` it answers 503 and the app says the agent is not switched on.

Every request counts against a daily allowance before Claude is asked: 30 per person and 100 per company in 24
hours, across all Zirr products (`zirr.agent_take` in `supabase/migrations/20261205120000_zirr_agent_usage.sql`,
called with the caller's own sign-in through `_shared/agent_limit.ts`). Past it the function answers 429 with a
message in the app's language, and the app shows it.
