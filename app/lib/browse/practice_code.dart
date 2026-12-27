const codeLength = 6;

// The letters and digits in docs/api.md. Look-alikes are left out.
final _code = RegExp('^[2-9A-HJKMNP-Z]{$codeLength}\$');

/// Removes spaces and dashes, and makes the letters capitals.
String cleanCode(String text) =>
    text.replaceAll(RegExp(r'[\s\-\u2010-\u2015\u2212_.]'), '').toUpperCase();

String? validateCode(String? value) {
  final code = cleanCode(value ?? '');
  if (code.isEmpty) return 'Enter the code from your dentist';
  return _code.hasMatch(code)
      ? null
      : 'A code has $codeLength letters and numbers. It never has 0, 1, I, L '
            'or O, because they look alike.';
}
