import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../models/company.dart';

/// The text controllers behind [CompanyFields].
class CompanyFieldControllers {
  CompanyFieldControllers([Company? from])
    : name = TextEditingController(text: from?.name),
      taxNumber = TextEditingController(text: from?.taxNumber),
      incomeSource = TextEditingController(text: from?.incomeSource),
      phone = TextEditingController(text: from?.phone),
      address = TextEditingController(text: from?.address);

  final TextEditingController name;
  final TextEditingController taxNumber;
  final TextEditingController incomeSource;
  final TextEditingController phone;
  final TextEditingController address;

  void dispose() {
    for (final c in [name, taxNumber, incomeSource, phone, address]) {
      c.dispose();
    }
  }
}

String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required'.tr : null;

String? _digits(String? v, int min, int max) {
  final t = v?.trim() ?? '';
  if (t.isEmpty) return 'Required'.tr;
  if (!RegExp('^[0-9]{$min,$max}\$').hasMatch(t)) return 'Use @min to @max digits'.trParams({'min': '$min', 'max': '$max'});
  return null;
}

/// The company's profile: name, tax number, income source, phone and address.
class CompanyFields extends StatelessWidget {
  const CompanyFields({required this.fields, super.key});

  final CompanyFieldControllers fields;

  @override
  Widget build(BuildContext context) => GridRow(
    children: [
      GridCol(
        child: TextFormField(
          key: const Key('company-name'),
          controller: fields.name,
          decoration: InputDecoration(labelText: 'Company name'.tr),
          validator: _required,
        ),
      ),
      GridCol(
        md: 6,
        child: TextFormField(
          key: const Key('tax-number'),
          controller: fields.taxNumber,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Tax number'.tr),
          validator: (v) => _digits(v, 6, 15),
        ),
      ),
      GridCol(
        md: 6,
        child: TextFormField(
          key: const Key('income-source'),
          controller: fields.incomeSource,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Income source sequence'.tr, helperText: 'From the JoFotara portal'.tr),
          validator: (v) => _digits(v, 1, 15),
        ),
      ),
      GridCol(
        md: 6,
        child: TextFormField(
          controller: fields.phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: 'Phone (optional)'.tr),
          validator: (v) => (v == null || v.trim().isEmpty) ? null : _digits(v, 9, 14),
        ),
      ),
      GridCol(
        md: 6,
        child: TextFormField(
          controller: fields.address,
          decoration: InputDecoration(labelText: 'Address (optional)'.tr),
        ),
      ),
    ],
  );
}
