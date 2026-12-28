enum UserRole { customer, owner }

class User {
  const User({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.emailConfirmed,
  });

  /// Throws a [FormatException] when the data does not match docs/api.md.
  factory User.fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'email': final String email,
      'role': final String role,
      'emailConfirmed': final bool emailConfirmed,
    } =>
      User(
        id: id,
        name: name,
        email: email,
        role:
            UserRole.values.asNameMap()[role] ??
            (throw FormatException('Unknown role: $role')),
        emailConfirmed: emailConfirmed,
      ),
    _ => throw const FormatException('Invalid user'),
  };

  final String id;
  final String name;
  final String email;
  final UserRole role;

  /// Only confirmed addresses get emails about appointments.
  final bool emailConfirmed;
}
