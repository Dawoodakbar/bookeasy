/// The currencies in docs/api.md. All of them have 100 small units.
const currencies = {
  'PKR': 'Pakistani rupee',
  'USD': 'US dollar',
  'EUR': 'Euro',
  'GBP': 'British pound',
  'INR': 'Indian rupee',
  'AED': 'UAE dirham',
  'SAR': 'Saudi riyal',
  'CAD': 'Canadian dollar',
  'AUD': 'Australian dollar',
};

const maxPriceCents = 100000000;

// Plain digits, or commas as in 2,500 and 2,50,000, then up to two decimals.
final _amount = RegExp(r'^(\d+|\d{1,3}(?:,\d{2,3})*,\d{3})(?:\.(\d{1,2}))?$');

// Some phone keypads have a comma but no dot, so 49,99 means 49.99.
final _commaDecimals = RegExp(r'^(\d+),(\d{1,2})$');

/// Turns a typed amount such as `2,500` or `49.99` into the smallest unit, or
/// null when it is not an amount. Works on the digits only, because decimal
/// maths on a computer can be off by a cent.
int? parsePriceCents(String text) {
  final typed = text.trim();
  final match = _commaDecimals.firstMatch(typed) ?? _amount.firstMatch(typed);
  if (match == null) return null;
  final whole = match[1]!.replaceAll(',', '');
  final cents = (match[2] ?? '').padRight(2, '0');
  final digits = '$whole$cents'.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  // Longer numbers are far over the limit and may not fit in an int.
  return digits.length > 12 ? maxPriceCents + 1 : int.parse(digits);
}

/// `250000` becomes `2,500` and `4999` becomes `49.99`.
String formatAmount(int priceCents) {
  final whole = '${priceCents ~/ 100}'.replaceAllMapped(
    RegExp(r'\d(?=(\d{3})+$)'),
    (match) => '${match[0]},',
  );
  final cents = priceCents % 100;
  return cents == 0 ? whole : '$whole.${'$cents'.padLeft(2, '0')}';
}

String formatPrice(int priceCents, String currency) =>
    '$currency ${formatAmount(priceCents)}';

String currencyLabel(String code) => switch (currencies[code]) {
  final name? => '$code - $name',
  null => code,
};
