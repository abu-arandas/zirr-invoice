// node --experimental-strip-types --test supabase/functions/_shared/ubl_test.ts
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { readAnswer, send } from './jofotara.ts';
import { buildXml, problems, toBase64, totals, typeName, type UblInvoice } from './ubl.ts';

const invoice: UblInvoice = {
  number: 'INV-000001',
  uuid: '6f9619ff-8b86-d011-b42d-00c04fc964ff',
  counter: 1,
  issueDate: '2026-11-28',
  kind: 'invoice',
  payment: 'receivable',
  seller: { taxNumber: '123456789', name: 'Ahmad & Sons <Trading>', incomeSource: '4' },
  buyer: { name: 'شركة الأمل', idType: 'TN', idNumber: '987654321', phone: '0791234567', cityCode: 'JO-AM' },
  lines: [
    { description: 'Consulting', quantity: 3, unitPrice: 50, discount: 10, taxCategory: 'S', taxRate: 16 },
    { description: 'Travel', quantity: 1, unitPrice: 20.5, discount: 0, taxCategory: 'S', taxRate: 16 },
    { description: 'Books', quantity: 2, unitPrice: 7.125, discount: 0, taxCategory: 'Z', taxRate: 0 },
  ],
};

test('totals match the database to the fils', () => {
  // Same lines as supabase/tests/rls_test.sql, plus an exempt line of 14.250.
  assert.deepEqual(totals(invoice.lines), { subtotal: 184.75, discount: 10, tax: 25.68, total: 200.43 });
});

test('type code: local general sales tax, cash or receivable', () => {
  assert.equal(typeName('cash'), '012');
  assert.equal(typeName('receivable'), '022');
});

test('the XML has what JoFotara checks', () => {
  const xml = buildXml(invoice);
  const lines = xml.split('\n');
  assert.equal(lines[0], '<?xml version="1.0" encoding="UTF-8"?>');
  assert.ok(lines[1].startsWith('<Invoice ') && lines[1].endsWith('>'), 'the Invoice tag is on one line');
  assert.match(xml, /<cbc:ProfileID>reporting:1\.0<\/cbc:ProfileID>/);
  assert.match(xml, /<cbc:InvoiceTypeCode name="022">388<\/cbc:InvoiceTypeCode>/);
  assert.match(xml, /<cbc:UUID>6f9619ff-8b86-d011-b42d-00c04fc964ff<\/cbc:UUID>/);
  assert.match(xml, /<cbc:ID>ICV<\/cbc:ID><cbc:UUID>1<\/cbc:UUID>/);
  assert.match(xml, /<cbc:CompanyID>123456789<\/cbc:CompanyID>/);
  assert.match(xml, /<cbc:ID schemeID="TN">987654321<\/cbc:ID>/);
  assert.match(xml, /<cac:SellerSupplierParty><cac:Party><cac:PartyIdentification><cbc:ID>4<\/cbc:ID>/);
  assert.match(xml, /<cbc:PayableAmount currencyID="JO">200\.430<\/cbc:PayableAmount>/);
  assert.match(xml, /<cbc:TaxAmount currencyID="JO">25\.680<\/cbc:TaxAmount><\/cac:TaxTotal>/);
  assert.match(xml, /Ahmad &amp; Sons &lt;Trading&gt;/, 'names are escaped');
  assert.match(xml, /شركة الأمل/, 'Arabic is kept as it is');
  assert.equal((xml.match(/<cac:InvoiceLine>/g) ?? []).length, 3);
  assert.ok(!/-\d/.test(xml.replace(/[0-9a-f-]{36}|INV-\d+|JO-AM|UN\/ECE \d+|[\w]+-\d/g, '')), 'no negative amounts');
});

test('a credit invoice references the original and gives its reason', () => {
  const credit: UblInvoice = {
    ...invoice,
    kind: 'credit',
    number: 'CRN-000002',
    counter: 2,
    original: { number: 'INV-000001', uuid: invoice.uuid, total: 200.43 },
    returnReason: 'Returned one hour',
    lines: [{ description: 'Consulting', quantity: 1, unitPrice: 50, discount: 0, taxCategory: 'S', taxRate: 16 }],
  };
  assert.deepEqual(problems(credit), []);
  const xml = buildXml(credit);
  assert.match(xml, />381<\/cbc:InvoiceTypeCode>/);
  assert.match(xml, /<cac:BillingReference><cac:InvoiceDocumentReference><cbc:ID>INV-000001<\/cbc:ID>/);
  assert.match(xml, /<cbc:DocumentDescription>200\.430<\/cbc:DocumentDescription>/);
  assert.match(xml, /<cbc:InstructionNote>Returned one hour<\/cbc:InstructionNote>/);
});

