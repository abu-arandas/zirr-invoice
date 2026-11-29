import 'package:supabase/supabase.dart';

import '../models/agent_message.dart';
import '../models/invoice.dart';
import 'company_repository.dart';

/// Zirr Agent (supabase/functions/invoice-agent): answers about the company's invoices and drafts new ones.
abstract interface class AgentService {
  Future<AgentMessage> ask(String companyId, List<AgentMessage> history, {required String locale});
}

class SupabaseAgentService implements AgentService {
  SupabaseAgentService(this._client);

  final SupabaseClient _client;

  @override
  Future<AgentMessage> ask(String companyId, List<AgentMessage> history, {required String locale}) async {
    try {
      final res = await _client.functions.invoke(
        'invoice-agent',
        body: {
          'company_id': companyId,
          'locale': locale,
          'messages': [for (final m in history) m.toJson()],
        },
      );
      final data = res.data is Map ? res.data as Map : const <String, Object?>{};
      final draft = data['draft'];
      return AgentMessage(fromUser: false, text: data['reply'] as String? ?? '', draft: draft is Map<String, Object?> ? InvoiceDraft.fromAgent(draft) : null);
    } on FunctionException catch (e) {
      final details = e.details;
      throw ServiceFailure(
        details is Map ? (details['error'] as String? ?? 'Zirr Agent could not answer. Try again.') : 'Zirr Agent could not answer. Try again.',
      );
    }
  }
}
