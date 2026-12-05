import 'package:supabase/supabase.dart';

import '../models/invoice.dart';
import 'company_repository.dart';

/// What JoFotara (or the check before it) said about an invoice that was sent.
class SendResult {
  const SendResult({required this.status, this.problems = const [], this.message});

  final InvoiceStatus status;

  /// What to fix before the invoice can go, found before anything was sent.
  final List<String> problems;

  /// JoFotara's reason for a rejection, or why it could not be reached.
  final String? message;
}

/// Invoices and credit invoices, and sending them to JoFotara.
abstract interface class InvoicesRepository {
  /// The company's invoices, newest first, without their lines.
  Future<List<Invoice>> list(String companyId);

  /// One invoice with its customer and lines.
  Future<Invoice> get(String id);

  /// Saves a new invoice ([id] null) or a changed one, replacing its lines. Returns the saved invoice.
  Future<Invoice> save(String companyId, InvoiceDraft draft, {String? id, String? originalId, String? returnReason});

  /// Deletes a draft.
  Future<void> remove(String id);

  /// Checks the invoice and sends it to JoFotara (supabase/functions/invoice-jofotara-submit).
  Future<SendResult> send(String id);
}

const _withParts = '*, customer:customers(*), lines:invoice_lines(*), original:invoices!original_id(number)';

class SupabaseInvoicesRepository implements InvoicesRepository {
  SupabaseInvoicesRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Invoice>> list(String companyId) async => [
    for (final row
        in await _client.from('invoices').select('*, customer:customers(*)').eq('company_id', companyId).order('created_at', ascending: false).limit(500))
      Invoice.fromJson(row),
  ];

  @override
  Future<Invoice> get(String id) async => Invoice.fromJson(await _client.from('invoices').select(_withParts).eq('id', id).single());

  /// One call to invoice.save_invoice, so the invoice and its lines are saved together or not at all.
  @override
  Future<Invoice> save(String companyId, InvoiceDraft draft, {String? id, String? originalId, String? returnReason}) async {
    final fields = {
      'customer_id': draft.customerId,
      'payment': draft.payment.code,
      'note': (draft.note?.trim().isEmpty ?? true) ? null : draft.note!.trim(),
      'issue_date': ?_date(draft.issueDate),
      'original_id': ?originalId,
      'return_reason': ?returnReason,
    };
    final invoiceId = await _client.rpc<String>(
      'save_invoice',
      params: {
        'id': id,
        'company': companyId,
        'fields': fields,
        'lines': [for (final line in draft.lines) line.toJson()],
      },
    );
    return get(invoiceId);
  }

  @override
  Future<void> remove(String id) => _client.from('invoices').delete().eq('id', id);

  @override
  Future<SendResult> send(String id) async {
    try {
      final res = await _client.functions.invoke('invoice-jofotara-submit', body: {'invoice_id': id});
      return _result(res.data);
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && (details['problems'] != null || details['status'] != null)) {
        if (details['error'] is String && details['problems'] == null) {
          return SendResult(status: InvoiceStatus.fromCode(details['status'] as String?), message: details['error'] as String);
        }
        return _result(details);
      }
      throw ServiceFailure(details is Map ? (details['error'] as String? ?? 'Something went wrong. Try again.') : 'Something went wrong. Try again.');
    }
  }

  SendResult _result(Object? data) {
    final map = data is Map ? data : const <String, Object?>{};
    return SendResult(
      status: InvoiceStatus.fromCode(map['status'] as String?),
      problems: [for (final p in (map['problems'] as List<Object?>? ?? const [])) '$p'],
      message: map['message'] as String? ?? map['error'] as String?,
    );
  }
}

String? _date(DateTime? d) =>
    d == null ? null : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
