import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../controllers/company_controller.dart';
import '../../controllers/invoices_controller.dart';
import '../../models/invoice.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../../widgets/row_cache.dart';
import '../../widgets/skeleton.dart';
import '../invoices/invoice_detail_page.dart';
import '../invoices/invoice_editor_page.dart';
import '../shell/shell_page.dart';

/// This month at a glance: cleared sales, the tax on them, and what needs attention.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final invoices = Get.find<InvoicesController>();
    final company = Get.find<CompanyController>();
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: invoices.load,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 24),
        children: [
          // Each figure and list watches only its own values, so a sent invoice redraws its row and the numbers it
          // moves, not the page.
          GridContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Appear(child: Obx(() => Text(company.company.value?.name ?? '', style: theme.textTheme.headlineSmall))),
                const SizedBox(height: 16),
                Obx(
                  () => company.company.value?.jofotaraLinked ?? false
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Appear(
                            delay: AppTheme.stagger,
                            child: _LinkBanner(onOpen: () => shellIndex.value = 5),
                          ),
                        ),
                ),
                GridRow(
                  children: [
                    GridCol(
                      md: 6,
                      lg: 3,
                      child: Obx(
                        () => _Stat(label: 'Sales this month', loading: !invoices.loaded.value, delay: 1, child: Jod(invoices.salesThisMonth, strong: true)),
                      ),
                    ),
                    GridCol(
                      md: 6,
                      lg: 3,
                      child: Obx(
                        () => _Stat(label: 'Sales tax this month', loading: !invoices.loaded.value, delay: 2, child: Jod(invoices.taxThisMonth, strong: true)),
                      ),
                    ),
                    GridCol(
                      md: 6,
                      lg: 3,
                      child: Obx(
                        () => _Stat(
                          label: 'Waiting to send',
                          count: invoices.count(InvoiceStatus.ready) + invoices.count(InvoiceStatus.draft),
                          loading: !invoices.loaded.value,
                          delay: 3,
                        ),
                      ),
                    ),
                    GridCol(
                      md: 6,
                      lg: 3,
                      child: Obx(
                        () => _Stat(label: 'Rejected', count: invoices.count(InvoiceStatus.rejected), alert: true, loading: !invoices.loaded.value, delay: 4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(child: Text('Latest invoices'.tr, style: theme.textTheme.titleMedium)),
                    PressScale(
                      child: FilledButton.icon(
                        key: const Key('new-invoice'),
                        onPressed: () => unawaited(Get.to<void>(() => const InvoiceEditorPage())),
                        icon: const Icon(Icons.add),
                        label: Text('New invoice'.tr),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Obx(() => ErrorLine(invoices.error.value)),
                Obx(() {
                  if (!invoices.loaded.value) return const LoadingRows(count: 4, contained: false);
                  if (invoices.invoices.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No invoices yet. Your first one takes a minute.'.tr,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                    );
                  }
                  return Column(children: [for (final invoice in invoices.invoices.take(6)) _latest.of(invoice, () => InvoiceTile(invoice: invoice))]);
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The latest invoices' rows already built, by invoice.
final _latest = RowCache<Invoice>();

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.delay, this.child, this.count, this.alert = false, this.loading = false});

  final String label;
  final bool loading;
  final Widget? child;
  final int? count;
  final bool alert;
  final int delay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = count;
    final hot = alert && (n ?? 0) > 0;
    return Appear(
      delay: AppTheme.stagger * delay,
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.tr, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            DefaultTextStyle.merge(
              style: theme.textTheme.titleLarge!.copyWith(color: hot ? theme.colorScheme.error : null),
              child: loading
                  ? const Skeleton(child: Bone(width: 96, height: 26))
                  : n == null
                  ? child!
                  : PopOnChange(
                      value: n,
                      child: Text('$n', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkBanner extends StatelessWidget {
  const _LinkBanner({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      child: Row(
        children: [
          Icon(Icons.link_off, color: scheme.secondary),
          const SizedBox(width: 12),
          Expanded(child: Text('JoFotara is not linked yet. Invoices are checked and kept ready until you add your Client ID and Secret Key.'.tr)),
          const SizedBox(width: 8),
          TextButton(onPressed: onOpen, child: Text('Link JoFotara'.tr)),
        ],
      ),
    );
  }
}

/// One invoice in a list: number, customer, date, amount and status. Opens the invoice.
class InvoiceTile extends StatelessWidget {
  const InvoiceTile({required this.invoice, super.key});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: AppTheme.shape(16),
      child: ListTile(
        onTap: () => unawaited(Get.to<void>(() => InvoiceDetailPage(id: invoice.id))),
        leading: Icon(invoice.isCredit ? Icons.undo : Icons.receipt_long, color: scheme.primary),
        title: Text(invoice.customer?.name ?? 'Cash customer'.tr, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${invoice.number} · ${formatDate(invoice.issueDate)}', textDirection: TextDirection.ltr, textAlign: TextAlign.start),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [Jod(invoice.isCredit ? -invoice.total : invoice.total, strong: true), const SizedBox(height: 4), StatusPill(invoice.status)],
        ),
      ),
    );
  }
}
