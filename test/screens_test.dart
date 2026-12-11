// Builds the main screens at phone, tablet and desktop widths, in Arabic and English, light and dark, and fails on
// any layout overflow. With SCREENSHOTS=1 it also writes each screen to build/screens/ for a person to look at.
//
// The app itself never runs on stand-in data (ARCHITECTURE.md, rule 3); these in-test services exist only here.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zirr_invoice/app.dart';
import 'package:zirr_invoice/bindings/app_binding.dart';
import 'package:zirr_invoice/controllers/agent_controller.dart';
import 'package:zirr_invoice/controllers/catalog_controller.dart';
import 'package:zirr_invoice/controllers/invoices_controller.dart';
import 'package:zirr_invoice/controllers/session_controller.dart';
import 'package:zirr_invoice/models/agent_message.dart';
import 'package:zirr_invoice/models/company.dart';
import 'package:zirr_invoice/models/customer.dart';
import 'package:zirr_invoice/models/invoice.dart';
import 'package:zirr_invoice/models/item.dart';
import 'package:zirr_invoice/models/money.dart';
import 'package:zirr_invoice/services/agent_service.dart';
import 'package:zirr_invoice/services/auth_service.dart';
import 'package:zirr_invoice/services/catalog_repository.dart';
import 'package:zirr_invoice/services/company_repository.dart';
import 'package:zirr_invoice/services/invoices_repository.dart';
import 'package:zirr_invoice/views/company/company_setup_page.dart' deferred as warm;
import 'package:zirr_invoice/views/invoices/invoice_detail_page.dart';
import 'package:zirr_invoice/views/invoices/invoice_editor_page.dart';
import 'package:zirr_invoice/views/shell/shell_page.dart';

class _Auth implements AuthService {
  @override
  String? get userId => 'u1';
  @override
  Stream<String?> get userChanges => const Stream.empty();
  @override
  Stream<void> get passwordRecoveries => const Stream.empty();
  @override
  Future<void> signIn({required String email, required String password}) async {}
  @override
  Future<bool> signUp({required String email, required String password, String? redirectTo}) async => true;
  @override
  Future<void> sendPasswordReset({required String email, String? redirectTo}) async {}
  @override
  Future<void> updatePassword(String password) async {}
  @override
  Future<void> signOut() async {}
}

const _company = Company(id: 'c1', name: 'Al Noor Medical Group', taxNumber: '123456789', incomeSource: '4', jofotaraLinked: true);

class _Companies implements CompanyRepository {
  _Companies({this.fresh = false});

  /// True for someone who has not set up Zirr Invoice yet but runs other Zirr products.
  final bool fresh;

  @override
  Future<Company?> current() async => fresh ? null : _company;
  @override
  Future<Company> create({required String name, required String taxNumber, required String incomeSource, String? phone, String? address}) async => _company;
  @override
  Future<Company> update(Company company) async => company;
  @override
  Future<List<OtherCompany>> others() async => fresh
      ? const [OtherCompany(id: 'o1', name: 'مجموعة النور الطبية'), OtherCompany(id: 'o2', name: 'Al Noor Pharmacies', taxNumber: '123456789')]
      : const [];
  @override
  Future<Company> addTo(String companyId, {required String incomeSource, String? taxNumber}) async => _company;
  @override
  Future<void> linkJoFotara(String companyId, {required String clientId, required String secretKey}) async {}
  @override
  Future<void> unlinkJoFotara(String companyId) async {}
}

const _customers = [
  Customer(id: 'k1', name: 'Al Amal Pharmacies', idNumber: '987654321', cityCode: 'JO-AM'),
  Customer(id: 'k2', name: 'شركة البتراء للتوزيع', idNumber: '555444333', cityCode: 'JO-IR'),
];
const _items = [Item(id: 'i1', name: 'Lab test panel', unitPrice: 35), Item(id: 'i2', name: 'Consulting hour', unitPrice: 50)];

class _Catalog implements CatalogRepository {
  @override
  Future<List<Customer>> customers(String companyId) async => _customers;
  @override
  Future<List<Item>> items(String companyId) async => _items;
  @override
  Future<Customer> saveCustomer(String companyId, Customer customer) async => customer;
  @override
  Future<Item> saveItem(String companyId, Item item) async => item;
  @override
  Future<void> removeCustomer(String id) async {}
  @override
  Future<void> removeItem(String id) async {}
}

