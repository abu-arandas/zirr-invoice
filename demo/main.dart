// The demo build of Zirr Invoice: the real app's screens on made-up data kept in memory, for the landing page's
// screenshots and the demo video. It never reaches Supabase or JoFotara, and the app itself never runs on it
// (ARCHITECTURE.md, rule 3: this file lives outside lib/ and only `flutter build web -t demo/main.dart` uses it).
//
// JoFotara has no sandbox, so in this build "Send to JoFotara" answers "cleared" with a made-up QR after a short
// wait, the way the real system answers a valid invoice. The video says it shows demo data.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:zirr_invoice/app.dart';
import 'package:zirr_invoice/bindings/app_binding.dart';
import 'package:zirr_invoice/models/agent_message.dart';
import 'package:zirr_invoice/models/company.dart';
import 'package:zirr_invoice/models/customer.dart';
import 'package:zirr_invoice/models/invoice.dart';
import 'package:zirr_invoice/models/item.dart';
import 'package:zirr_invoice/services/agent_service.dart';
import 'package:zirr_invoice/services/auth_service.dart';
import 'package:zirr_invoice/services/catalog_repository.dart';
import 'package:zirr_invoice/services/company_repository.dart';
import 'package:zirr_invoice/services/invoices_repository.dart';

void main() => runApp(
  InvoiceApp(
    binding: AppBinding(auth: _DemoAuth(), company: _DemoCompanies(), catalog: _DemoCatalog(), invoices: _DemoInvoices(), agent: _DemoAgent()),
  ),
);

/// Waits like a network call, so the app's loading states show as they would.
Future<void> _wait([int ms = 350]) => Future<void>.delayed(Duration(milliseconds: ms));

class _DemoAuth implements AuthService {
  @override
  String? get userId => 'demo';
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

class _DemoCompanies implements CompanyRepository {
  var _company = const Company(
    id: 'demo-co',
    name: 'شركة زِرّ التجريبية',
    taxNumber: '100200300',
    incomeSource: '1',
    phone: '0790000000',
    address: 'عمّان',
    jofotaraLinked: true,
  );

  @override
  Future<Company?> current() async => _company;
  @override
  Future<Company> create({required String name, required String taxNumber, required String incomeSource, String? phone, String? address}) async =>
      _company = Company(id: 'demo-co', name: name, taxNumber: taxNumber, incomeSource: incomeSource, phone: phone, address: address);
  @override
  Future<Company> update(Company company) async => _company = company;
  @override
  Future<List<OtherCompany>> others() async => const [];
  @override
  Future<Company> addTo(String companyId, {required String incomeSource, String? taxNumber}) async => _company;
  @override
  Future<void> linkJoFotara(String companyId, {required String clientId, required String secretKey}) async =>
      _company = _company.copyWith(jofotaraLinked: true);
  @override
  Future<void> unlinkJoFotara(String companyId) async => _company = _company.copyWith(jofotaraLinked: false);
}

final _customers = <Customer>[
  const Customer(id: 'k1', name: 'شركة النموذج للتوريدات', idNumber: '400500600', phone: '0780000001', cityCode: 'JO-AM'),
  const Customer(id: 'k2', name: 'مؤسسة المثال التجارية', idNumber: '700800900', phone: '0770000002', cityCode: 'JO-IR'),
  const Customer(id: 'k3', name: 'Example Logistics', idNumber: '300400500', cityCode: 'JO-AQ'),
];

final _items = <Item>[
  const Item(id: 'i1', name: 'عقد صيانة شهري', unitPrice: 250),
  const Item(id: 'i2', name: 'ساعة استشارات', unitPrice: 40),
  const Item(id: 'i3', name: 'تركيب وتشغيل', unitPrice: 120),
  const Item(id: 'i4', name: 'كتب ومواد تدريب', unitPrice: 15, taxCategory: TaxCategory.exempt, taxRate: 0),
];

class _DemoCatalog implements CatalogRepository {
  var _next = 100;

  @override
  Future<List<Customer>> customers(String companyId) async => [..._customers];
  @override
  Future<List<Item>> items(String companyId) async => [..._items];
  @override
  Future<Customer> saveCustomer(String companyId, Customer customer) async {
    await _wait();
    final saved = customer.id.isEmpty
        ? Customer(
            id: 'k${_next++}',
            name: customer.name,
            idType: customer.idType,
            idNumber: customer.idNumber,
            phone: customer.phone,
            postalCode: customer.postalCode,
            cityCode: customer.cityCode,
          )
        : customer;
    _customers
      ..removeWhere((c) => c.id == saved.id)
      ..add(saved);
    return saved;
  }

  @override
  Future<Item> saveItem(String companyId, Item item) async {
    await _wait();
    final saved = item.id.isEmpty
        ? Item(id: 'i${_next++}', name: item.name, unitPrice: item.unitPrice, taxCategory: item.taxCategory, taxRate: item.taxRate)
        : item;
    _items
      ..removeWhere((i) => i.id == saved.id)
      ..add(saved);
    return saved;
  }

