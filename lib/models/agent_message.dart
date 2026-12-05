import 'invoice.dart';

/// One turn of a conversation with Zirr Agent.
class AgentMessage {
  const AgentMessage({required this.fromUser, required this.text, this.draft});

  final bool fromUser;
  final String text;

  /// An invoice the agent drafted, to open in the editor.
  final InvoiceDraft? draft;

  Map<String, Object?> toJson() => {'role': fromUser ? 'user' : 'assistant', 'content': text};
}
