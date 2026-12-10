import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../config/breakpoints.dart';
import '../config/theme.dart';
import '../models/invoice.dart';
import '../models/money.dart';
import 'skeleton.dart';

/// An invoice's status as a small coloured pill: grey draft, amber ready, green cleared, red rejected.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});

  final InvoiceStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (Color bg, Color fg, IconData icon) = switch (status) {
      InvoiceStatus.draft => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant, Icons.edit_note),
      InvoiceStatus.ready => (
        dark ? const Color(0xFF4A3A12) : const Color(0xFFFFF1CC),
        dark ? const Color(0xFFFFD873) : const Color(0xFF6B4E00),
        Icons.schedule,
      ),
      InvoiceStatus.cleared => (
        dark ? const Color(0xFF113B26) : const Color(0xFFD9F5E5),
        dark ? const Color(0xFF7DDCA6) : const Color(0xFF0B5D33),
        Icons.verified,
      ),
      InvoiceStatus.rejected => (scheme.errorContainer, scheme.onErrorContainer, Icons.error_outline),
    };
    return AnimatedContainer(
      duration: AppTheme.fast,
      padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 10, 4),
      decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 4),
          Text(
            status.label.tr,
            style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// An amount in JOD with tabular figures, so columns of amounts line up.
class Jod extends StatelessWidget {
  const Jod(this.value, {this.style, this.strong = false, super.key});

  final double value;
  final TextStyle? style;
  final bool strong;

  @override
  Widget build(BuildContext context) => Text(
    '${formatJod(value)} ${'JOD'.tr}',
    textDirection: TextDirection.ltr,
    style: (style ?? DefaultTextStyle.of(context).style).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      fontWeight: strong ? FontWeight.w700 : null,
    ),
  );
}

/// A date as yyyy-mm-dd, the way JoFotara and Jordanian invoices write it.
String formatDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// A message from the app or the server in the app's language. The server numbers line problems ("Line 2: the
/// quantity must be more than zero."), so the number is kept and the rest is translated.
String trMessage(String text) {
  final line = RegExp(r'^Line (\d+): (.+)$').firstMatch(text);
  if (line == null) return text.tr;
  return 'Line @n: @problem'.trParams({'n': line[1]!, 'problem': line[2]!.tr});
}

/// A page's error line, in the error colour, or nothing.
class ErrorLine extends StatelessWidget {
  const ErrorLine(this.error, {super.key});

  final String? error;

  @override
  Widget build(BuildContext context) {
    final text = error;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(trMessage(text), style: TextStyle(color: Theme.of(context).colorScheme.error)),
    );
  }
}

/// A rounded panel the pages group their parts in.
class Panel extends StatelessWidget {
  const Panel({required this.child, this.padding = const EdgeInsets.all(16), super.key});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerLow,
        shape: AppTheme.shape(20, side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A list's skeleton while its first page loads: [count] rows shaped like the cards that will replace them.
class LoadingRows extends StatelessWidget {
  const LoadingRows({this.count = 6, this.contained = true, super.key});

  final int count;

  /// Whether each row sits in its own [GridContainer]; false inside one already.
  final bool contained;

  @override
  Widget build(BuildContext context) {
    final card = Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: AppTheme.shape(16),
      child: const BoneTile(trailing: true),
    );
    return Skeleton(
      child: Column(
        children: [
          for (var i = 0; i < count; i++)
            if (contained) GridContainer(child: card) else card,
        ],
      ),
    );
  }
}