  @override
  Future<void> removeCustomer(String id) async => _customers.removeWhere((c) => c.id == id);
  @override
  Future<void> removeItem(String id) async => _items.removeWhere((i) => i.id == id);
}

/// A made-up QR payload: JoFotara's real one is a signed TLV string it returns with a cleared invoice.
const _demoQr = 'AQ7YtNix2YPYqSDYstmQ2LHZkSDYp9mE2KrYrNix2YrYqNmK2KkCCTEwMDIwMDMwMA==';

Invoice _make({
  required int n,
  required Customer customer,
  required List<InvoiceLine> lines,
  required InvoiceStatus status,
  required int daysAgo,
  Payment payment = Payment.receivable,
  bool credit = false,
  String? originalId,
  String? originalNumber,
  String? returnReason,
  String? message,
}) {
  final t = Totals.of(lines);
  final when = _daysAgo(daysAgo);
  return Invoice(
    id: 'v$n',
    number: '${credit ? 'CRN' : 'INV'}-${n.toString().padLeft(6, '0')}',
    issueDate: when,
    createdAt: when,
    isCredit: credit,
    customer: customer,
    payment: payment,
    originalId: originalId,
    originalNumber: originalNumber,
    returnReason: returnReason,
    subtotal: t.subtotal,
    discountTotal: t.discount,
    taxTotal: t.tax,
    total: t.total,
    status: status,
    qr: status == InvoiceStatus.cleared ? _demoQr : null,
    message: message,
    lines: lines,
  );
}

/// [days] (0 to 3) days before now. The dashboard and Zirr Agent count only this month's invoices, so in a month's
/// first four days the demo invoices are spread over the part of the month gone so far, in the same order, instead
/// of falling into last month and leaving the dashboard empty.
DateTime _daysAgo(int days) {
  final now = DateTime.now();
  final room = now.difference(DateTime(now.year, now.month));
  return now.subtract(room > const Duration(days: 4) ? Duration(days: days) : room * (days / 4));
}

InvoiceLine _line(Item item, double quantity, {double discount = 0}) => InvoiceLine(
  description: item.name,
  quantity: quantity,
  unitPrice: item.unitPrice,
  discount: discount,
  taxCategory: item.taxCategory,
  taxRate: item.taxRate,
);

final _invoices = <Invoice>[
  _make(n: 7, customer: _customers[1], lines: [_line(_items[1], 6)], status: InvoiceStatus.rejected, daysAgo: 0, message: 'رقم هوية المشتري غير صحيح'),
  _make(n: 6, customer: _customers[2], lines: [_line(_items[2], 2), _line(_items[1], 3)], status: InvoiceStatus.ready, daysAgo: 1),
  _make(n: 5, customer: _customers[0], lines: [_line(_items[0], 1), _line(_items[3], 10)], status: InvoiceStatus.cleared, daysAgo: 1),
  _make(n: 4, customer: _customers[1], lines: [_line(_items[0], 3, discount: 75)], status: InvoiceStatus.cleared, daysAgo: 2, payment: Payment.cash),
  _make(n: 3, customer: _customers[2], lines: [_line(_items[1], 12), _line(_items[2], 1)], status: InvoiceStatus.cleared, daysAgo: 3),
  _make(n: 2, customer: _customers[0], lines: [_line(_items[0], 2)], status: InvoiceStatus.cleared, daysAgo: 3),
];

class _DemoInvoices implements InvoicesRepository {
  var _nextInvoice = 8;
  var _nextCredit = 1;

