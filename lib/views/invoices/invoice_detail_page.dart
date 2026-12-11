import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../config/breakpoints.dart';
import '../../controllers/company_controller.dart';
import '../../controllers/invoices_controller.dart';
import '../../models/invoice.dart';
import '../../models/money.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../shell/shell_page.dart';
import 'invoice_editor_page.dart';

/// One invoice: its status on the way to JoFotara, its lines and totals, and what can be done next.
class InvoiceDetailPage extends StatefulWidget {
  const InvoiceDetailPage({required this.id, super.key});

  final String id;

  @override
  State<InvoiceDetailPage> createState() => _InvoiceDetailPageState();
}

class _InvoiceDetailPageState extends State<InvoiceDetailPage> {
  final _invoices = Get.find<InvoicesController>();

  @override
  void initState() {
    super.initState();
    unawaited(_invoices.open(widget.id));
  }

  Future<void> _send() async {
    final result = await _invoices.send();
    if (result == null || !mounted) return;
    final text = switch (result.status) {
      _ when result.problems.isNotEmpty => 'Fix the points below, then send again.',
      InvoiceStatus.cleared => 'Cleared by JoFotara.',
      InvoiceStatus.ready => 'Checked and ready. It goes to JoFotara once you link your keys.',
      InvoiceStatus.rejected => 'JoFotara rejected the invoice. See why below.',
      InvoiceStatus.draft => result.message ?? 'Not sent. Try again.',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text.tr)));
  }

  Future<void> _delete(Invoice invoice) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete this draft?'.tr),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Keep'.tr)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text('Delete'.tr)),
        ],
      ),
    );
    if (yes == true && await _invoices.remove(invoice)) Get.back<void>();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final linked = Get.find<CompanyController>().company.value?.jofotaraLinked ?? false;
    // The page watches the open invoice. The send panel and the error line watch the busy flag, the problems and the
    // error themselves, so sending redraws the panel, not the header, the lines and the totals.
    return Obx(() {
      final invoice = _invoices.current.value;
      return Scaffold(
        appBar: AppBar(
          title: Text(invoice?.number ?? ''),
          actions: [
            if (invoice != null && invoice.status == InvoiceStatus.draft)
              IconButton(tooltip: 'Delete'.tr, icon: const Icon(Icons.delete_outline), onPressed: () => _delete(invoice)),
          ],
        ),
        body: invoice == null
            ? Center(child: _invoices.busy.value ? const CircularProgressIndicator() : ErrorLine(_invoices.error.value))
            : ListView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                children: [
                  GridContainer(
                    child: GridRow(
                      children: [
                        GridCol(
                          lg: 8,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Appear(child: _Header(invoice: invoice)),
                              const SizedBox(height: 12),
                              _Lines(invoice: invoice),
                            ],
                          ),
                        ),
                        GridCol(
                          lg: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Obx(
                                () => _JoFotaraPanel(
                                  invoice: invoice,
                                  linked: linked,
                                  busy: _invoices.busy.value,
                                  problems: _invoices.problems.toList(),
                                  onSend: _send,
                                ),
                              ),
                              Obx(() => ErrorLine(_invoices.error.value)),
                              if (invoice.editable)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: OutlinedButton.icon(
                                    onPressed: () => unawaited(Get.off<void>(() => InvoiceEditorPage(editing: invoice))),
                                    icon: const Icon(Icons.edit_outlined),
                                    label: Text('Edit'.tr),
                                  ),
                                ),
                              if (invoice.status == InvoiceStatus.cleared && !invoice.isCredit)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: OutlinedButton.icon(
                                    key: const Key('credit'),
                                    onPressed: () => unawaited(Get.to<void>(() => InvoiceEditorPage(creditFor: invoice))),
                                    icon: const Icon(Icons.undo),
                                    label: Text('Issue a credit invoice'.tr),
                                  ),
                                ),
                              if (invoice.status == InvoiceStatus.rejected)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: TextButton.icon(
                                    onPressed: () {
                                      Get.back<void>();
                                      shellIndex.value = 4;
                                    },
                                    icon: const Icon(Icons.auto_awesome),
                                    label: Text('Ask Zirr Agent why'.tr),
                                  ),
                                ),
                              const SizedBox(height: 12),
                              Text('Totals'.tr, style: theme.textTheme.titleMedium),
                              const SizedBox(height: 8),
                              _Totals(invoice: invoice),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      );
    });
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(invoice.customer?.name ?? 'Cash customer'.tr, style: theme.textTheme.titleLarge)),
              StatusPill(invoice.status),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text('${invoice.isCredit ? 'Credit invoice'.tr : 'Invoice'.tr} ${invoice.number}'),
              Text(formatDate(invoice.issueDate), textDirection: TextDirection.ltr),
              Text(invoice.payment.label.tr),
              if (invoice.originalNumber != null) Text('Corrects @number'.trParams({'number': invoice.originalNumber!})),
            ],
          ),
          if (invoice.returnReason != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(invoice.returnReason!)),
          if (invoice.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(invoice.note!, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      children: [
        for (final line in invoice.lines)
          ListTile(
            title: Text(line.description),
            subtitle: Text(
              '${formatQuantity(line.quantity)} × ${line.unitPrice.toStringAsFixed(3)}${line.discount > 0 ? ' − ${line.discount.toStringAsFixed(3)}' : ''} · ${line.taxCategory.label.tr}',
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.start,
            ),
            trailing: Jod(line.net + line.tax, strong: true),
          ),
      ],
    ),
  );
}

class _Totals extends StatelessWidget {
  const _Totals({required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, double v, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label.tr)),
          Jod(v, strong: strong),
        ],
      ),
    );
    return Panel(
      child: Column(
        children: [
          row('Subtotal', invoice.subtotal),
          row('Discount', invoice.discountTotal),
          row('Sales tax', invoice.taxTotal),
          const Divider(),
          row('Total', invoice.total, strong: true),
        ],
      ),
    );
  }
}

/// JoFotara's part: send, the QR code once cleared, the reason when rejected, the checks that failed.
class _JoFotaraPanel extends StatelessWidget {
  const _JoFotaraPanel({required this.invoice, required this.linked, required this.busy, required this.problems, required this.onSend});

  final Invoice invoice;
  final bool linked;
  final bool busy;
  final List<String> problems;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final qr = invoice.qr;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('JoFotara', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (invoice.status == InvoiceStatus.cleared) ...[
            if (qr != null) ...[
              PopIn(
                child: Center(
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(8),
                    child: QrImageView(data: qr, size: 180, semanticsLabel: 'JoFotara QR code'.tr),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              (qr != null ? 'Cleared by JoFotara. Print or share it with this QR code.' : 'Cleared by JoFotara. Its QR code is in the JoFotara portal.').tr,
              textAlign: TextAlign.center,
            ),
          ] else ...[
            if (invoice.status == InvoiceStatus.rejected && invoice.message != null)
              Text(trMessage(invoice.message!), style: TextStyle(color: theme.colorScheme.error))
            else if (invoice.message != null)
              Text(trMessage(invoice.message!), style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            if (!linked)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'JoFotara is not linked yet: sending checks the invoice and keeps it ready.'.tr,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            for (final p in problems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline, size: 18, color: theme.colorScheme.error),
                    const SizedBox(width: 6),
                    Expanded(child: Text(trMessage(p))),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            PressScale(
              child: FilledButton.icon(
                key: const Key('send'),
                onPressed: busy ? null : onSend,
                icon: busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                label: Text((linked ? 'Send to JoFotara' : 'Check invoice').tr),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
