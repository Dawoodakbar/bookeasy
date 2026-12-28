import '../models/user.dart';

// Limits from docs/api.md.
const maxNameLength = 100;
const maxEmailLength = 254;
const minPasswordLength = 8;
const maxPasswordLength = 256;

const emailCodeLength = 8;

final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

String? validateName(String? value) {
  final name = (value ?? '').trim();
  if (name.isEmpty) return 'Enter your name';
  return name.length > maxNameLength
      ? 'Use at most $maxNameLength characters'
      : null;
}

String? validateEmail(String? value) {
  final email = (value ?? '').trim();
  if (email.isEmpty) return 'Enter your email';
  if (email.length > maxEmailLength) {
    return 'Use at most $maxEmailLength characters';
  }
  return _email.hasMatch(email) ? null : 'Enter a valid email address';
}

/// People may copy the space that makes the code easier to read.
String cleanEmailCode(String text) => text.replaceAll(RegExp(r'[\s-]'), '');

String? validateEmailCode(String? value) =>
    RegExp('^[0-9]{$emailCodeLength}\$').hasMatch(cleanEmailCode(value ?? ''))
    ? null
    : 'Enter the $emailCodeLength digits from the email';

String? validateExistingPassword(String? value) =>
    (value ?? '').isEmpty ? 'Enter your password' : null;

String? validateNewPassword(String? value) {
  final length = (value ?? '').length;
  if (length < minPasswordLength) {
    return 'Use at least $minPasswordLength characters';
  }
  return length > maxPasswordLength
      ? 'Use at most $maxPasswordLength characters'
      : null;
}

String? validateRole(UserRole? value) =>
    value == null ? 'Choose how you will use BookEasy' : null;