const _lines = [
  InvoiceLine(description: 'Lab test panel', quantity: 12, unitPrice: 35, discount: 20),
  InvoiceLine(description: 'Consulting hour', quantity: 3, unitPrice: 50),
];

Invoice _invoice(int n, InvoiceStatus status, {Customer? customer, bool credit = false}) {
  final t = Totals.of(_lines);
  return Invoice(
    id: 'v$n',
    number: '${credit ? 'CRN' : 'INV'}-${n.toString().padLeft(6, '0')}',
    issueDate: DateTime.now(),
    createdAt: DateTime.now(),
    isCredit: credit,
    customer: customer ?? _customers[n % 2],
    status: status,
    subtotal: t.subtotal,
    discountTotal: t.discount,
    taxTotal: t.tax,
    total: t.total,
    qr: status == InvoiceStatus.cleared ? 'AQ1Ib3VzZSBvZiBUZXN0cwIJMTIzNDU2Nzg5' : null,
    message: status == InvoiceStatus.rejected ? 'Invalid buyer identification number' : null,
    lines: _lines,
  );
}

final _invoices = [
  _invoice(5, InvoiceStatus.rejected),
  _invoice(4, InvoiceStatus.ready),
  _invoice(3, InvoiceStatus.cleared),
  _invoice(2, InvoiceStatus.cleared),
  _invoice(1, InvoiceStatus.draft),
];

class _Invoices implements InvoicesRepository {
  @override
  Future<List<Invoice>> list(String companyId) async => _invoices;
  @override
  Future<Invoice> get(String id) async => _invoices.firstWhere((i) => i.id == id);
  @override
  Future<Invoice> save(String companyId, InvoiceDraft draft, {String? id, String? originalId, String? returnReason}) async => _invoices.first;
  @override
  Future<void> remove(String id) async {}
  @override
  Future<SendResult> send(String id) async => const SendResult(status: InvoiceStatus.cleared);
}

class _Agent implements AgentService {
  @override
  Stream<AgentChunk> reply(String companyId, List<AgentMessage> history, {required String locale}) =>
      Stream.fromIterable(const [AgentChunk('o'), AgentChunk('k')]);
}

const _sizes = {'phone': Size(390, 844), 'tablet': Size(820, 1180), 'desktop': Size(1440, 900)};
final _shoot = Platform.environment['SCREENSHOTS'] == '1';

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_shoot) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('screen')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/screens/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _start(WidgetTester tester, Size size, String locale, Brightness brightness, {bool fresh = false}) async {
  Get.reset();
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2
    ..platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  final binding = AppBinding(
    auth: _Auth(),
    company: _Companies(fresh: fresh),
    catalog: _Catalog(),
    invoices: _Invoices(),
    agent: _Agent(),
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('screen'),
      child: InvoiceApp(binding: binding),
    ),
  );
  await tester.pump();
  final session = Get.find<SessionController>();
  if (session.locale.value.languageCode != locale) session.toggleLanguage();
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  // Deferred pages (widgets/deferred.dart) finish loading on the real event loop, which the fake clock does not turn.
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
}

