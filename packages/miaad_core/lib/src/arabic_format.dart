/// Small Arabic formatting helpers (no locale data download needed).
library;

const _weekdays = {
  DateTime.saturday: 'السبت',
  DateTime.sunday: 'الأحد',
  DateTime.monday: 'الاتنين',
  DateTime.tuesday: 'التلات',
  DateTime.wednesday: 'الأربع',
  DateTime.thursday: 'الخميس',
  DateTime.friday: 'الجمعة',
};

const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// Western digits → Arabic-Indic digits (١٢٣).
String arabicDigits(Object value) {
  const western = '0123456789';
  const eastern = '٠١٢٣٤٥٦٧٨٩';
  return value.toString().split('').map((c) {
    final i = western.indexOf(c);
    return i < 0 ? c : eastern[i];
  }).join();
}

String arabicWeekday(DateTime d) => _weekdays[d.weekday]!;

/// "يوم واحد" / "يومين" / "٣ أيام" / "١١ يوم"
String arabicDayCount(int n) => switch (n) {
  0 => 'مفيش أيام',
  1 => 'يوم واحد',
  2 => 'يومين',
  >= 3 && <= 10 => '${arabicDigits(n)} أيام',
  _ => '${arabicDigits(n)} يوم',
};

/// "السبت ٦ فبراير"
String arabicDayMonth(DateTime d) => '${arabicWeekday(d)} ${arabicDigits(d.day)} ${_months[d.month - 1]}';

/// "٦ فبراير"
String arabicShortDate(DateTime d) => '${arabicDigits(d.day)} ${_months[d.month - 1]}';

/// "١٢٠ ج"
String egp(num amount) {
  final s = amount == amount.roundToDouble() ? amount.toInt().toString() : amount.toStringAsFixed(2);
  return '${arabicDigits(s)} ج';
}

/// "الخميس ١١:٣٠ م"
String arabicCutoff(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final period = d.hour < 12 ? 'ص' : 'م';
  final minutes = d.minute == 0 ? '' : ':${arabicDigits(d.minute.toString().padLeft(2, '0'))}';
  return '${arabicWeekday(d)} ${arabicDigits(h)}$minutes $period';
}
