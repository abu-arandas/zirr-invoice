import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/brand.dart';
import '../../config/breakpoints.dart';
import '../../controllers/company_controller.dart';
import '../../controllers/session_controller.dart';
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