void main() {
  setUpAll(() async {
    // The VM loads every deferred library at the first `loadLibrary` and hands later ones that first future. Made here,
    // outside any test's fake clock, it can still answer the pages a later test opens.
    await warm.loadLibrary();
    final font = FontLoader('Rubik')..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    // Icons come from the SDK's own font file, which flutter test does not bundle.
    final sdk = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
    final iconFile = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (iconFile.existsSync()) {
      final icons = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(iconFile.readAsBytesSync())));
      await icons.load();
    }
  });

  for (final MapEntry(key: device, value: size) in _sizes.entries) {
    for (final locale in ['ar', 'en']) {
      final brightness = locale == 'ar' ? Brightness.light : Brightness.dark;
      testWidgets('$device $locale: dashboard, invoices, editor, detail, settings', (tester) async {
        await _start(tester, size, locale, brightness);
        expect(find.byType(ShellPage), findsOneWidget);
        await _snap(tester, '$device-$locale-1-dashboard');

        shellIndex.value = 1;
        await _settle(tester);
        await _snap(tester, '$device-$locale-2-invoices');

        unawaited(
          Get.to<void>(
            () => const InvoiceEditorPage(
              draft: InvoiceDraft(customerId: 'k1', lines: _lines),
            ),
          ),
        );
        await _settle(tester);
        await _snap(tester, '$device-$locale-3-editor');
        Get.back<void>();
        await _settle(tester);

        unawaited(Get.to<void>(() => const InvoiceDetailPage(id: 'v3')));
        await _settle(tester);
        expect(Get.find<InvoicesController>().current.value?.status, InvoiceStatus.cleared);
        await _snap(tester, '$device-$locale-4-cleared');
        Get.back<void>();
        await _settle(tester);

        unawaited(Get.to<void>(() => const InvoiceDetailPage(id: 'v5')));
        await _settle(tester);
        await _snap(tester, '$device-$locale-5-rejected');
        Get.back<void>();
        await _settle(tester);

        shellIndex.value = 5;
        await _settle(tester);
        await _snap(tester, '$device-$locale-6-settings');

        shellIndex.value = 4;
        await _settle(tester);
        // The reply streams in piece by piece and lands as one message.
        await Get.find<AgentController>().ask('What is due this month?');
        await _settle(tester);
        expect(find.text('ok'), findsOneWidget);
        await _snap(tester, '$device-$locale-7-agent');

        // A credit invoice keeps the original's customer and payment type: both are locked.
        unawaited(Get.to<void>(() => InvoiceEditorPage(creditFor: _invoices[2])));
        await _settle(tester);
        await _snap(tester, '$device-$locale-8-credit');
        Get.back<void>();
        await _settle(tester);
        Get.reset();
      });

      testWidgets('$device $locale: set-up offers the companies already on Zirr', (tester) async {
        await _start(tester, size, locale, brightness, fresh: true);
        expect(find.byType(warm.CompanySetupPage), findsOneWidget);
        expect(find.byKey(const Key('add-to-existing')), findsOneWidget);
        // The first company has no tax number yet, so it is asked for.
        expect(find.byKey(const Key('existing-tax-number')), findsOneWidget);
        await _snap(tester, '$device-$locale-0-setup');
        Get.reset();
      });
    }
  }

  // The rebuild pass: typing in the editor redraws the line's total and the totals, not the lines, and the list pages
  // show their error line as soon as it is set.
  testWidgets('typing in a line keeps every field and redraws only the sums', (tester) async {
    await _start(tester, _sizes['desktop']!, 'en', Brightness.light);
    unawaited(
      Get.to<void>(
        () => const InvoiceEditorPage(
          draft: InvoiceDraft(customerId: 'k1', lines: _lines),
        ),
      ),
    );
    await _settle(tester);
    final before = tester.widgetList<TextField>(find.byType(TextField)).toList();
    await tester.enterText(find.widgetWithText(TextField, 'Qty').first, '2');
    await _settle(tester);
    final after = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(after, hasLength(before.length));
    for (var i = 0; i < before.length; i++) {
      expect(identical(before[i], after[i]), isTrue, reason: 'field $i was rebuilt');
    }
    final line = _lines.first.copyWith(quantity: 2);
    expect(find.text('${formatJod(round3(line.net + line.tax))} JOD'), findsOneWidget);
    expect(find.text('${formatJod(Totals.of([line, _lines[1]]).total)} JOD'), findsOneWidget);
    Get.back<void>();
    await _settle(tester);
    Get.reset();
  });

  testWidgets('customers and items show their error line on their own', (tester) async {
    await _start(tester, _sizes['desktop']!, 'en', Brightness.light);
    final catalog = Get.find<CatalogController>();
    for (final section in [2, 3]) {
      shellIndex.value = section;
      await _settle(tester);
      catalog.error.value = 'the network is down';
      await tester.pump();
      expect(find.text('the network is down'), findsOneWidget, reason: 'section $section');
      catalog.error.value = null;
      await tester.pump();
    }
    Get.reset();
  });
}
