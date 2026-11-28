/// How JoFotara identifies a buyer.
enum BuyerIdType {
  taxNumber('TN', 'Tax number'),
  nationalId('NIN', 'National ID'),
  personalNumber('PN', 'Personal number');

  const BuyerIdType(this.code, this.label);

  /// The schemeID JoFotara reads.
  final String code;

  /// English label, also the translation key.
  final String label;

  static BuyerIdType fromCode(String? code) => values.firstWhere((t) => t.code == code, orElse: () => taxNumber);
}

/// Someone the company invoices.
class Customer {
  const Customer({required this.id, required this.name, this.idType = BuyerIdType.taxNumber, this.idNumber, this.phone, this.postalCode, this.cityCode});

  factory Customer.fromJson(Map<String, Object?> json) => Customer(
    id: json['id']! as String,
    name: json['name']! as String,
    idType: BuyerIdType.fromCode(json['id_type'] as String?),
    idNumber: json['id_number'] as String?,
    phone: json['phone'] as String?,
    postalCode: json['postal_code'] as String?,
    cityCode: json['city_code'] as String?,
  );

  /// Empty until saved.
  final String id;
  final String name;
  final BuyerIdType idType;
  final String? idNumber;
  final String? phone;
  final String? postalCode;

  /// The governorate, such as JO-AM for Amman.
  final String? cityCode;

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'id_type': idType.code,
    'id_number': _blank(idNumber),
    'phone': _blank(phone),
    'postal_code': _blank(postalCode),
    'city_code': _blank(cityCode),
  };
}

String? _blank(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

/// Jordan's governorates, by ISO 3166-2 code, for the buyer's address.
const governorates = <String, String>{
  'JO-AM': 'Amman',
  'JO-IR': 'Irbid',
  'JO-AZ': 'Zarqa',
  'JO-BA': 'Balqa',
  'JO-MA': 'Mafraq',
  'JO-KA': 'Karak',
  'JO-JA': 'Jerash',
  'JO-AJ': 'Ajloun',
  'JO-MD': 'Madaba',
  'JO-AT': 'Tafilah',
  'JO-MN': "Ma'an",
  'JO-AQ': 'Aqaba',
};
