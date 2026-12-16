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

/// "+201012345678" → "010 1234 5678", wrapped in a left-to-right isolate so it
/// isn't shown reversed ("5678 1234 010") inside Arabic text.
String displayEgyptianMobile(String e164) => '\u2066${_spaced(e164)}\u2069';

/// The same digits without the direction marks, for copying or dialling.
String plainEgyptianMobile(String e164) => _spaced(e164);

String _spaced(String e164) {
  // Accepts "+2010…" and the stored form without "+" ("2010…").
  final digits = e164.startsWith('+') ? e164.substring(1) : e164;
  final local = digits.length == 12 && digits.startsWith('20') ? digits.substring(1) : digits;
  if (local.length != 11) return e164;
  return '${local.substring(0, 3)} ${local.substring(3, 7)} ${local.substring(7)}';
}

/// Supabase signs students in by email + password, so each mobile gets a
/// fixed internal address the student never sees. No mail is ever sent to it.
const phoneEmailDomain = 'phone.miaad.app';

/// "+201012345678" → "201012345678@phone.miaad.app"
String phoneEmail(String e164) => '${e164.replaceFirst('+', '')}@$phoneEmailDomain';

/// The mobile (E.164) behind an internal address, or null for any other email.
String? phoneFromEmail(String? email) {
  final m = RegExp(r'^(201[0125]\d{8})@' + RegExp.escape(phoneEmailDomain) + r'$').firstMatch(email ?? '');
  return m == null ? null : '+${m[1]}';
}
