import 'package:supabase/supabase.dart';

import '../models/customer.dart';
import '../models/item.dart';

/// A company's customers and items.
abstract interface class CatalogRepository {
  Future<List<Customer>> customers(String companyId);

  /// Adds the customer when its id is empty, otherwise changes it.
  Future<Customer> saveCustomer(String companyId, Customer customer);

  Future<void> removeCustomer(String id);

  Future<List<Item>> items(String companyId);

  Future<Item> saveItem(String companyId, Item item);

  Future<void> removeItem(String id);
}

class SupabaseCatalogRepository implements CatalogRepository {
  SupabaseCatalogRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Customer>> customers(String companyId) async => [
    for (final row in await _client.from('customers').select().eq('company_id', companyId).order('name')) Customer.fromJson(row),
  ];

  @override
  Future<Customer> saveCustomer(String companyId, Customer customer) async {
    final table = _client.from('customers');
    final row = customer.id.isEmpty
        ? await table.insert({...customer.toJson(), 'company_id': companyId}).select().single()
        : await table.update(customer.toJson()).eq('id', customer.id).select().single();
    return Customer.fromJson(row);
  }

  @override
  Future<void> removeCustomer(String id) => _client.from('customers').delete().eq('id', id);

  @override
  Future<List<Item>> items(String companyId) async => [
    for (final row in await _client.from('items').select().eq('company_id', companyId).order('name')) Item.fromJson(row),
  ];

  @override
  Future<Item> saveItem(String companyId, Item item) async {
    final table = _client.from('items');
    final row = item.id.isEmpty
        ? await table.insert({...item.toJson(), 'company_id': companyId}).select().single()
        : await table.update(item.toJson()).eq('id', item.id).select().single();
    return Item.fromJson(row);
  }

  @override
  Future<void> removeItem(String id) => _client.from('items').delete().eq('id', id);
}
