import 'customer.dart';
import 'item.dart';
import 'money.dart';

enum Payment {
  cash('cash', 'Cash'),
  receivable('receivable', 'On credit');

  const Payment(this.code, this.label);

  final String code;
  final String label;

  static Payment fromCode(String? code) => code == 'cash' ? cash : receivable;
}

/// Where an invoice is on its way to JoFotara.
enum InvoiceStatus {
  draft('draft', 'Draft'),
  ready('ready', 'Ready to send'),
  cleared('cleared', 'Cleared'),
  rejected('rejected', 'Rejected');

  const InvoiceStatus(this.code, this.label);

  final String code;
  final String label;

  static InvoiceStatus fromCode(String? code) => values.firstWhere((s) => s.code == code, orElse: () => draft);
}

/// One line of an invoice. Amounts are worked out here the same way the database and the JoFotara XML do.
class InvoiceLine {
  const InvoiceLine({
    required this.description,
    required this.quantity,
    required this.unitPrice,
    this.discount = 0,
    this.taxCategory = TaxCategory.standard,
    this.taxRate = generalSalesTax,
  });

  factory InvoiceLine.fromJson(Map<String, Object?> json) => InvoiceLine(
    description: json['description']! as String,
    quantity: readNum(json['quantity']),
    unitPrice: readNum(json['unit_price']),
    discount: readNum(json['discount']),
    taxCategory: TaxCategory.fromCode(json['tax_category'] as String?),
    taxRate: readNum(json['tax_rate']),
  );

  factory InvoiceLine.fromItem(Item item, {double quantity = 1}) =>
      InvoiceLine(description: item.name, quantity: quantity, unitPrice: item.unitPrice, taxCategory: item.taxCategory, taxRate: item.taxRate);

  final String description;
  final double quantity;
  final double unitPrice;
  final double discount;
  final TaxCategory taxCategory;
  final double taxRate;

  double get gross => round3(quantity * unitPrice);
  double get net => round3(gross - discount);
  double get tax => round3(net * effectiveRate / 100);
  double get effectiveRate => taxCategory == TaxCategory.standard ? taxRate : 0;

  /// Why this line cannot be saved, or null.
  String? get problem {
    if (description.trim().isEmpty) return 'Describe the line';
    if (quantity <= 0) return 'The quantity must be more than zero';
    if (unitPrice < 0 || discount < 0) return 'Amounts cannot be negative';
    if (discount > gross) return 'The discount is more than the line';
    return null;
  }

  /// The line as invoice.save_invoice takes it; the database adds the invoice, the company and the position.
  Map<String, Object?> toJson() => {
    'description': description.trim(),
    'quantity': round3(quantity),
    'unit_price': round3(unitPrice),
    'discount': round3(discount),
    'tax_category': taxCategory.code,
    'tax_rate': effectiveRate,
  };

  /// A line moved to sales tax from exempt or zero-rated (rate 0) takes the general rate; its own rate otherwise.
  InvoiceLine copyWith({String? description, double? quantity, double? unitPrice, double? discount, TaxCategory? taxCategory}) {
    final category = taxCategory ?? this.taxCategory;
    return InvoiceLine(
      description: description ?? this.description,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      discount: discount ?? this.discount,
      taxCategory: category,
      taxRate: category == TaxCategory.standard && taxRate == 0 ? generalSalesTax : taxRate,
    );
  }
}

/// What a set of lines adds up to.
class Totals {
  const Totals({required this.subtotal, required this.discount, required this.tax});

  factory Totals.of(Iterable<InvoiceLine> lines) {
    var subtotal = 0.0;
    var discount = 0.0;
    var tax = 0.0;
    for (final l in lines) {
      subtotal += l.gross;
      discount += l.discount;
      tax += l.tax;
    }
    return Totals(subtotal: round3(subtotal), discount: round3(discount), tax: round3(tax));
  }

  final double subtotal;
  final double discount;
  final double tax;

  double get total => round3(subtotal - discount + tax);
}

/// An invoice or a credit invoice, with JoFotara's answer once it has one.
class Invoice {
  const Invoice({
    required this.id,
    required this.number,
    required this.issueDate,
    required this.createdAt,
    this.isCredit = false,
    this.customer,
    this.payment = Payment.receivable,
    this.note,
    this.originalId,
    this.originalNumber,
    this.returnReason,
    this.subtotal = 0,
    this.discountTotal = 0,
    this.taxTotal = 0,
    this.total = 0,
    this.status = InvoiceStatus.draft,
    this.qr,
    this.message,
    this.lines = const [],
  });

  factory Invoice.fromJson(Map<String, Object?> json) {
    final customer = json['customer'];
    final original = json['original'];
    final lines = (json['lines'] as List<Object?>? ?? const []).cast<Map<String, Object?>>().toList()
      ..sort((a, b) => (a['position']! as int).compareTo(b['position']! as int));
    return Invoice(
      id: json['id']! as String,
      number: json['number']! as String,
      issueDate: DateTime.parse(json['issue_date']! as String),
      createdAt: DateTime.parse(json['created_at']! as String),
      isCredit: json['kind'] == 'credit',
      customer: customer is Map<String, Object?> ? Customer.fromJson(customer) : null,
      payment: Payment.fromCode(json['payment'] as String?),
      note: json['note'] as String?,
      originalId: json['original_id'] as String?,
      originalNumber: original is Map<String, Object?> ? original['number'] as String? : null,
      returnReason: json['return_reason'] as String?,
      subtotal: readNum(json['subtotal']),
      discountTotal: readNum(json['discount_total']),
      taxTotal: readNum(json['tax_total']),
      total: readNum(json['total']),
      status: InvoiceStatus.fromCode(json['status'] as String?),
      qr: json['jofotara_qr'] as String?,
      message: json['jofotara_message'] as String?,
      lines: [for (final l in lines) InvoiceLine.fromJson(l)],
    );
  }

  final String id;
  final String number;
  final DateTime issueDate;
  final DateTime createdAt;
  final bool isCredit;
  final Customer? customer;
  final Payment payment;
  final String? note;
  final String? originalId;
  final String? originalNumber;
  final String? returnReason;
  final double subtotal;
  final double discountTotal;
  final double taxTotal;
  final double total;
  final InvoiceStatus status;

  /// JoFotara's QR code for a cleared invoice.
  final String? qr;

  /// JoFotara's reason for a rejection, or the last sending error.
  final String? message;
  final List<InvoiceLine> lines;

  /// A cleared invoice is a tax document and never changes.
  bool get editable => status != InvoiceStatus.cleared;
}

/// What a person sets on an invoice before it is saved: the editor's state, and what Zirr Agent drafts.
class InvoiceDraft {
  const InvoiceDraft({this.customerId, this.payment = Payment.receivable, this.note, this.lines = const [], this.issueDate});

  /// Reads the draft_invoice tool's answer (supabase/functions/invoice-agent).
  factory InvoiceDraft.fromAgent(Map<String, Object?> json) => InvoiceDraft(
    customerId: json['customer_id'] as String?,
    payment: Payment.fromCode(json['payment'] as String?),
    note: json['note'] as String?,
    lines: [
      for (final l in (json['lines'] as List<Object?>? ?? const []).cast<Map<String, Object?>>())
        InvoiceLine(
          description: l['description'] as String? ?? '',
          quantity: readNum(l['quantity']),
          unitPrice: readNum(l['unit_price']),
          taxCategory: TaxCategory.fromCode(l['tax_category'] as String?),
        ),
    ],
  );

  final String? customerId;
  final Payment payment;
  final String? note;
  final List<InvoiceLine> lines;
  final DateTime? issueDate;
}
