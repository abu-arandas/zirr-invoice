import 'package:supabase/supabase.dart';

import '../models/company.dart';

/// The signed-in person's company, and its JoFotara link.
abstract interface class CompanyRepository {
  /// The first company the person belongs to, or null before they set one up.
  Future<Company?> current();

  Future<Company> create({required String name, required String taxNumber, required String incomeSource, String? phone, String? address});

  Future<Company> update(Company company);

  /// Companies the person owns that run other Zirr products but not Zirr Invoice.
  Future<List<OtherCompany>> others();

  /// Starts Zirr Invoice for one of [others], saving its tax number first when it has none.
  Future<Company> addTo(String companyId, {required String incomeSource, String? taxNumber});

  /// Stores the JoFotara Client ID and Secret Key (owners only). They are never read back.
  Future<void> linkJoFotara(String companyId, {required String clientId, required String secretKey});

  Future<void> unlinkJoFotara(String companyId);
}

/// A failure with a message the screen can show as it is.
class ServiceFailure implements Exception {
  const ServiceFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseCompanyRepository implements CompanyRepository {
  SupabaseCompanyRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<Company?> current() async {
    final row = await _client.from('companies').select().order('created_at').limit(1).maybeSingle();
    return row == null ? null : Company.fromJson(row);
  }

  @override
  Future<Company> create({required String name, required String taxNumber, required String incomeSource, String? phone, String? address}) async {
    final row = await _client
        .rpc<Map<String, dynamic>>(
          'create_company',
          params: {'name': name, 'tax_number': taxNumber, 'income_source': incomeSource, 'phone': phone, 'address': address},
        )
        .single();
    return Company.fromJson(row);
  }

  @override
  Future<Company> update(Company company) async => Company.fromJson(
    // The name, tax number, phone and address are the shared Zirr company's; update_company saves both halves.
    await _client.rpc<Map<String, dynamic>>('update_company', params: {'id': company.id, ...company.toProfileJson()}).single(),
  );

  @override
  Future<List<OtherCompany>> others() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return const [];
    final rows = await _client
        .schema('zirr')
        .from('company_members')
        .select('company:companies(id, name, tax_number)')
        .eq('user_id', userId)
        .eq('role', 'owner');
    return [
      for (final row in rows)
        if (row['company'] case final Map<String, dynamic> company) OtherCompany.fromJson(company),
    ];
  }

  @override
  Future<Company> addTo(String companyId, {required String incomeSource, String? taxNumber}) async {
    if (taxNumber != null) await _client.schema('zirr').from('companies').update({'tax_number': taxNumber}).eq('id', companyId);
    final row = await _client.rpc<Map<String, dynamic>?>('add_to_company', params: {'company': companyId, 'income_source': incomeSource}).maybeSingle();
    // Nothing comes back when the company's Zirr Invoice subscription was paused or ended.
    if (row == null) throw const ServiceFailure('Zirr Invoice is paused for this company. Contact Arandas Tech to open it again.');
    return Company.fromJson(row);
  }

  @override
  Future<void> linkJoFotara(String companyId, {required String clientId, required String secretKey}) =>
      _invoke('invoice-jofotara-link', {'company_id': companyId, 'client_id': clientId, 'secret_key': secretKey});

  @override
  Future<void> unlinkJoFotara(String companyId) => _invoke('invoice-jofotara-link', {'company_id': companyId, 'unlink': true});

  Future<void> _invoke(String name, Map<String, Object?> body) async {
    try {
      await _client.functions.invoke(name, body: body);
    } on FunctionException catch (e) {
      throw ServiceFailure(_messageOf(e.details) ?? 'Something went wrong. Try again.');
    }
  }
}

/// The `error` an Edge Function answered with, if any.
String? _messageOf(Object? details) => details is Map ? details['error'] as String? : null;