  @override
  Future<List<Invoice>> list(String companyId) async {
    await _wait();
    return [..._invoices]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<Invoice> get(String id) async {
    await _wait(200);
    return _invoices.firstWhere((i) => i.id == id);
  }

  @override
  Future<Invoice> save(String companyId, InvoiceDraft draft, {String? id, String? originalId, String? returnReason}) async {
    await _wait();
    final customer = _customers.firstWhere((c) => c.id == draft.customerId, orElse: () => _customers.first);
    final old = id == null ? null : _invoices.firstWhere((i) => i.id == id);
    final original = originalId == null ? null : _invoices.firstWhere((i) => i.id == originalId);
    final credit = original != null || (old?.isCredit ?? false);
    final n = old == null ? (credit ? _nextCredit++ : _nextInvoice++) : int.parse(old.number.split('-').last);
    final t = Totals.of(draft.lines);
    final saved = Invoice(
      id: old?.id ?? 'v${credit ? 'c' : ''}$n',
      number: '${credit ? 'CRN' : 'INV'}-${n.toString().padLeft(6, '0')}',
      issueDate: draft.issueDate ?? DateTime.now(),
      createdAt: old?.createdAt ?? DateTime.now(),
      isCredit: credit,
      customer: original?.customer ?? customer,
      payment: draft.payment,
      note: draft.note,
      originalId: original?.id ?? old?.originalId,
      originalNumber: original?.number ?? old?.originalNumber,
      returnReason: returnReason ?? old?.returnReason,
      subtotal: t.subtotal,
      discountTotal: t.discount,
      taxTotal: t.tax,
      total: t.total,
      lines: draft.lines,
    );
    _invoices
      ..removeWhere((i) => i.id == saved.id)
      ..add(saved);
    return saved;
  }

  @override
  Future<void> remove(String id) async => _invoices.removeWhere((i) => i.id == id);

  @override
  Future<SendResult> send(String id) async {
    await _wait(1400);
    final i = _invoices.indexWhere((v) => v.id == id);
    final v = _invoices[i];
    _invoices[i] = Invoice(
      id: v.id,
      number: v.number,
      issueDate: v.issueDate,
      createdAt: v.createdAt,
      isCredit: v.isCredit,
      customer: v.customer,
      payment: v.payment,
      note: v.note,
      originalId: v.originalId,
      originalNumber: v.originalNumber,
      returnReason: v.returnReason,
      subtotal: v.subtotal,
      discountTotal: v.discountTotal,
      taxTotal: v.taxTotal,
      total: v.total,
      status: InvoiceStatus.cleared,
      qr: _demoQr,
      lines: v.lines,
    );
    return const SendResult(status: InvoiceStatus.cleared);
  }
}

/// Answers the way the real agent does for the demo's three suggested questions: why the last invoice was rejected,
/// this month's sales tax, and a drafted invoice for consulting hours. Anything else gets a plain note that the demo
/// only answers those three.
class _DemoAgent implements AgentService {
  /// Writes the answer a few words at a time, the way the real agent streams it, then hands over any draft.
  @override
  Stream<AgentChunk> reply(String companyId, List<AgentMessage> history, {required String locale}) async* {
    final answer = await _answer(history, locale: locale);
    final words = answer.text.split(' ');
    for (var i = 0; i < words.length; i++) {
      await _wait(45);
      yield AgentChunk(i == 0 ? words[i] : ' ${words[i]}');
    }
    if (answer.draft case final draft?) yield AgentChunk('', draft: draft);
  }

  Future<AgentMessage> _answer(List<AgentMessage> history, {required String locale}) async {
    await _wait(900);
    final ar = locale.startsWith('ar');
    final asked = history.lastWhere((m) => m.fromUser, orElse: () => const AgentMessage(fromUser: true, text: '')).text;
    if (RegExp('جهّز|جهز|اعمل|draft|make', caseSensitive: false).hasMatch(asked)) {
      return AgentMessage(
        fromUser: false,
        text: ar
            ? 'جهّزت مسودة فاتورة لشركة النموذج للتوريدات: ثلاث ساعات استشارة بسعر 40 دينارًا للساعة، بالآجل. افتحها لتراجعها وتحفظها.'
            : 'I drafted an invoice for شركة النموذج للتوريدات: three consulting hours at 40 JOD each, on credit. Open it to check and save.',
        draft: InvoiceDraft(customerId: 'k1', lines: [_line(_items[1], 3)]),
      );
    }
    if (RegExp('رُفضت|رفضت|reject', caseSensitive: false).hasMatch(asked)) {
      return AgentMessage(
        fromUser: false,
        text: ar ? 'رفضت جوفوترة الفاتورة INV-000007 لمؤسسة المثال التجارية لأن رقم هوية المشتري غير صحيح. صحّح الرقم في بطاقة العميل، ثم أرسلها من جديد.' : 'JoFotara rejected INV-000007 for مؤسسة المثال التجارية because the buyer’s ID number is wrong. Fix the number on the customer, then send it again.',
      );
    }
    if (!RegExp('ضريب|مبيعات|tax|sales', caseSensitive: false).hasMatch(asked)) {
      return AgentMessage(
        fromUser: false,
        text: ar
            ? 'هذه نسخة تجريبية تجيب فقط على الأسئلة الثلاثة المقترحة. في النسخة الحقيقية يقرأ مساعد زِرّ بيانات شركتك ويجيب على أي سؤال عنها.'
            : 'This demo only answers the three suggested questions. In the real app, Zirr Agent reads your company’s data and answers any question about it.',
      );
    }
    // Same figures as the dashboard: this month's cleared invoices, credits taken off.
    final now = DateTime.now();
    final month = _invoices.where((i) => i.status == InvoiceStatus.cleared && i.issueDate.year == now.year && i.issueDate.month == now.month);
    final count = month.where((i) => !i.isCredit).length;
    final total = month.fold<double>(0, (s, i) => s + (i.isCredit ? -i.total : i.total));
    final tax = month.fold<double>(0, (s, i) => s + (i.isCredit ? -i.taxTotal : i.taxTotal));
    return AgentMessage(
      fromUser: false,
      text: ar
          ? 'هذا الشهر قبلت جوفوترة $count فواتير بمجموع ${total.toStringAsFixed(3)} دينار، منها ${tax.toStringAsFixed(3)} دينار ضريبة مبيعات.'
          : 'This month JoFotara cleared $count invoices, ${total.toStringAsFixed(3)} JOD in total, of which ${tax.toStringAsFixed(3)} JOD is sales tax.',
    );
  }
}
