import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../config/theme.dart';
import '../../controllers/catalog_controller.dart';
import '../../models/customer.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../../widgets/row_cache.dart';

/// The company's customers, with the ID JoFotara identifies each by.
class CustomersPage extends StatelessWidget {
  const CustomersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final catalog = Get.find<CatalogController>();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new-customer',
        onPressed: () => unawaited(editCustomer(context)),
        icon: const Icon(Icons.person_add_alt),
        label: Text('New customer'.tr),
      ),
      body: RefreshIndicator(
        onRefresh: catalog.load,
        child: Obx(() {
          final list = catalog.customers;
          final waiting = !catalog.loaded.value;
          return ListView.builder(
            padding: const EdgeInsets.only(top: 16, bottom: 96),
            itemCount: list.isEmpty || waiting ? 2 : list.length + 1,
            itemBuilder: (context, i) {
              // The error line watches its own value: read here, in the list's builder, no Obx would see it change.
              if (i == 0) return GridContainer(child: Obx(() => ErrorLine(catalog.error.value)));
              if (waiting) return const LoadingRows();
              if (list.isEmpty) {
                return const EmptyState(icon: Icons.groups, title: 'No customers yet', message: 'Add the companies you invoice, with their tax number.');
              }
              final c = list[i - 1];
              return _rows.of(c, () => _CustomerRow(key: ValueKey(c.id), customer: c, index: i - 1));
            },
          );
        }),
      ),
    );
  }
}

/// The rows already built: saving one customer hands back the same row for every other.
final _rows = RowCache<Customer>();

class _CustomerRow extends StatelessWidget {
  const _CustomerRow({required this.customer, required this.index, super.key});

  final Customer customer;
  final int index;

  @override
  Widget build(BuildContext context) {
    final catalog = Get.find<CatalogController>();
    final c = customer;
    return Appear(
      delay: AppTheme.stagger * index.clamp(0, 8),
      child: GridContainer(
        child: Card(
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 4),
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          shape: AppTheme.shape(16),
          child: ListTile(
            leading: CircleAvatar(child: Text(c.name.characters.first.toUpperCase())),
            title: Text(c.name),
            subtitle: Text(c.idNumber == null ? c.idType.label.tr : '${c.idType.label.tr}: ${c.idNumber}'),
            onTap: () => unawaited(editCustomer(context, c)),
            trailing: IconButton(tooltip: 'Delete'.tr, icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(catalog.removeCustomer(c))),
          ),
        ),
      ),
    );
  }
}

/// Opens the customer form; returns the saved customer, or null.
Future<Customer?> editCustomer(BuildContext context, [Customer? customer]) => showDialog<Customer>(
  context: context,
  builder: (_) => _CustomerDialog(customer: customer),
);

class _CustomerDialog extends StatefulWidget {
  const _CustomerDialog({this.customer});

  final Customer? customer;

  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.customer?.name);
  late final _idNumber = TextEditingController(text: widget.customer?.idNumber);
  late final _phone = TextEditingController(text: widget.customer?.phone);
  late final _postal = TextEditingController(text: widget.customer?.postalCode);
  late var _idType = widget.customer?.idType ?? BuyerIdType.taxNumber;
  late var _city = widget.customer?.cityCode;

  @override
  void dispose() {
    for (final c in [_name, _idNumber, _phone, _postal]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final saved = await Get.find<CatalogController>().saveCustomer(
      Customer(
        id: widget.customer?.id ?? '',
        name: _name.text,
        idType: _idType,
        idNumber: _idNumber.text,
        phone: _phone.text,
        postalCode: _postal.text,
        cityCode: _city,
      ),
    );
    if (saved != null && mounted) Navigator.pop(context, saved);
  }

  String? _digits(String? v, {int min = 1, int max = 20}) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return null;
    return RegExp('^[0-9]{$min,$max}\$').hasMatch(t) ? null : 'Use @min to @max digits'.trParams({'min': '$min', 'max': '$max'});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text((widget.customer == null ? 'New customer' : 'Customer').tr),
    content: SizedBox(
      width: 480,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('customer-name'),
                controller: _name,
                decoration: InputDecoration(labelText: 'Name'.tr),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Required'.tr : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<BuyerIdType>(
                initialValue: _idType,
                decoration: InputDecoration(labelText: 'ID type'.tr),
                items: [for (final t in BuyerIdType.values) DropdownMenuItem(value: t, child: Text(t.label.tr))],
                onChanged: (t) => setState(() => _idType = t ?? _idType),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _idNumber,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'ID number'.tr),
                validator: _digits,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: 'Phone (optional)'.tr),
                validator: (v) => _digits(v, min: 9, max: 14),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _city,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Governorate (optional)'.tr),
                items: [
                  DropdownMenuItem(child: Text('None'.tr)),
                  for (final e in governorates.entries) DropdownMenuItem(value: e.key, child: Text(e.value.tr)),
                ],
                onChanged: (v) => setState(() => _city = v),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _postal,
                decoration: InputDecoration(labelText: 'Postal code (optional)'.tr),
                validator: (v) => (v?.trim().length ?? 0) > 5 ? 'At most 5 characters'.tr : null,
              ),
              Obx(() => ErrorLine(Get.find<CatalogController>().error.value)),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text('Cancel'.tr)),
      FilledButton(key: const Key('save-customer'), onPressed: _save, child: Text('Save'.tr)),
    ],
  );
}
