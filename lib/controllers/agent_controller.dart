import 'package:get/get.dart';

import '../models/agent_message.dart';
import '../services/agent_service.dart';
import 'company_controller.dart';
import 'guarded.dart';
import 'session_controller.dart';

/// A conversation with Zirr Agent, kept while the app is open. The reply appears as Zirr Agent writes it.
class AgentController extends GetxController {
  AgentController(this._agent, this._company, this._session);

  final AgentService _agent;
  final CompanyController _company;
  final SessionController _session;

  final messages = <AgentMessage>[].obs;
  final busy = false.obs;
  final error = RxnString();

  /// Whether Zirr Agent is thinking and has not written anything yet.
  bool get thinking => busy.value && (messages.isEmpty || messages.last.fromUser);

  Future<void> ask(String text) async {
    if (text.trim().isEmpty || busy.value) return;
    messages.add(AgentMessage(fromUser: true, text: text.trim()));
    final history = messages.toList();
    await guarded(busy, error, () async {
      var reply = '';
      await for (final chunk in _agent.reply(_company.id, history, locale: _session.locale.value.languageCode)) {
        reply = chunk.restart ? chunk.text : reply + chunk.text;
        final draft = chunk.draft ?? (messages.last.fromUser ? null : messages.last.draft);
        final message = AgentMessage(fromUser: false, text: reply, draft: draft);
        if (messages.last.fromUser) {
          messages.add(message);
        } else {
          messages.last = message;
        }
      }
    });
  }

  void clear() {
    messages.clear();
    error.value = null;
  }
}
