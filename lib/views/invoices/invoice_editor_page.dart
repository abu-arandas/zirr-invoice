import 'dart:async';

import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/breakpoints.dart';
import '../../controllers/catalog_controller.dart';
import '../../controllers/invoice_editor_controller.dart';
import '../../controllers/invoices_controller.dart';
import '../../models/invoice.dart';
import '../../models/item.dart';
import '../../models/money.dart';
import '../../widgets/invoice_bits.dart';
import '../../widgets/motion.dart';
import '../customers/customers_page.dart';
import 'invoice_detail_page.dart';

/// Writes an invoice: who it is for, cash or on credit, and its lines, with the totals as they will reach JoFotara.
/// Also writes a credit invoice for [creditFor], changes the draft [editing], or opens a Zirr Agent [draft].
class InvoiceEditorPage extends StatefulWidget {
  const InvoiceEditorPage({this.editing, this.creditFor, this.draft, super.key});

  final Invoice? editing;
  final Invoice? creditFor;
  final InvoiceDraft? draft;

  @override
  State<InvoiceEditorPage> createState() => _InvoiceEditorPageState();
}

class _InvoiceEditorPageState extends State<InvoiceEditorPage> {
  late final InvoiceEditorController _editor = InvoiceEditorController(
    Get.find<InvoicesController>(),
    editing: widget.editing,
    creditFor: widget.creditFor,
    draft: widget.draft,
  );
  late final _note = TextEditingController(text: _editor.note.value);
  late final _reason = TextEditingController(text: _editor.reason.value);

  /// Bumped when lines are added or removed, so each line's fields are built fresh for its new place.
  var _generation = 0;

  @override
  void dispose() {
    _note.dispose();
    _reason.dispose();
    _editor.onClose();
    super.dispose();
  }

  Future<void> _save() async {
    final saved = await _editor.save();
    if (saved != null) unawaited(Get.off<void>(() => InvoiceDetailPage(id: saved.id)));
  }

