import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../controllers/catalog_controller.dart';
import '../../models/item.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../../widgets/row_cache.dart';

/// What the company sells, with prices before tax, ready to add to invoices.
class ItemsPage extends StatelessWidget {
  const ItemsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final catalog = Get.find<CatalogController>();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new-item',
        onPressed: () => unawaited(_editItem(context)),
        icon: const Icon(Icons.add),
        label: Text('New item'.tr),
      ),
      body: RefreshIndicator(
        onRefresh: catalog.load,
        child: Obx(() {
          final list = catalog.items;
          final waiting = !catalog.loaded.value;
          return ListView.builder(
            padding: const EdgeInsets.only(top: 16, bottom: 96),
            itemCount: list.isEmpty || waiting ? 2 : list.length + 1,
            itemBuilder: (context, i) {
              // The error line watches its own value: read here, in the list's builder, no Obx would see it change.
              if (i == 0) return GridContainer(child: Obx(() => ErrorLine(catalog.error.value)));
              if (waiting) return const LoadingRows();
              if (list.isEmpty) {
                return const EmptyState(icon: Icons.inventory_2, title: 'No items yet', message: 'Add the products and services you invoice most.');
              }
              final item = list[i - 1];
              return _rows.of(item, () => _ItemRow(key: ValueKey(item.id), item: item, index: i - 1));
            },
          );
        }),
      ),
    );
  }
}

Future<void> _editItem(BuildContext context, [Item? item]) => showDialog<void>(
  context: context,
  builder: (_) => _ItemDialog(item: item),
);

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({this.item});

  final Item? item;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _price = TextEditingController(text: widget.item?.unitPrice.toStringAsFixed(3));
  late var _category = widget.item?.taxCategory ?? TaxCategory.standard;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await Get.find<CatalogController>().saveItem(
      Item(id: widget.item?.id ?? '', name: _name.text, unitPrice: double.parse(_price.text.trim().replaceAll(',', '.')), taxCategory: _category),
    );
    if (ok && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text((widget.item == null ? 'New item' : 'Item').tr),
    content: SizedBox(
      width: 420,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const Key('item-name'),
              controller: _name,
              decoration: InputDecoration(labelText: 'Name'.tr),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required'.tr : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('item-price'),
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Price before tax (JOD)'.tr),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
                return n == null || n < 0 ? 'Enter a price'.tr : null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<TaxCategory>(
              initialValue: _category,
              decoration: InputDecoration(labelText: 'Tax'.tr),
              items: [for (final t in TaxCategory.values) DropdownMenuItem(value: t, child: Text(t.label.tr))],
              onChanged: (t) => setState(() => _category = t ?? _category),
            ),
            Obx(() => ErrorLine(Get.find<CatalogController>().error.value)),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text('Cancel'.tr)),
      FilledButton(key: const Key('save-item'), onPressed: _save, child: Text('Save'.tr)),
    ],
  );
}

/// The rows already built: saving one item hands back the same row for every other.
final _rows = RowCache<Item>();

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.index, super.key});

  final Item item;
  final int index;

  @override
  Widget build(BuildContext context) {
    final catalog = Get.find<CatalogController>();
    return Appear(
      delay: AppTheme.stagger * index.clamp(0, 8),
      child: GridContainer(
        child: Card(
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 4),
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          shape: AppTheme.shape(16),
          child: ListTile(
            title: Text(item.name),
            subtitle: Text(
              item.taxCategory == TaxCategory.standard ? '${item.taxCategory.label.tr} ${item.taxRate.toStringAsFixed(0)}%' : item.taxCategory.label.tr,
            ),
            onTap: () => unawaited(_editItem(context, item)),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Jod(item.unitPrice, strong: true),
                IconButton(tooltip: 'Delete'.tr, icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(catalog.removeItem(item))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
