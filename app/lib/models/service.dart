/// Something patients can book, such as a cleaning.
class Service {
  const Service({
    required this.id,
    required this.name,
    required this.durationMin,
    required this.priceCents,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory Service.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'durationMin': final int durationMin,
      'priceCents': final int priceCents,
    }
        when durationMin > 0 && priceCents >= 0 =>
      Service(
        id: id,
        name: name,
        durationMin: durationMin,
        priceCents: priceCents,
      ),
    _ => throw const FormatException('Invalid service'),
  };

  final String id;
  final String name;
  final int durationMin;

  /// In the smallest unit of the practice's currency.
  final int priceCents;
}
