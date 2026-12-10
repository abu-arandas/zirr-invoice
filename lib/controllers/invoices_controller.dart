import 'dart:async';

import 'package:get/get.dart';

import '../models/invoice.dart';
import '../models/money.dart';
import '../services/invoices_repository.dart';
import 'company_controller.dart';
import 'guarded.dart';

/// The invoice list, the dashboard's numbers, and one open invoice.
class InvoicesController extends GetxController {
  InvoicesController(this._repo, this._company);

  final InvoicesRepository _repo;
  final CompanyController _company;

  final invoices = <Invoice>[].obs;
  final busy = false.obs;
  final error = RxnString();

  /// False until the first load is over (or failed): the pages show their skeletons until then.
  final loaded = false.obs;

  /// The invoice open on the detail page, with its lines.
  final current = Rxn<Invoice>();

  /// What stopped the last send before it went: shown as a list to fix.
  final problems = <String>[].obs;
  final filter = Rxn<InvoiceStatus>();

  @override
  void onInit() {
    super.onInit();
    unawaited(load());
  }

  List<Invoice> get shown => filter.value == null ? invoices : invoices.where((i) => i.status == filter.value).toList();

  Iterable<Invoice> get _thisMonth {
    final now = DateTime.now();
    return invoices.where((i) => i.issueDate.year == now.year && i.issueDate.month == now.month && i.status == InvoiceStatus.cleared);
  }

  /// Cleared sales this month, credits taken off.
  double get salesThisMonth => round3(_thisMonth.fold(0.0, (sum, i) => sum + (i.isCredit ? -i.total : i.total)));

  /// Sales tax on this month's cleared invoices, credits taken off.
  double get taxThisMonth => round3(_thisMonth.fold(0.0, (sum, i) => sum + (i.isCredit ? -i.taxTotal : i.taxTotal)));

  int count(InvoiceStatus status) => invoices.where((i) => i.status == status).length;

  Future<void> load() async {
    await guarded(busy, error, () async => invoices.assignAll(await _repo.list(_company.id)));
    loaded.value = true;
  }

  Future<void> open(String id) async {
    problems.clear();
    current.value = null;
    await guarded(busy, error, () async => current.value = await _repo.get(id));
  }

  Future<Invoice?> save(InvoiceDraft draft, {String? id, String? originalId, String? returnReason}) async {
    Invoice? saved;
    await guarded(busy, error, () async {
      saved = await _repo.save(_company.id, draft, id: id, originalId: originalId, returnReason: returnReason);
      _replace(saved!);
      current.value = saved;
    });
    return saved;
  }

  Future<bool> remove(Invoice invoice) => guarded(busy, error, () async {
    await _repo.remove(invoice.id);
    invoices.removeWhere((i) => i.id == invoice.id);
    if (current.value?.id == invoice.id) current.value = null;
  });

  /// Sends the open invoice to JoFotara and reloads it with the answer.
  Future<SendResult?> send() async {
    final invoice = current.value;
    if (invoice == null) return null;
    SendResult? result;
    problems.clear();
    await guarded(busy, error, () async {
      result = await _repo.send(invoice.id);
      problems.assignAll(result!.problems);
      final fresh = await _repo.get(invoice.id);
      current.value = fresh;
      _replace(fresh);
    });
    return result;
  }

  void _replace(Invoice invoice) {
    final i = invoices.indexWhere((x) => x.id == invoice.id);
    if (i >= 0) {
      invoices[i] = invoice;
    } else {
      invoices.insert(0, invoice);
    }
  }
}