  Future<void> _pickItem() async {
    final items = Get.find<CatalogController>().items;
    final picked = await showModalBottomSheet<Item>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: items.isEmpty
            ? Padding(padding: const EdgeInsets.all(24), child: Text('No items yet. Add them on the Items page, or write a line by hand.'.tr))
            : ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, i) => ListTile(
                  title: Text(items[i].name),
                  subtitle: Text(items[i].taxCategory.label.tr),
                  trailing: Jod(items[i].unitPrice),
                  onTap: () => Navigator.pop(context, items[i]),
                ),
              ),
      ),
    );
    if (picked != null) {
      _editor.addItem(picked);
      setState(() => _generation++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = Get.find<CatalogController>();
    final theme = Theme.of(context);
    final title = _editor.isCredit
        ? 'Credit invoice'.tr
        : widget.editing == null
        ? 'New invoice'.tr
        : widget.editing!.number;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          GridContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.creditFor != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Corrects @number. Keep the lines being returned, at most what was invoiced.'.trParams({'number': widget.creditFor!.number})),
                  ),
                Panel(
                  child: Obx(
                    () => GridRow(
                      children: [
                        GridCol(
                          md: 6,
                          child: Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String?>(
                                  key: const Key('customer'),
                                  initialValue: catalog.customer(_editor.customerId.value)?.id,
                                  isExpanded: true,
                                  decoration: InputDecoration(labelText: 'Customer'.tr),
                                  items: [
                                    DropdownMenuItem(child: Text('Cash customer'.tr)),
                                    for (final c in catalog.customers)
                                      DropdownMenuItem(
                                        value: c.id,
                                        child: Text(c.name, overflow: TextOverflow.ellipsis),
                                      ),
                                  ],
                                  // A credit invoice is for the same customer as the invoice it corrects.
                                  onChanged: _editor.isCredit ? null : (id) => _editor.customerId.value = id,
                                ),
                              ),
                              IconButton(
                                tooltip: 'New customer'.tr,
                                icon: const Icon(Icons.person_add_alt),
                                onPressed: _editor.isCredit
                                    ? null
                                    : () async {
                                        final made = await editCustomer(context);
                                        if (made != null) _editor.customerId.value = made.id;
                                      },
                              ),
                            ],
                          ),
                        ),
                        GridCol(
                          md: 6,
                          child: SegmentedButton<Payment>(
                            segments: [for (final p in Payment.values) ButtonSegment(value: p, label: Text(p.label.tr))],
                            selected: {_editor.payment.value},
                            onSelectionChanged: _editor.isCredit ? null : (s) => _editor.payment.value = s.first,
                          ),
                        ),
                        GridCol(
                          md: 6,
                          child: InkWell(
                            onTap: () async {
                              final today = DateUtils.dateOnly(DateTime.now());
                              final first = today.subtract(const Duration(days: 365));
                              final current = DateUtils.dateOnly(_editor.issueDate.value);
                              final d = await showDatePicker(
                                context: context,
                                // An older draft opens on the earliest date the picker allows, not outside it.
                                initialDate: current.isBefore(first) ? first : (current.isAfter(today) ? today : current),
                                firstDate: first,
                                lastDate: today,
                              );
                              if (d != null) _editor.issueDate.value = d;
                            },
                            child: InputDecorator(
                              decoration: InputDecoration(labelText: 'Issue date'.tr, suffixIcon: const Icon(Icons.event)),
                              child: Text(formatDate(_editor.issueDate.value), textDirection: TextDirection.ltr, textAlign: TextAlign.start),
                            ),
                          ),
                        ),
                        GridCol(
                          md: 6,
                          child: _editor.isCredit
                              ? TextField(
                                  key: const Key('reason'),
                                  controller: _reason,
                                  decoration: InputDecoration(labelText: 'Reason for the credit'.tr),
                                  onChanged: (v) => _editor.reason.value = v,
                                )
                              : TextField(
                                  controller: _note,
                                  decoration: InputDecoration(labelText: 'Note (optional)'.tr),
                                  onChanged: (v) => _editor.note.value = v,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Lines'.tr, style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                // Lines are added and removed only here, with setState, so typing in a line redraws that line's total
                // and the totals below, not every line.
                Column(
                  children: [
                    for (final (i, line) in _editor.lines.indexed)
                      Appear(
                        key: ValueKey('$_generation-$i'),
                        child: _LineEditor(
                          line: line,
                          onChanged: (l) => _editor.updateLine(i, l),
                          onRemove: () => setState(() {
                            _editor.removeLine(i);
                            _generation++;
                          }),
                        ),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('add-item'),
                      onPressed: _pickItem,
                      icon: const Icon(Icons.inventory_2_outlined),
                      label: Text('Add an item'.tr),
                    ),
                    TextButton.icon(
                      key: const Key('add-line'),
                      onPressed: () => setState(() {
                        _editor.addBlank();
                        _generation++;
                      }),
                      icon: const Icon(Icons.add),
                      label: Text('Write a line'.tr),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Obx(() => _TotalsPanel(totals: _editor.totals)),
                Obx(() => ErrorLine(_editor.error.value)),
                const SizedBox(height: 8),
                PressScale(
                  child: Obx(
                    () => FilledButton.icon(
                      key: const Key('save-invoice'),
                      onPressed: Get.find<InvoicesController>().busy.value ? null : _save,
                      icon: const Icon(Icons.save_outlined),
                      label: Text('Save invoice'.tr),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One line: what, how many, the price before tax, any discount, and how it is taxed.
class _LineEditor extends StatefulWidget {
  const _LineEditor({required this.line, required this.onChanged, required this.onRemove});

  final InvoiceLine line;
  final ValueChanged<InvoiceLine> onChanged;
  final VoidCallback onRemove;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final _description = TextEditingController(text: widget.line.description);
  late final _quantity = TextEditingController(text: _plain(widget.line.quantity));
  late final _price = TextEditingController(text: _plain(widget.line.unitPrice));
  late final _discount = TextEditingController(text: widget.line.discount == 0 ? '' : _plain(widget.line.discount));

  /// The line as typed so far. Only this line's total watches it.
  late final _line = ValueNotifier(widget.line);

  static String _plain(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  static double _read(String s) => double.tryParse(s.trim().replaceAll(',', '.')) ?? 0;

  @override
  void dispose() {
    for (final c in [_description, _quantity, _price, _discount]) {
      c.dispose();
    }
    _line.dispose();
    super.dispose();
  }

  void _changed({TaxCategory? category}) {
    _line.value = _line.value.copyWith(
      description: _description.text,
      quantity: _read(_quantity.text),
      unitPrice: _read(_price.text),
      discount: _read(_discount.text),
      taxCategory: category,
    );
    widget.onChanged(_line.value);
  }

  @override
  Widget build(BuildContext context) {
    const numbers = TextInputType.numberWithOptions(decimal: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: GridRow(
                gutter: 12,
                children: [
                  GridCol(
                    md: 12,
                    lg: 4,
                    child: TextField(
                      controller: _description,
                      decoration: InputDecoration(labelText: 'Description'.tr),
                      onChanged: (_) => _changed(),
                    ),
                  ),
                  GridCol(
                    xs: 4,
                    lg: 2,
                    child: TextField(
                      controller: _quantity,
                      keyboardType: numbers,
                      decoration: InputDecoration(labelText: 'Qty'.tr),
                      onChanged: (_) => _changed(),
                    ),
                  ),
                  GridCol(
                    xs: 4,
                    lg: 2,
                    child: TextField(
                      controller: _price,
                      keyboardType: numbers,
                      decoration: InputDecoration(labelText: 'Price'.tr),
                      onChanged: (_) => _changed(),
                    ),
                  ),
                  GridCol(
                    xs: 4,
                    lg: 2,
                    child: TextField(
                      controller: _discount,
                      keyboardType: numbers,
                      decoration: InputDecoration(labelText: 'Discount'.tr),
                      onChanged: (_) => _changed(),
                    ),
                  ),
                  GridCol(
                    lg: 2,
                    child: DropdownButtonFormField<TaxCategory>(
                      initialValue: widget.line.taxCategory,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: 'Tax'.tr),
                      items: [
                        for (final t in TaxCategory.values)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t == TaxCategory.standard ? '${t.label.tr} ${generalSalesTax.toStringAsFixed(0)}%' : t.label.tr),
                          ),
                      ],
                      onChanged: (t) => _changed(category: t),
                    ),
                  ),
                  GridCol(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ValueListenableBuilder(valueListenable: _line, builder: (context, line, _) => Jod(round3(line.net + line.tax), strong: true)),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(tooltip: 'Remove line'.tr, icon: const Icon(Icons.close), onPressed: widget.onRemove),
          ],
        ),
      ),
    );
  }
}

class _TotalsPanel extends StatelessWidget {
  const _TotalsPanel({required this.totals});

  final Totals totals;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, double value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label.tr, style: TextStyle(fontWeight: strong ? FontWeight.w700 : null)),
          ),
          Jod(value, strong: strong),
        ],
      ),
    );
    return Panel(
      child: Column(
        children: [
          row('Subtotal', totals.subtotal),
          row('Discount', totals.discount),
          row('Sales tax', totals.tax),
          const Divider(),
          row('Total', totals.total, strong: true),
        ],
      ),
    );
  }
}
