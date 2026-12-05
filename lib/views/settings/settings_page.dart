import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../controllers/company_controller.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../company/company_fields.dart';

/// The company profile, and the JoFotara link.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _company = Get.find<CompanyController>();
  final _profileForm = GlobalKey<FormState>();
  final _linkForm = GlobalKey<FormState>();
  late final _fields = CompanyFieldControllers(_company.company.value);
  final _clientId = TextEditingController();
  final _secret = TextEditingController();

  @override
  void dispose() {
    _fields.dispose();
    _clientId.dispose();
    _secret.dispose();
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text.tr)));

  Future<void> _saveProfile() async {
    if (!_profileForm.currentState!.validate()) return;
    final ok = await _company.saveProfile(
      _company.company.value!.copyWith(
        name: _fields.name.text.trim(),
        taxNumber: _fields.taxNumber.text.trim(),
        incomeSource: _fields.incomeSource.text.trim(),
        phone: _fields.phone.text.trim(),
        address: _fields.address.text.trim(),
      ),
    );
    if (ok && mounted) _say('Saved.');
  }

  Future<void> _link() async {
    if (!_linkForm.currentState!.validate()) return;
    final ok = await _company.linkJoFotara(clientId: _clientId.text.trim(), secretKey: _secret.text.trim());
    if (ok && mounted) {
      _clientId.clear();
      _secret.clear();
      _say('JoFotara is linked.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String? required(String? v) => (v == null || v.trim().length < 8) ? 'Paste it from the JoFotara portal'.tr : null;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 24),
      children: [
        GridContainer(
          child: GridRow(
            children: [
              GridCol(
                lg: 7,
                child: Panel(
                  child: Form(
                    key: _profileForm,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Company'.tr, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 12),
                        CompanyFields(fields: _fields),
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Obx(() => FilledButton(onPressed: _company.busy.value ? null : _saveProfile, child: Text('Save'.tr))),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              GridCol(
                lg: 5,
                child: Panel(
                  child: Obx(() {
                    final linked = _company.company.value?.jofotaraLinked ?? false;
                    return Form(
                      key: _linkForm,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text('JoFotara', style: theme.textTheme.titleMedium)),
                              PopOnChange(
                                value: linked,
                                child: Icon(linked ? Icons.link : Icons.link_off, color: linked ? theme.colorScheme.primary : theme.colorScheme.outline),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            (linked
                                    ? 'Linked. Invoices go to JoFotara when you send them. The keys are stored on the server and never shown again.'
                                    : 'In the JoFotara portal, open Device linking, choose your income source sequence, and copy the Client ID and Secret Key here. Only the company owner can link.')
                                .tr,
                            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),
                          if (!linked) ...[
                            TextFormField(
                              controller: _clientId,
                              decoration: InputDecoration(labelText: 'Client ID'.tr),
                              validator: required,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _secret,
                              obscureText: true,
                              decoration: InputDecoration(labelText: 'Secret Key'.tr),
                              validator: required,
                            ),
                            const SizedBox(height: 12),
                          ],
                          ErrorLine(_company.error.value),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: linked
                                ? OutlinedButton(onPressed: _company.busy.value ? null : _company.unlinkJoFotara, child: Text('Unlink'.tr))
                                : FilledButton.icon(
                                    onPressed: _company.busy.value ? null : _link,
                                    icon: const Icon(Icons.link),
                                    label: Text('Link JoFotara'.tr),
                                  ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