test('a credit returns invoiced lines only, never more, with the same type', () => {
  const credit: UblInvoice = {
    ...invoice,
    kind: 'credit',
    original: { number: 'INV-000001', uuid: invoice.uuid, total: 200.43, payment: 'receivable', lines: invoice.lines },
    returnReason: 'Returned',
    lines: [{ description: 'Consulting', quantity: 1, unitPrice: 50, discount: 0, taxCategory: 'S', taxRate: 16 }],
  };
  assert.deepEqual(problems(credit), []);
  const wrong = problems({
    ...credit,
    payment: 'cash',
    lines: [
      { description: 'Consulting', quantity: 4, unitPrice: 50, discount: 0, taxCategory: 'S', taxRate: 16 },
      { description: 'Something else', quantity: 1, unitPrice: 1, discount: 0, taxCategory: 'S', taxRate: 16 },
    ],
  });
  assert.ok(wrong.includes('A credit invoice keeps the payment type of the invoice it corrects.'));
  assert.ok(wrong.includes('Line 1: more is returned than was invoiced.'));
  assert.ok(wrong.includes("Line 2: a credit line must be one of the invoice's lines, at the same price."));
});

test('problems: what stops an invoice before it is sent', () => {
  assert.deepEqual(problems(invoice), []);
  const bad = problems({
    ...invoice,
    buyer: null,
    seller: { ...invoice.seller, taxNumber: '12' },
    lines: [{ description: 'x', quantity: 0, unitPrice: 5, discount: 9, taxCategory: 'Z', taxRate: 16 }],
  });
  assert.ok(bad.includes('The company tax number must be 6 to 15 digits.'));
  assert.ok(bad.includes('A receivable invoice needs a customer.'));
  assert.ok(bad.some((p) => p.includes('quantity')));
  assert.ok(bad.some((p) => p.includes('exempt')));
  const bigCash = problems({ ...invoice, payment: 'cash', buyer: null, lines: [{ ...invoice.lines[0], quantity: 300 }] });
  assert.ok(bigCash.includes('A cash invoice of JOD 10,000 or more needs a customer.'));
  // Exactly 10,000.000 also needs the customer.
  const exact = problems({ ...invoice, payment: 'cash', buyer: null, lines: [{ description: 'x', quantity: 1, unitPrice: 10000, discount: 0, taxCategory: 'Z', taxRate: 0 }] });
  assert.ok(exact.includes('A cash invoice of JOD 10,000 or more needs a customer.'));
});

test('base64 keeps Arabic intact', () => {
  const xml = buildXml(invoice);
  assert.equal(Buffer.from(toBase64(xml), 'base64').toString('utf8'), xml);
});

test('JoFotara answers', async () => {
  const ok = readAnswer(200, JSON.stringify({ EINV_STATUS: 'SUBMITTED', EINV_QR: 'QRDATA', EINV_INV_UUID: 'u-1' }));
  assert.equal(ok.outcome, 'cleared');
  assert.equal(ok.qr, 'QRDATA');
  assert.equal(readAnswer(200, JSON.stringify({ EINV_STATUS: 'ALREADY_SUBMITTED', EINV_QR: 'Q' })).outcome, 'cleared');
  const refused = readAnswer(400, JSON.stringify({ EINV_RESULTS: { ERRORS: [{ EINV_MESSAGE: 'Invalid buyer id' }] }, EINV_STATUS: 'NOT_SUBMITTED' }));
  assert.equal(refused.outcome, 'rejected');
  assert.equal(refused.message, 'Invalid buyer id');
  assert.equal(readAnswer(200, JSON.stringify({ EINV_STATUS: 'NOT_SUBMITTED', EINV_MESSAGE: 'bad' })).outcome, 'rejected');
  assert.equal(readAnswer(403, 'Forbidden').outcome, 'error');
  assert.equal(readAnswer(504, '').message, 'JoFotara could not be reached. Try again in a few minutes.');

  let sent: { url: string; headers: Record<string, string>; body: string } | undefined;
  const result = await send('QUJD', { clientId: 'id', secretKey: 'key' }, async (url, init) => {
    sent = { url, headers: init.headers, body: init.body };
    return { status: 200, text: async () => JSON.stringify({ EINV_STATUS: 'SUBMITTED', EINV_QR: 'Q' }) };
  });
  assert.equal(result.outcome, 'cleared');
  assert.equal(sent?.url, 'https://backend.jofotara.gov.jo/core/invoices/');
  assert.equal(sent?.headers['Client-Id'], 'id');
  assert.equal(sent?.headers['Secret-Key'], 'key');
  assert.deepEqual(JSON.parse(sent!.body), { invoice: 'QUJD' });
  const down = await send('QUJD', { clientId: 'id', secretKey: 'key' }, async () => {
    throw new Error('timeout');
  });
  assert.equal(down.outcome, 'error');
});
