// The invoice arithmetic the app shows must match what the database stores (supabase/tests/rls_test.sql) and what
// goes to JoFotara (supabase/functions/_shared/ubl_test.ts). Same lines, same fils.
import 'package:flutter_test/flutter_test.dart';
import 'package:zirr_invoice/models/invoice.dart';
import 'package:zirr_invoice/models/item.dart';
import 'package:zirr_invoice/models/money.dart';

void main() {
  const consulting = InvoiceLine(description: 'Consulting', quantity: 3, unitPrice: 50, discount: 10);
  const travel = InvoiceLine(description: 'Travel', quantity: 1, unitPrice: 20.5);
  const books = InvoiceLine(description: 'Books', quantity: 2, unitPrice: 7.125, taxCategory: TaxCategory.exempt, taxRate: 0);

  test('totals match the database', () {
    final t = Totals.of([consulting, travel]);
    expect(t.subtotal, 170.5);
    expect(t.discount, 10);
    expect(t.tax, 25.68);
    expect(t.total, 186.18);
  });

  test('totals match the JoFotara XML, with an exempt line', () {
    final t = Totals.of([consulting, travel, books]);
    expect(t.subtotal, 184.75);
    expect(t.tax, 25.68);
    expect(t.total, 200.43);
  });

  test('a line taxed as exempt carries no tax even with a rate', () {
    const line = InvoiceLine(description: 'x', quantity: 1, unitPrice: 100, taxCategory: TaxCategory.zeroRated);
    expect(line.tax, 0);
    expect(line.toJson()['tax_rate'], 0);
  });

  test('an exempt line switched to sales tax takes the general rate', () {
    final taxed = books.copyWith(taxCategory: TaxCategory.standard);
    expect(taxed.taxRate, generalSalesTax);
    expect(taxed.tax, round3(14.25 * 0.16));
    // A line already on sales tax keeps its own rate.
    expect(consulting.copyWith(quantity: 1).taxRate, 16);
  });

  test('line problems', () {
    expect(consulting.problem, isNull);
    expect(consulting.copyWith(description: ' ').problem, 'Describe the line');
    expect(consulting.copyWith(quantity: 0).problem, 'The quantity must be more than zero');
    expect(consulting.copyWith(discount: 500).problem, 'The discount is more than the line');
  });

  test('amounts read as numbers or text, and print to the fils', () {
    expect(readNum('12.345'), 12.345);
    expect(readNum(7), 7);
    expect(formatJod(1234567.5), '1,234,567.500');
    expect(formatJod(-0.1), '-0.100');
    expect(round3(0.1 + 0.2), 0.3);
  });

  test('an invoice reads from the database row', () {
    final invoice = Invoice.fromJson({
      'id': 'a',
      'number': 'INV-000001',
      'issue_date': '2026-11-28',
      'created_at': '2026-11-28T10:00:00Z',
      'kind': 'invoice',
      'payment': 'cash',
      'subtotal': '170.500',
      'discount_total': 10,
      'tax_total': '25.680',
      'total': '186.180',
      'status': 'cleared',
      'jofotara_qr': 'QR',
      'customer': {'id': 'c', 'name': 'Al Amal', 'id_type': 'TN'},
      'lines': [
        {'position': 2, 'description': 'Travel', 'quantity': '1', 'unit_price': '20.5', 'discount': 0, 'tax_category': 'S', 'tax_rate': 16},
        {'position': 1, 'description': 'Consulting', 'quantity': 3, 'unit_price': 50, 'discount': 10, 'tax_category': 'S', 'tax_rate': '16.00'},
      ],
    });
    expect(invoice.payment, Payment.cash);
    expect(invoice.status, InvoiceStatus.cleared);
    expect(invoice.editable, isFalse);
    expect(invoice.total, 186.18);
    expect(invoice.customer?.name, 'Al Amal');
    expect(invoice.lines.map((l) => l.description), ['Consulting', 'Travel']);
    expect(Totals.of(invoice.lines).total, invoice.total);
  });

  test('a Zirr Agent draft opens in the editor', () {
    final draft = InvoiceDraft.fromAgent({
      'customer_id': null,
      'payment': 'receivable',
      'note': null,
      'lines': [
        {'description': 'Consulting hour', 'quantity': 3, 'unit_price': 50, 'tax_category': 'S'},
      ],
    });
    expect(draft.payment, Payment.receivable);
    expect(draft.lines.single.taxRate, generalSalesTax);
    expect(Totals.of(draft.lines).total, 174);
  });

  test('quantities drop trailing zeros', () {
    expect(formatQuantity(12), '12');
    expect(formatQuantity(2.5), '2.5');
    expect(formatQuantity(0.125), '0.125');
    expect(formatQuantity(10), '10');
  });
}
