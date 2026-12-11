import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../controllers/invoices_controller.dart';
import '../../models/invoice.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../../widgets/row_cache.dart';
import '../dashboard/dashboard_page.dart';
import 'invoice_editor_page.dart';

/// Every invoice and credit invoice, newest first, filtered by status.
class InvoicesPage extends StatelessWidget {
  const InvoicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final invoices = Get.find<InvoicesController>();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new-invoice',
        onPressed: () => unawaited(Get.to<void>(() => const InvoiceEditorPage())),
        icon: const Icon(Icons.add),
        label: Text('New invoice'.tr),
      ),
      body: RefreshIndicator(
        onRefresh: invoices.load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: GridContainer(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Obx(() {
                    // Every status counted in one pass, not one pass per chip.
                    final counts = {for (final s in InvoiceStatus.values) s: 0};
                    for (final i in invoices.invoices) {
                      counts[i.status] = counts[i.status]! + 1;
                    }
                    final filter = invoices.filter.value;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(label: Text('All'.tr), selected: filter == null, onSelected: (_) => invoices.filter.value = null),
                        for (final s in InvoiceStatus.values)
                          ChoiceChip(label: Text('${s.label.tr} (${counts[s]})'), selected: filter == s, onSelected: (_) => invoices.filter.value = s),
                      ],
                    );
                  }),
                ),
              ),
            ),
            SliverToBoxAdapter(child: GridContainer(child: Obx(() => ErrorLine(invoices.error.value)))),
            Obx(() {
              final shown = invoices.shown;
              if (shown.isEmpty) {
                return SliverToBoxAdapter(
                  child: !invoices.loaded.value
                      ? const LoadingRows()
                      : const EmptyState(icon: Icons.receipt_long, title: 'No invoices here', message: 'New invoices show up here as soon as you save them.'),
                );
              }
              return SliverPadding(
                padding: const EdgeInsets.only(bottom: 96),
                sliver: SliverList.builder(
                  itemCount: shown.length,
                  // A change of filter hands back the same row for an invoice still shown.
                  itemBuilder: (context, i) => _rows.of(shown[i], () => _InvoiceRow(key: ValueKey(shown[i].id), invoice: shown[i], index: i)),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// The rows already built, by invoice.
final _rows = RowCache<Invoice>();

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({required this.invoice, required this.index, super.key});

  final Invoice invoice;
  final int index;

  @override
  Widget build(BuildContext context) => Appear(
    delay: AppTheme.stagger * index.clamp(0, 8),
    child: GridContainer(child: InvoiceTile(invoice: invoice)),
  );
}
