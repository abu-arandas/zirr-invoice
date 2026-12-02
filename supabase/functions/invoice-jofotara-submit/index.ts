// POST { invoice_id } -> sends one invoice to JoFotara and stores the answer.
//
//  * The invoice is read with the caller's own client, so row-level security proves they belong to its company.
//  * It is checked first (problems in ../_shared/ubl.ts): a 422 lists what to fix, and nothing is sent.
//  * Without stored JoFotara keys it is marked `ready`: checked and waiting for the company to link JoFotara.
//  * With keys it goes to JoFotara, and the invoice becomes `cleared` (with its QR code) or `rejected` (with why).
//    A network or key error leaves it as it was, to send again. The UUID never changes, so a retry cannot clear
//    the same invoice twice.
import { json, serve, serviceClient, userClient } from '../_shared/http.ts';
import { send } from '../_shared/jofotara.ts';
import { buildXml, problems, toBase64, type UblInvoice, type UblLine } from '../_shared/ubl.ts';

const num = (v: unknown) => Number(v ?? 0);

// deno-lint-ignore no-explicit-any
const toLine = (l: any): UblLine => ({
  description: l.description,
  quantity: num(l.quantity),
  unitPrice: num(l.unit_price),
  discount: num(l.discount),
  taxCategory: l.tax_category,
  taxRate: num(l.tax_rate),
});

serve(async (req) => {
  const { invoice_id: invoiceId } = await req.json().catch(() => ({}));
  if (typeof invoiceId !== 'string') return json({ error: 'invoice_id is required' }, 400);

  const db = userClient(req);
  const { data: inv } = await db
    .from('invoices')
    .select('*, customer:customers(*), lines:invoice_lines(*), original:invoices!original_id(number, uuid, total, payment, lines:invoice_lines(*))')
    .eq('id', invoiceId)
    .maybeSingle();
  if (!inv) return json({ error: 'Invoice not found' }, 404);
  // The seller comes from the companies view (the shared company plus its invoicing settings), read separately
  // because it joins two schemas and has no foreign key to embed through.
  const { data: company } = await db.from('companies').select('name, tax_number, income_source').eq('id', inv.company_id).maybeSingle();
  if (!company) return json({ error: 'Invoice not found' }, 404);
  if (inv.status === 'cleared') return json({ status: 'cleared', qr: inv.jofotara_qr });

  const lines = [...inv.lines].sort((a, b) => a.position - b.position);
  const ubl: UblInvoice = {
    number: inv.number,
    uuid: inv.uuid,
    counter: inv.counter,
    issueDate: inv.issue_date,
    kind: inv.kind,
    payment: inv.payment,
    note: inv.note,
    seller: { taxNumber: company.tax_number, name: company.name, incomeSource: company.income_source },
    buyer: inv.customer && {
      name: inv.customer.name,
      idType: inv.customer.id_type,
      idNumber: inv.customer.id_number,
      phone: inv.customer.phone,
      postalCode: inv.customer.postal_code,
      cityCode: inv.customer.city_code,
    },
    original: inv.original && {
      number: inv.original.number,
      uuid: inv.original.uuid,
      total: num(inv.original.total),
      payment: inv.original.payment,
      lines: inv.original.lines.map(toLine),
    },
    returnReason: inv.return_reason,
    lines: lines.map(toLine),
  };

  const found = problems(ubl);
  if (found.length) return json({ status: inv.status, problems: found }, 422);

  const admin = serviceClient();
  const { data: link } = await admin.from('jofotara_links').select('client_id, secret_key').eq('company_id', inv.company_id).maybeSingle();
  if (!link) {
    await admin.from('invoices').update({ status: 'ready', jofotara_message: null }).eq('id', inv.id);
    return json({ status: 'ready' });
  }

  const xml = buildXml(ubl);
  const result = await send(toBase64(xml), { clientId: link.client_id, secretKey: link.secret_key }, fetch);
  if (result.outcome === 'error') {
    await admin.from('invoices').update({ jofotara_message: result.message }).eq('id', inv.id);
    return json({ status: inv.status, error: result.message }, 502);
  }
  const cleared = result.outcome === 'cleared';
  await admin
    .from('invoices')
    .update({
      status: cleared ? 'cleared' : 'rejected',
      jofotara_qr: cleared ? result.qr ?? null : null,
      jofotara_uuid: result.uuid ?? null,
      jofotara_message: cleared ? null : result.message ?? null,
      submitted_at: new Date().toISOString(),
    })
    .eq('id', inv.id);
  return json({ status: cleared ? 'cleared' : 'rejected', qr: result.qr, message: result.message });
});
