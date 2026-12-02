import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/brand.dart';
import '../../config/breakpoints.dart';
import '../../controllers/company_controller.dart';
import '../../controllers/session_controller.dart';
import '../../models/company.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/language_button.dart';
import '../../widgets/motion.dart';
import 'company_fields.dart';

/// First run after sign-up: the company that issues the invoices.
class CompanySetupPage extends StatefulWidget {
  const CompanySetupPage({super.key});

  @override
  State<CompanySetupPage> createState() => _CompanySetupPageState();
}

class _CompanySetupPageState extends State<CompanySetupPage> {
  final _form = GlobalKey<FormState>();
  final _fields = CompanyFieldControllers();

  @override
  void dispose() {
    _fields.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    await Get.find<CompanyController>().create(
      name: _fields.name.text.trim(),
      taxNumber: _fields.taxNumber.text.trim(),
      incomeSource: _fields.incomeSource.text.trim(),
      phone: _fields.phone.text.trim(),
      address: _fields.address.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final company = Get.find<CompanyController>();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(Brand.name.tr),
        actions: [
          const LanguageButton(),
          IconButton(tooltip: 'Sign out'.tr, icon: const Icon(Icons.logout), onPressed: Get.find<SessionController>().signOut),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: GridContainer(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Appear(child: Text('Set up your company'.tr, style: theme.textTheme.headlineSmall)),
                    const SizedBox(height: 8),
                    Appear(
                      delay: const Duration(milliseconds: 60),
                      child: Text(
                        'Use the details registered with the Income and Sales Tax Department. They appear on every invoice sent to JoFotara.'.tr,
                        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Obx(() => company.others.isEmpty ? const SizedBox.shrink() : _AddToExisting(others: company.others.toList())),
                    CompanyFields(fields: _fields),
                    Obx(() => ErrorLine(company.error.value)),
                    const SizedBox(height: 8),
                    PressScale(
                      child: Obx(
                        () => FilledButton.icon(
                          key: const Key('create-company'),
                          onPressed: company.busy.value ? null : _submit,
                          icon: const Icon(Icons.apartment),
                          label: Text('Create company'.tr),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// For someone who already runs another Zirr product: start Zirr Invoice on that company, so its people and data
/// stay where they are, instead of making a second company.
class _AddToExisting extends StatefulWidget {
  const _AddToExisting({required this.others});

  final List<OtherCompany> others;

  @override
  State<_AddToExisting> createState() => _AddToExistingState();
}

class _AddToExistingState extends State<_AddToExisting> {
  final _form = GlobalKey<FormState>();
  final _incomeSource = TextEditingController();
  final _taxNumber = TextEditingController();
  late OtherCompany _chosen = widget.others.first;

  @override
  void dispose() {
    _incomeSource.dispose();
    _taxNumber.dispose();
    super.dispose();
  }

  String? _digits(String? v, int min, int max) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Required'.tr;
    if (!RegExp('^[0-9]{$min,$max}\$').hasMatch(t)) return 'Use @min to @max digits'.trParams({'min': '$min', 'max': '$max'});
    return null;
  }

  Future<void> _start() async {
    if (!_form.currentState!.validate()) return;
    await Get.find<CompanyController>().addTo(
      _chosen,
      incomeSource: _incomeSource.text.trim(),
      taxNumber: _chosen.taxNumber == null ? _taxNumber.text.trim() : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final company = Get.find<CompanyController>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Panel(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Your company already uses Zirr'.tr, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Start Zirr Invoice on it: the same company, people and sign-in, with nothing to move.'.tr,
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              GridRow(
                children: [
                  if (widget.others.length > 1)
                    GridCol(
                      child: DropdownButtonFormField<OtherCompany>(
                        initialValue: _chosen,
                        isExpanded: true,
                        decoration: InputDecoration(labelText: 'Company'.tr),
                        items: [
                          for (final c in widget.others)
                            DropdownMenuItem(
                              value: c,
                              child: Text(c.name, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (c) => setState(() => _chosen = c ?? _chosen),
                      ),
                    )
                  else
                    GridCol(child: Text(_chosen.name, style: theme.textTheme.titleSmall)),
                  if (_chosen.taxNumber == null)
                    GridCol(
                      md: 6,
                      child: TextFormField(
                        key: const Key('existing-tax-number'),
                        controller: _taxNumber,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: 'Tax number'.tr),
                        validator: (v) => _digits(v, 6, 15),
                      ),
                    ),
                  GridCol(
                    md: 6,
                    child: TextFormField(
                      key: const Key('existing-income-source'),
                      controller: _incomeSource,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: 'Income source sequence'.tr, helperText: 'From the JoFotara portal'.tr),
                      validator: (v) => _digits(v, 1, 15),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Obx(
                  () => FilledButton.icon(
                    key: const Key('add-to-existing'),
                    onPressed: company.busy.value ? null : _start,
                    icon: const Icon(Icons.add_business_outlined),
                    label: Text('Start Zirr Invoice'.tr),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text('Or set up a new company below.'.tr, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}
