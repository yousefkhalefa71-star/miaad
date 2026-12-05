/// Egyptian mobile numbers: 010 / 011 / 012 / 015 + 8 digits.
library;

final _local = RegExp(r'^01[0125]\d{8}$');

const _easternDigits = '٠١٢٣٤٥٦٧٨٩';

/// Normalises what a student types ("010 1234 5678", "+20 10…", Arabic digits)
/// to E.164 ("+201012345678"), or returns null if it isn't an Egyptian mobile.
String? normalizeEgyptianMobile(String input) {
  final buffer = StringBuffer();
  for (final ch in input.split('')) {
    final eastern = _easternDigits.indexOf(ch);
    if (eastern >= 0) {
      buffer.write(eastern);
    } else if (RegExp(r'\d').hasMatch(ch)) {
      buffer.write(ch);
    }
  }
  var digits = buffer.toString();
  if (digits.startsWith('0020')) digits = digits.substring(4);
  if (digits.startsWith('20') && digits.length == 12) digits = digits.substring(2);
  if (digits.length == 10 && digits.startsWith('1')) digits = '0$digits';
  if (!_local.hasMatch(digits)) return null;
  return '+2$digits';
}

/// "+201012345678" → "010 1234 5678"
String displayEgyptianMobile(String e164) {
  final local = e164.startsWith('+2') ? e164.substring(2) : e164;
  if (local.length != 11) return e164;
  return '${local.substring(0, 3)} ${local.substring(3, 7)} ${local.substring(7)}';
}

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Sign-in identifier: an email (lower-cased) or an Egyptian mobile (E.164); null if neither.
String? normalizeLogin(String input) {
  final s = input.trim();
  if (s.contains('@')) return _email.hasMatch(s) ? s.toLowerCase() : null;
  return normalizeEgyptianMobile(s);
}

/// How a sign-in identifier is shown back to the user.
String displayLogin(String login) => login.contains('@') ? login : displayEgyptianMobile(login);
