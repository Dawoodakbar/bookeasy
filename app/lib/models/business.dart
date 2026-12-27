/// The practice an owner manages. It has one time zone and one currency.
class Business {
  const Business({
    required this.id,
    required this.name,
    required this.address,
    required this.timezone,
    required this.currency,
    required this.code,
    required this.bookable,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory Business.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'address': final String address,
      'timezone': final String timezone,
      'currency': final String currency,
      'code': final String code,
      'bookable': final bool bookable,
    } =>
      Business(
        id: id,
        name: name,
        address: address,
        timezone: timezone,
        currency: currency,
        code: code,
        bookable: bookable,
      ),
    _ => throw const FormatException('Invalid business'),
  };

  final String id;
  final String name;
  final String address;
  final String timezone;
  final String currency;

  /// What customers type to find this practice.
  final String code;

  /// Whether customers can find it. The server decides.
  final bool bookable;
}
