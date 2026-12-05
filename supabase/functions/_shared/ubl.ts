// Builds the UBL 2.1 invoice XML that JoFotara (Jordan's national e-invoicing system) accepts, from an invoice as
// it is stored. Plain TypeScript with no Deno or Node APIs, so the Edge Functions use it and
// `node --experimental-strip-types --test supabase/functions/_shared/ubl_test.ts` tests it.
//
// The layout follows the ISTD developer guide (v1.5) as summarised in supabase/functions/README.md. Points the guide
// is strict about: ProfileID reporting:1.0, the opening Invoice tag on one line, amounts to 3 decimals, no negative
// numbers, and the same UUID on every retry.

export type Payment = 'cash' | 'receivable';
export type TaxCategory = 'S' | 'Z' | 'O';
export type BuyerIdType = 'NIN' | 'PN' | 'TN';

export interface UblLine {
  description: string;
  quantity: number;
  unitPrice: number;
  discount: number;
  taxCategory: TaxCategory;
  taxRate: number;
}

export interface UblInvoice {
  number: string;
  uuid: string;
  counter: number;
  issueDate: string; // yyyy-mm-dd
  kind: 'invoice' | 'credit';
  payment: Payment;
  note?: string | null;
  seller: { taxNumber: string; name: string; incomeSource: string };
  buyer?: {
    name: string;
    idType: BuyerIdType;
    idNumber?: string | null;
    phone?: string | null;
    postalCode?: string | null;
    cityCode?: string | null;
  } | null;
  /// The invoice a credit corrects. Its lines, when given, are what the credit lines are checked against.
  original?: { number: string; uuid: string; total: number; payment?: Payment; lines?: UblLine[] } | null;
  returnReason?: string | null;
  lines: UblLine[];
}

export interface Totals {
  subtotal: number;
  discount: number;
  tax: number;
  total: number;
}

/// The ISTD sample invoices write currencyID="JO" on amounts, not the ISO code JOD. Kept in one place in case the
/// department changes it.
export const CURRENCY_ATTR = 'JO';

export const round3 = (n: number) => Math.round((n + Number.EPSILON) * 1000) / 1000;
const amount = (n: number) => round3(n).toFixed(3);

/// The three-digit invoice type JoFotara reads from InvoiceTypeCode's name: trade type (0 local), payment
/// (1 cash, 2 receivable), and family (2 general sales tax). The MVP issues local general-sales-tax invoices.
export function typeName(payment: Payment): string {
  return `0${payment === 'cash' ? 1 : 2}2`;
}

export function lineAmounts(line: UblLine) {
  const gross = round3(line.quantity * line.unitPrice);
  const net = round3(gross - line.discount);
  const tax = round3((net * line.taxRate) / 100);
  return { gross, net, tax };
}

export function totals(lines: UblLine[]): Totals {
  let subtotal = 0, discount = 0, tax = 0;
  for (const l of lines) {
    const a = lineAmounts(l);
    subtotal += a.gross;
    discount += l.discount;
    tax += a.tax;
  }
  subtotal = round3(subtotal);
  discount = round3(discount);
  tax = round3(tax);
  return { subtotal, discount, tax, total: round3(subtotal - discount + tax) };
}

/// Why the invoice cannot go to JoFotara as it is, in plain English; empty when it can.
export function problems(inv: UblInvoice): string[] {
  const out: string[] = [];
  if (!/^[0-9]{6,15}$/.test(inv.seller.taxNumber)) out.push('The company tax number must be 6 to 15 digits.');
  if (!/^[0-9]+$/.test(inv.seller.incomeSource)) out.push('The income source sequence must be digits.');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(inv.issueDate)) out.push('The issue date must be yyyy-mm-dd.');
  if (inv.lines.length === 0) out.push('Add at least one line.');
  for (const [i, l] of inv.lines.entries()) {
    if (!(l.quantity > 0)) out.push(`Line ${i + 1}: the quantity must be more than zero.`);
    if (l.unitPrice < 0 || l.discount < 0) out.push(`Line ${i + 1}: amounts cannot be negative.`);
    if (l.discount > round3(l.quantity * l.unitPrice)) out.push(`Line ${i + 1}: the discount is more than the line.`);
    if (l.taxCategory !== 'S' && l.taxRate !== 0) out.push(`Line ${i + 1}: exempt and zero-rated lines have no tax.`);
  }
  const total = totals(inv.lines).total;
  if (inv.payment === 'receivable' && !inv.buyer?.name) out.push('A receivable invoice needs a customer.');
  // The ISTD rule names invoices "above" JOD 10,000; one of exactly 10,000 is asked for too, which is never wrong.
  if (inv.payment === 'cash' && total >= 10000 && !inv.buyer?.name) out.push('A cash invoice of JOD 10,000 or more needs a customer.');
  if (inv.buyer?.phone && !/^[0-9]{9,14}$/.test(inv.buyer.phone)) out.push('The customer phone must be 9 to 14 digits.');
  if (inv.buyer?.postalCode && inv.buyer.postalCode.length > 5) out.push('The customer postal code is at most 5 characters.');
  if (inv.kind === 'credit') {
    if (!inv.original) out.push('A credit invoice must point at the invoice it corrects.');
    if (!inv.returnReason) out.push('A credit invoice needs a reason.');
    if (inv.original && total > inv.original.total) out.push('A credit invoice cannot be more than the invoice it corrects.');
    // JoFotara reads a credit's type from the original and returns lines as they were invoiced: same item and
    // price, never more than was sold.
    if (inv.original?.payment && inv.original.payment !== inv.payment) out.push('A credit invoice keeps the payment type of the invoice it corrects.');
    const sold = inv.original?.lines;
    if (sold) {
      for (const [i, l] of inv.lines.entries()) {
        const match = sold.find((o) => o.description.trim() === l.description.trim() && round3(o.unitPrice) === round3(l.unitPrice) && o.taxCategory === l.taxCategory);
        if (!match) out.push(`Line ${i + 1}: a credit line must be one of the invoice's lines, at the same price.`);
        else if (l.quantity > match.quantity) out.push(`Line ${i + 1}: more is returned than was invoiced.`);
      }
    }
  }
  return out;
}

