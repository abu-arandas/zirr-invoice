import 'money.dart';

/// How a line is taxed: general sales tax at a rate, exempt, or zero-rated.
enum TaxCategory {
  standard('S', 'Sales tax'),
  exempt('Z', 'Exempt'),
  zeroRated('O', 'Zero-rated');

  const TaxCategory(this.code, this.label);

  final String code;
  final String label;

  static TaxCategory fromCode(String? code) => values.firstWhere((t) => t.code == code, orElse: () => standard);
}

/// Jordan's general sales tax rate.
const generalSalesTax = 16.0;

/// Something the company sells, with its price before tax.
class Item {
  const Item({required this.id, required this.name, required this.unitPrice, this.taxCategory = TaxCategory.standard, this.taxRate = generalSalesTax});

  factory Item.fromJson(Map<String, Object?> json) => Item(
    id: json['id']! as String,
    name: json['name']! as String,
    unitPrice: readNum(json['unit_price']),
    taxCategory: TaxCategory.fromCode(json['tax_category'] as String?),
    taxRate: readNum(json['tax_rate']),
  );

  final String id;
  final String name;
  final double unitPrice;
  final TaxCategory taxCategory;
  final double taxRate;

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'unit_price': round3(unitPrice),
    'tax_category': taxCategory.code,
    'tax_rate': taxCategory == TaxCategory.standard ? taxRate : 0,
  };
}
