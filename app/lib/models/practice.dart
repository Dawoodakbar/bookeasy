import 'service.dart';
import 'staff_member.dart';

/// One search result.
class PracticeSummary {
  const PracticeSummary({
    required this.id,
    required this.name,
    required this.address,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory PracticeSummary.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'address': final String address,
    } =>
      PracticeSummary(id: id, name: name, address: address),
    _ => throw const FormatException('Invalid practice'),
  };

  final String id;
  final String name;
  final String address;
}

/// The page customers see. Only what can really be booked is on it.
class Practice {
  const Practice({
    required this.id,
    required this.name,
    required this.address,
    required this.timezone,
    required this.currency,
    required this.services,
    required this.staff,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory Practice.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'address': final String address,
      'timezone': final String timezone,
      'currency': final String currency,
      'services': final List<dynamic> services,
      'staff': final List<dynamic> staff,
    } =>
      Practice(
        id: id,
        name: name,
        address: address,
        timezone: timezone,
        currency: currency,
        services: [for (final item in services) Service.fromJson(item)],
        staff: [for (final item in staff) StaffMember.fromJson(item)],
      ),
    _ => throw const FormatException('Invalid practice'),
  };

  final String id;
  final String name;
  final String address;
  final String timezone;
  final String currency;
  final List<Service> services;
  final List<StaffMember> staff;

  List<StaffMember> staffOffering(Service service) => [
    for (final member in staff)
      if (member.serviceIds.contains(service.id)) member,
  ];
}
