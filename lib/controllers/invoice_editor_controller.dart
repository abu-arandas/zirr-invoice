import 'package:get/get.dart';

import '../models/invoice.dart';
import '../models/item.dart';
import 'invoices_controller.dart';

/// The invoice editor's state: a new invoice, a draft being changed, a credit invoice, or a Zirr Agent draft.
class InvoiceEditorController extends GetxController {
  InvoiceEditorController(this._invoices, {this.editing, this.creditFor, InvoiceDraft? draft}) {
    final from = editing;
    final credited = creditFor;
    if (from != null) {
      customerId.value = from.customer?.id;
      payment.value = from.payment;
      note.value = from.note ?? '';
      issueDate.value = from.issueDate;
      lines.assignAll(from.lines);
      reason.value = from.returnReason ?? '';
    } else if (credited != null) {
      customerId.value = credited.customer?.id;
      payment.value = credited.payment;
      lines.assignAll(credited.lines);
    } else if (draft != null) {
      customerId.value = draft.customerId;
      payment.value = draft.payment;
      note.value = draft.note ?? '';
      lines.assignAll(draft.lines);
    }
  }

  final InvoicesController _invoices;

  /// The invoice being changed, or null for a new one.
  final Invoice? editing;

  /// The cleared invoice a new credit invoice corrects.
  final Invoice? creditFor;

  final customerId = RxnString();
  final payment = Payment.receivable.obs;
  final note = ''.obs;
  final reason = ''.obs;
  final issueDate = DateTime.now().obs;
  final lines = <InvoiceLine>[].obs;
  final error = RxnString();

  bool get isCredit => creditFor != null || (editing?.isCredit ?? false);

  Totals get totals => Totals.of(lines);

  void addItem(Item item) => lines.add(InvoiceLine.fromItem(item));

  void addBlank() => lines.add(const InvoiceLine(description: '', quantity: 1, unitPrice: 0));

  void updateLine(int index, InvoiceLine line) => lines[index] = line;

  void removeLine(int index) => lines.removeAt(index);

  /// Why the invoice cannot be saved yet, or null.
  String? get problem {
    if (lines.isEmpty) return 'Add at least one line';
    for (final line in lines) {
      final p = line.problem;
      if (p != null) return p;
    }
    if (payment.value == Payment.receivable && customerId.value == null) return 'Choose the customer for an invoice on credit';
    if (isCredit && reason.value.trim().isEmpty) return 'Say why the invoice is credited';
    final original = creditFor;
    if (original != null && totals.total > original.total) return 'A credit cannot be more than the invoice';
    return null;
  }

  Future<Invoice?> save() async {
    final p = problem;
    error.value = p;
    if (p != null) return null;
    final draft = InvoiceDraft(customerId: customerId.value, payment: payment.value, note: note.value, lines: lines.toList(), issueDate: issueDate.value);
    final saved = await _invoices.save(draft, id: editing?.id, originalId: creditFor?.id, returnReason: isCredit ? reason.value.trim() : null);
    error.value = _invoices.error.value;
    return saved;
  }
}
