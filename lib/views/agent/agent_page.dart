import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../controllers/agent_controller.dart';
import '../../models/agent_message.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../invoices/invoice_editor_page.dart';

/// Zirr Agent: ask about invoices in Arabic or English, or have it draft one.
class AgentPage extends StatefulWidget {
  const AgentPage({super.key});

  @override
  State<AgentPage> createState() => _AgentPageState();
}

class _AgentPageState extends State<AgentPage> {
  final _text = TextEditingController();
  final _agent = Get.find<AgentController>();

  static const _starters = ['Why was my last invoice rejected?', 'How much sales tax did we invoice this month?', 'Draft an invoice for 3 consulting hours'];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask([String? text]) async {
    final q = text ?? _text.text;
    _text.clear();
    await _agent.ask(q);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          child: Obx(() {
            final messages = _agent.messages;
            if (messages.isEmpty) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    PopIn(child: Icon(Icons.auto_awesome, size: 48, color: scheme.secondary)),
                    const SizedBox(height: 12),
                    Text('Ask Zirr Agent about your invoices, or have it draft one.'.tr, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [for (final s in _starters) ActionChip(label: Text(s.tr), onPressed: () => unawaited(_ask(s.tr)))],
                    ),
                  ],
                ),
              );
            }
            return ListView.builder(
              reverse: true,
              padding: const EdgeInsets.symmetric(vertical: 16),
              itemCount: messages.length + (_agent.busy.value ? 1 : 0),
              itemBuilder: (context, i) {
                if (_agent.busy.value && i == 0) {
                  return const GridContainer(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()),
                    ),
                  );
                }
                final m = messages[messages.length - 1 - (i - (_agent.busy.value ? 1 : 0))];
                return Appear(
                  key: ValueKey(m),
                  child: GridContainer(child: _Bubble(message: m)),
                );
              },
            );
          }),
        ),
        Obx(() => GridContainer(child: ErrorLine(_agent.error.value))),
        SafeArea(
          top: false,
          child: GridContainer(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('agent-input'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _ask(),
                      decoration: InputDecoration(hintText: 'Ask Zirr Agent'.tr),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Obx(() => IconButton.filled(tooltip: 'Send'.tr, onPressed: _agent.busy.value ? null : _ask, icon: const Icon(Icons.arrow_upward))),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mine = message.fromUser;
    final draft = message.draft;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(color: mine ? scheme.primaryContainer : scheme.surfaceContainerHigh, shape: AppTheme.shape(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The bubble's own on-colour: with the fidelity scheme the person's bubble is a deep denim.
              SelectableText(message.text, style: TextStyle(color: mine ? scheme.onPrimaryContainer : scheme.onSurface)),
              if (draft != null) ...[
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: () => unawaited(Get.to<void>(() => InvoiceEditorPage(draft: draft))),
                  icon: const Icon(Icons.edit_note),
                  label: Text('Open the draft'.tr),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
