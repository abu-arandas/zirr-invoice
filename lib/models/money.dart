/// Amounts in JOD, kept to fils (3 decimals) the way JoFotara and the database round them.
double round3(num value) => (value * 1000).roundToDouble() / 1000;

/// `1234.5` as `1,234.500`. Digits stay Latin in both languages, as on Jordanian tax invoices.
String formatJod(num value) {
  final fixed = round3(value).toStringAsFixed(3);
  final negative = fixed.startsWith('-');
  final parts = (negative ? fixed.substring(1) : fixed).split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${negative ? '-' : ''}$whole.${parts[1]}';
}

/// Reads a numeric column, which PostgREST sends as a number or, for numeric types, sometimes as text.
double readNum(Object? value) => switch (value) {
  final num n => n.toDouble(),
  final String s => double.tryParse(s) ?? 0,
  _ => 0,
};

/// A quantity as people write it: 12, 2.5 or 0.125, without trailing zeros.
String formatQuantity(num value) {
  final text = round3(value).toStringAsFixed(3);
  return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
}
