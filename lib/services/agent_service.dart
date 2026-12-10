import 'dart:async';
import 'dart:convert';

import 'package:supabase/supabase.dart';

import '../models/agent_message.dart';
import '../models/invoice.dart';
import 'company_repository.dart';

/// Zirr Agent (supabase/functions/invoice-agent): answers about the company's invoices and drafts new ones.
abstract interface class AgentService {
  /// The reply, as it is written: each event adds text, starts it over, or brings the draft (see [AgentChunk]).
  Stream<AgentChunk> reply(String companyId, List<AgentMessage> history, {required String locale});
}

/// A piece of Zirr Agent's reply: [text] to add, or, when [restart] is set, the reply so far is replaced by [text].
/// The last piece may carry the invoice [draft] the agent prepared.
class AgentChunk {
  const AgentChunk(this.text, {this.restart = false, this.draft});

  final String text;
  final bool restart;
  final InvoiceDraft? draft;
}

class SupabaseAgentService implements AgentService {
  SupabaseAgentService(this._client);

  final SupabaseClient _client;

  static const _failed = 'Zirr Agent could not answer. Try again.';

  @override
  Stream<AgentChunk> reply(String companyId, List<AgentMessage> history, {required String locale}) async* {
    final FunctionResponse res;
    try {
      res = await _client.functions.invoke(
        'invoice-agent',
        body: {
          'company_id': companyId,
          'locale': locale,
          'stream': true,
          'messages': [for (final m in history) m.toJson()],
        },
      );
    } on FunctionException catch (e) {
      final details = e.details;
      throw ServiceFailure(details is Map ? (details['error'] as String? ?? _failed) : _failed);
    }
    final data = res.data;
    // A function deployed before streaming answers in one piece.
    if (data is! Stream<List<int>>) {
      final map = data is Map ? data : const <String, Object?>{};
      yield AgentChunk(map['reply'] as String? ?? '', draft: _draft(map['draft']));
      return;
    }
    await for (final line in data.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final event = jsonDecode(line.substring(5).trim());
      if (event is! Map) continue;
      if (event['error'] case final String message) throw ServiceFailure(message);
      if (event['reset'] == true) yield const AgentChunk('', restart: true);
      if (event['replace'] case final String text) yield AgentChunk(text, restart: true);
      if (event['text'] case final String text) yield AgentChunk(text);
      if (_draft(event['draft']) case final draft?) yield AgentChunk('', draft: draft);
    }
  }

  static InvoiceDraft? _draft(Object? json) => json is Map<String, Object?> ? InvoiceDraft.fromAgent(json) : null;
}
