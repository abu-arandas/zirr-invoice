import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/brand.dart';
import '../../config/breakpoints.dart';
import '../../controllers/agent_controller.dart';
import '../../controllers/catalog_controller.dart';
import '../../controllers/company_controller.dart';
import '../../controllers/invoices_controller.dart';
import '../../controllers/session_controller.dart';
import '../../services/agent_service.dart';
import '../../services/catalog_repository.dart';
import '../../services/invoices_repository.dart';
import '../../widgets/deferred.dart';
import '../../widgets/language_button.dart';
import '../agent/agent_page.dart' deferred as agent_page;
import '../customers/customers_page.dart';
import '../dashboard/dashboard_page.dart';
import '../invoices/invoices_page.dart';
import '../items/items_page.dart' deferred as items_page;
import '../settings/settings_page.dart' deferred as settings_page;

/// The signed-in app: a rail on wide screens, a bottom bar on phones. The company's controllers live as long as
/// this page, so signing out (or into another company) starts them fresh.
class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _Section {
  const _Section(this.label, this.icon, this.selectedIcon, this.page);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() page;
}

// The sections a visit may never open download the first time they are opened (rule 11).
final _sections = [
  _Section('Dashboard', Icons.space_dashboard_outlined, Icons.space_dashboard, () => const DashboardPage()),
  _Section('Invoices', Icons.receipt_long_outlined, Icons.receipt_long, () => const InvoicesPage()),
  // Customers stays in: the invoice editor opens its customer form.
  _Section('Customers', Icons.groups_outlined, Icons.groups, () => const CustomersPage()),
  _Section(
    'Items',
    Icons.inventory_2_outlined,
    Icons.inventory_2,
    () => Deferred(name: 'items', load: items_page.loadLibrary, builder: (_) => items_page.ItemsPage()),
  ),
  _Section(
    'Zirr Agent',
    Icons.auto_awesome_outlined,
    Icons.auto_awesome,
    () => Deferred(name: 'agent', load: agent_page.loadLibrary, builder: (_) => agent_page.AgentPage()),
  ),
  _Section(
    'Settings',
    Icons.settings_outlined,
    Icons.settings,
    () => Deferred(name: 'settings', load: settings_page.loadLibrary, builder: (_) => settings_page.SettingsPage()),
  ),
];

/// Moves the shell to another section, from anywhere inside it (the dashboard's shortcuts, an agent draft).
final shellIndex = 0.obs;

class _ShellPageState extends State<ShellPage> {
  // A change of language builds a new shell before the old one goes. The controllers stay while any shell is on
  // screen, so the open section and the loaded lists survive the switch, and go with the last one.
  static var _shells = 0;

  @override
  void initState() {
    super.initState();
    if (_shells++ > 0) return;
    final company = Get.find<CompanyController>();
    Get
      ..put(CatalogController(Get.find<CatalogRepository>(), company))
      ..put(InvoicesController(Get.find<InvoicesRepository>(), company))
      ..put(AgentController(Get.find<AgentService>(), company, Get.find<SessionController>()));
  }

  @override
  void dispose() {
    if (--_shells == 0) {
      Get
        ..delete<CatalogController>(force: true)
        ..delete<InvoicesController>(force: true)
        ..delete<AgentController>(force: true);
      shellIndex.value = 0;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = !context.isMobile;
    return Obx(() {
      final index = shellIndex.value;
      final section = _sections[index];
      final body = AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: KeyedSubtree(key: ValueKey(index), child: section.page()),
      );
      return Scaffold(
        appBar: AppBar(
          title: Text(wide ? Brand.name.tr : section.label.tr),
          actions: [
            const LanguageButton(),
            IconButton(tooltip: 'Sign out'.tr, icon: const Icon(Icons.logout), onPressed: Get.find<SessionController>().signOut),
          ],
        ),
        body: wide
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: index,
                    extended: context.isDesktop,
                    labelType: context.isDesktop ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                    onDestinationSelected: (i) => shellIndex.value = i,
                    destinations: [
                      for (final s in _sections) NavigationRailDestination(icon: Icon(s.icon), selectedIcon: Icon(s.selectedIcon), label: Text(s.label.tr)),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: body),
                ],
              )
            : body,
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: index,
                onDestinationSelected: (i) => shellIndex.value = i,
                labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
                destinations: [for (final s in _sections) NavigationDestination(icon: Icon(s.icon), selectedIcon: Icon(s.selectedIcon), label: s.label.tr)],
              ),
      );
    });
  }
}
