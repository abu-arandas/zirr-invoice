import 'package:get/get.dart';

import '../models/agent_message.dart';
import '../services/agent_service.dart';
import 'company_controller.dart';
import 'guarded.dart';
import 'session_controller.dart';

/// A conversation with Zirr Agent, kept while the app is open.
class AgentController extends GetxController {
  AgentController(this._agent, this._company, this._session);

  final AgentService _agent;
  final CompanyController _company;
  final SessionController _session;

  final messages = <AgentMessage>[].obs;
  final busy = false.obs;
  final error = RxnString();

  Future<void> ask(String text) async {
    if (text.trim().isEmpty || busy.value) return;
    messages.add(AgentMessage(fromUser: true, text: text.trim()));
    await guarded(busy, error, () async {
      messages.add(await _agent.ask(_company.id, messages.toList(), locale: _session.locale.value.languageCode));
    });
  }

  void clear() {
    messages.clear();
    error.value = null;
  }
}
