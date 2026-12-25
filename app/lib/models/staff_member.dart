class StaffMember {
  const StaffMember({
    required this.id,
    required this.name,
    required this.serviceIds,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory StaffMember.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'serviceIds': final List<dynamic> serviceIds,
    }
        when serviceIds.every((id) => id is String) =>
      StaffMember(id: id, name: name, serviceIds: {...serviceIds.cast()}),
    _ => throw const FormatException('Invalid staff member'),
  };

  final String id;
  final String name;
  final Set<String> serviceIds;
}
