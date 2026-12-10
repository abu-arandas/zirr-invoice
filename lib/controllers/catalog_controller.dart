import 'dart:async';

import 'package:get/get.dart';

import '../models/customer.dart';
import '../models/item.dart';
import '../services/catalog_repository.dart';
import 'company_controller.dart';
import 'guarded.dart';

/// The company's customers and items, for their pages and for the invoice editor.
class CatalogController extends GetxController {
  CatalogController(this._repo, this._company);

  final CatalogRepository _repo;
  final CompanyController _company;

  final customers = <Customer>[].obs;
  final items = <Item>[].obs;
  final busy = false.obs;
  final error = RxnString();

  /// False until the first load is over (or failed): the pages show their skeletons until then.
  final loaded = false.obs;

  /// Counts saves and removals, so a load that was already on its way when one happened fetches again rather than
  /// putting back the older lists.
  int _edits = 0;

  @override
  void onInit() {
    super.onInit();
    unawaited(load());
  }

  Customer? customer(String? id) => id == null ? null : customers.firstWhereOrNull((c) => c.id == id);

  Future<void> load() async {
    await guarded(busy, error, () async {
      final id = _company.id;
      List<Object> results;
      int edits;
      do {
        edits = _edits;
        results = await Future.wait([_repo.customers(id), _repo.items(id)]);
      } while (edits != _edits);
      customers.assignAll(results[0] as List<Customer>);
      items.assignAll(results[1] as List<Item>);
    });
    loaded.value = true;
  }

  Future<Customer?> saveCustomer(Customer customer) async {
    Customer? saved;
    await guarded(busy, error, () async {
      saved = await _repo.saveCustomer(_company.id, customer);
      _put(customers, saved!, (c) => c.id, (c) => c.name);
    });
    return saved;
  }

  Future<bool> removeCustomer(Customer customer) => guarded(busy, error, () async {
    await _repo.removeCustomer(customer.id);
    _edits++;
    customers.removeWhere((c) => c.id == customer.id);
  });

  Future<bool> saveItem(Item item) => guarded(busy, error, () async {
    final saved = await _repo.saveItem(_company.id, item);
    _put(items, saved, (i) => i.id, (i) => i.name);
  });

  Future<bool> removeItem(Item item) => guarded(busy, error, () async {
    await _repo.removeItem(item.id);
    _edits++;
    items.removeWhere((i) => i.id == item.id);
  });

  /// Replaces the row with [saved]'s id, or adds it, keeping the list in name order.
  void _put<T>(RxList<T> list, T saved, String Function(T) id, String Function(T) name) {
    _edits++;
    final i = list.indexWhere((x) => id(x) == id(saved));
    if (i >= 0) {
      list[i] = saved;
    } else {
      list.add(saved);
    }
    list.sort((a, b) => name(a).toLowerCase().compareTo(name(b).toLowerCase()));
  }
}