const esc = (s: string) =>
  s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&apos;');
const cur = `currencyID="${CURRENCY_ATTR}"`;

export function buildXml(inv: UblInvoice): string {
  const t = totals(inv.lines);
  const credit = inv.kind === 'credit';
  const buyer = inv.buyer;
  const parts: string[] = [];
  parts.push('<?xml version="1.0" encoding="UTF-8"?>');
  // One line: JoFotara answers "Invalid Invoice Minification" when the opening tag is split.
  parts.push(
    '<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2" ' +
      'xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2" ' +
      'xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2" ' +
      'xmlns:ext="urn:oasis:names:specification:ubl:schema:xsd:CommonExtensionComponents-2">',
  );
  parts.push('<cbc:ProfileID>reporting:1.0</cbc:ProfileID>');
  parts.push(`<cbc:ID>${esc(inv.number)}</cbc:ID>`);
  parts.push(`<cbc:UUID>${esc(inv.uuid)}</cbc:UUID>`);
  parts.push(`<cbc:IssueDate>${inv.issueDate}</cbc:IssueDate>`);
  parts.push(`<cbc:InvoiceTypeCode name="${typeName(inv.payment)}">${credit ? 381 : 388}</cbc:InvoiceTypeCode>`);
  if (inv.note) parts.push(`<cbc:Note>${esc(inv.note)}</cbc:Note>`);
  parts.push('<cbc:DocumentCurrencyCode>JOD</cbc:DocumentCurrencyCode>');
  parts.push('<cbc:TaxCurrencyCode>JOD</cbc:TaxCurrencyCode>');
  if (credit && inv.original) {
    parts.push(
      '<cac:BillingReference><cac:InvoiceDocumentReference>' +
        `<cbc:ID>${esc(inv.original.number)}</cbc:ID><cbc:UUID>${esc(inv.original.uuid)}</cbc:UUID>` +
        `<cbc:DocumentDescription>${amount(inv.original.total)}</cbc:DocumentDescription>` +
        '</cac:InvoiceDocumentReference></cac:BillingReference>',
    );
  }
  parts.push(`<cac:AdditionalDocumentReference><cbc:ID>ICV</cbc:ID><cbc:UUID>${inv.counter}</cbc:UUID></cac:AdditionalDocumentReference>`);
  parts.push(
    '<cac:AccountingSupplierParty><cac:Party>' +
      '<cac:PostalAddress><cac:Country><cbc:IdentificationCode>JO</cbc:IdentificationCode></cac:Country></cac:PostalAddress>' +
      `<cac:PartyTaxScheme><cbc:CompanyID>${esc(inv.seller.taxNumber)}</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme>` +
      `<cac:PartyLegalEntity><cbc:RegistrationName>${esc(inv.seller.name)}</cbc:RegistrationName></cac:PartyLegalEntity>` +
      '</cac:Party></cac:AccountingSupplierParty>',
  );
  const buyerParts: string[] = ['<cac:AccountingCustomerParty><cac:Party>'];
  if (buyer?.idNumber) buyerParts.push(`<cac:PartyIdentification><cbc:ID schemeID="${buyer.idType}">${esc(buyer.idNumber)}</cbc:ID></cac:PartyIdentification>`);
  buyerParts.push('<cac:PostalAddress>');
  if (buyer?.postalCode) buyerParts.push(`<cbc:PostalZone>${esc(buyer.postalCode)}</cbc:PostalZone>`);
  if (buyer?.cityCode) buyerParts.push(`<cbc:CountrySubentityCode>${esc(buyer.cityCode)}</cbc:CountrySubentityCode>`);
  buyerParts.push('<cac:Country><cbc:IdentificationCode>JO</cbc:IdentificationCode></cac:Country></cac:PostalAddress>');
  buyerParts.push('<cac:PartyTaxScheme><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme>');
  if (buyer?.name) buyerParts.push(`<cac:PartyLegalEntity><cbc:RegistrationName>${esc(buyer.name)}</cbc:RegistrationName></cac:PartyLegalEntity>`);
  buyerParts.push('</cac:Party>');
  if (buyer?.phone) buyerParts.push(`<cac:AccountingContact><cbc:Telephone>${esc(buyer.phone)}</cbc:Telephone></cac:AccountingContact>`);
  buyerParts.push('</cac:AccountingCustomerParty>');
  parts.push(buyerParts.join(''));
  parts.push(
    `<cac:SellerSupplierParty><cac:Party><cac:PartyIdentification><cbc:ID>${esc(inv.seller.incomeSource)}</cbc:ID></cac:PartyIdentification></cac:Party></cac:SellerSupplierParty>`,
  );
  if (credit) {
    parts.push(
      `<cac:PaymentMeans><cbc:PaymentMeansCode listID="UN/ECE 4461">10</cbc:PaymentMeansCode><cbc:InstructionNote>${esc(inv.returnReason ?? '')}</cbc:InstructionNote></cac:PaymentMeans>`,
    );
  }
  parts.push(
    `<cac:AllowanceCharge><cbc:ChargeIndicator>false</cbc:ChargeIndicator><cbc:AllowanceChargeReason>discount</cbc:AllowanceChargeReason><cbc:Amount ${cur}>${amount(t.discount)}</cbc:Amount></cac:AllowanceCharge>`,
  );
  parts.push(`<cac:TaxTotal><cbc:TaxAmount ${cur}>${amount(t.tax)}</cbc:TaxAmount></cac:TaxTotal>`);
  parts.push(
    '<cac:LegalMonetaryTotal>' +
      `<cbc:TaxExclusiveAmount ${cur}>${amount(t.subtotal)}</cbc:TaxExclusiveAmount>` +
      `<cbc:TaxInclusiveAmount ${cur}>${amount(t.total)}</cbc:TaxInclusiveAmount>` +
      `<cbc:AllowanceTotalAmount ${cur}>${amount(t.discount)}</cbc:AllowanceTotalAmount>` +
      `<cbc:PayableAmount ${cur}>${amount(t.total)}</cbc:PayableAmount>` +
      '</cac:LegalMonetaryTotal>',
  );
  inv.lines.forEach((l, i) => {
    const a = lineAmounts(l);
    parts.push(
      '<cac:InvoiceLine>' +
        `<cbc:ID>${i + 1}</cbc:ID>` +
        `<cbc:InvoicedQuantity unitCode="PCE">${amount(l.quantity)}</cbc:InvoicedQuantity>` +
        `<cbc:LineExtensionAmount ${cur}>${amount(a.net)}</cbc:LineExtensionAmount>` +
        '<cac:TaxTotal>' +
        `<cbc:TaxAmount ${cur}>${amount(a.tax)}</cbc:TaxAmount>` +
        `<cbc:RoundingAmount ${cur}>${amount(a.net + a.tax)}</cbc:RoundingAmount>` +
        `<cac:TaxSubtotal><cbc:TaxAmount ${cur}>${amount(a.tax)}</cbc:TaxAmount>` +
        `<cac:TaxCategory><cbc:ID schemeAgencyID="6" schemeID="UN/ECE 5305">${l.taxCategory}</cbc:ID>` +
        `<cbc:Percent>${l.taxRate}</cbc:Percent>` +
        '<cac:TaxScheme><cbc:ID schemeAgencyID="6" schemeID="UN/ECE 5153">VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory>' +
        '</cac:TaxSubtotal></cac:TaxTotal>' +
        `<cac:Item><cbc:Name>${esc(l.description)}</cbc:Name></cac:Item>` +
        `<cac:Price><cbc:PriceAmount ${cur}>${amount(l.unitPrice)}</cbc:PriceAmount>` +
        `<cac:AllowanceCharge><cbc:ChargeIndicator>false</cbc:ChargeIndicator><cbc:AllowanceChargeReason>DISCOUNT</cbc:AllowanceChargeReason><cbc:Amount ${cur}>${amount(l.discount)}</cbc:Amount></cac:AllowanceCharge>` +
        '</cac:Price></cac:InvoiceLine>',
    );
  });
  parts.push('</Invoice>');
  return parts.join('\n');
}

/// UTF-8 safe base64, for the {"invoice": "..."} body JoFotara takes.
export function toBase64(text: string): string {
  const bytes = new TextEncoder().encode(text);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}
