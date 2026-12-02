/// The company that issues the invoices: the seller JoFotara knows by its tax number and income-source sequence.
class Company {
  const Company({
    required this.id,
    required this.name,
    required this.taxNumber,
    required this.incomeSource,
    this.phone,
    this.address,
    this.jofotaraLinked = false,
  });

  factory Company.fromJson(Map<String, Object?> json) => Company(
    id: json['id']! as String,
    name: json['name']! as String,
    taxNumber: json['tax_number']! as String,
    incomeSource: json['income_source']! as String,
    phone: json['phone'] as String?,
    address: json['address'] as String?,
    jofotaraLinked: json['jofotara_linked'] as bool? ?? false,
  );

  final String id;
  final String name;
  final String taxNumber;
  final String incomeSource;
  final String? phone;
  final String? address;

  /// Whether a Client ID and Secret Key are stored, so invoices go to JoFotara.
  final bool jofotaraLinked;

  /// The fields a person edits, as the database names them.
  Map<String, Object?> toProfileJson() => {'name': name, 'tax_number': taxNumber, 'income_source': incomeSource, 'phone': phone, 'address': address};

  Company copyWith({String? name, String? taxNumber, String? incomeSource, String? phone, String? address, bool? jofotaraLinked}) => Company(
    id: id,
    name: name ?? this.name,
    taxNumber: taxNumber ?? this.taxNumber,
    incomeSource: incomeSource ?? this.incomeSource,
    phone: phone ?? this.phone,
    address: address ?? this.address,
    jofotaraLinked: jofotaraLinked ?? this.jofotaraLinked,
  );
}

/// A company the person owns in another Zirr product (Zirr ERP, POS, Commerce...) that does not run Zirr Invoice yet.
/// Adding Zirr Invoice to it keeps the same company, people and login (zirr-starter docs/PLATFORM.md).
class OtherCompany {
  const OtherCompany({required this.id, required this.name, this.taxNumber});

  factory OtherCompany.fromJson(Map<String, Object?> json) =>
      OtherCompany(id: json['id']! as String, name: json['name']! as String, taxNumber: json['tax_number'] as String?);

  final String id;
  final String name;

  /// Null when the company has not given one yet; JoFotara needs it, so it is asked for first.
  final String? taxNumber;
}
