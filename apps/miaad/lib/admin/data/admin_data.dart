import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart' show clockProvider;

/// Demo data for the admin panel until Supabase is connected.

// One clock for the whole app (students and staff), overridable in tests.
export '../../data/providers.dart' show clockProvider;

// ---------------------------------------------------------------------------
// Prices: insert-only history with effective dates
// ---------------------------------------------------------------------------

class PriceRule {
  const PriceRule({
    required this.pricePerDay,
    required this.lateSurcharge,
    required this.effectiveFrom,
    required this.createdAt,
    required this.createdBy,
    this.note = '',
  });

  final num pricePerDay;
  final num lateSurcharge;
  final DateTime effectiveFrom;
  final DateTime createdAt;
  final String createdBy;
  final String note;
}

class PricesNotifier extends Notifier<List<PriceRule>> {
  @override
  List<PriceRule> build() {
    final now = ref.read(clockProvider)();
    return [
      PriceRule(
        pricePerDay: 120,
        lateSurcharge: 10,
        effectiveFrom: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 30)),
        createdAt: now.subtract(const Duration(days: 31)),
        createdBy: 'المالك',
        note: 'رقم عمل مبدئي',
      ),
    ];
  }

  /// Adds a rule. Effective date can't be in the past: changing the past would
  /// rewrite prices students already agreed to.
  void add({required num pricePerDay, required num lateSurcharge, required DateTime effectiveFrom, String note = ''}) {
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    if (pricePerDay <= 0) throw ArgumentError('price_must_be_positive');
    if (lateSurcharge < 0) throw ArgumentError('surcharge_must_not_be_negative');
    if (effectiveFrom.isBefore(today)) throw ArgumentError('effective_date_in_past');
    state = [
      ...state,
      PriceRule(
        pricePerDay: pricePerDay,
        lateSurcharge: lateSurcharge,
        effectiveFrom: effectiveFrom,
        createdAt: now,
        createdBy: 'المالك',
        note: note,
      ),
    ];
  }
}

final pricesProvider = NotifierProvider<PricesNotifier, List<PriceRule>>(PricesNotifier.new);

/// The rule in force at [at]: newest effectiveFrom that is not after [at].
PriceRule? priceAt(List<PriceRule> rules, DateTime at) {
  PriceRule? best;
  for (final r in rules) {
    if (r.effectiveFrom.isAfter(at)) continue;
    if (best == null || r.effectiveFrom.isAfter(best.effectiveFrom)) best = r;
  }
  return best;
}

// ---------------------------------------------------------------------------
// Network and bookings for the coming week
// ---------------------------------------------------------------------------

class Zone {
  const Zone(this.name, this.departure, this.stops);
  final String name;
  final String departure;
  final List<String> stops;
}

const demoZones = [
  Zone('منطقة ١', '06:45', ['الموقف الرئيسي', 'المدرسة الثانوية', 'المستشفى']),
  Zone('منطقة ٢', '06:50', ['المزلقان', 'الجامع الكبير', 'السوق']),
  Zone('منطقة ٣', '07:00', ['الكوبري', 'الوحدة الصحية', 'المدخل']),
  Zone('منطقة ٤', '06:40', ['البنزينة', 'المعهد', 'الترعة']),
];

enum ReturnTime {
  early('٢:٣٠'),
  main('٤:٠٠');

  const ReturnTime(this.label);
  final String label;
}

class AdminBooking {
  const AdminBooking({
    required this.studentName,
    required this.phone,
    required this.date,
    required this.zone,
    required this.stop,
    required this.returnTime,
    this.method = PaymentMethod.instapay,
    this.price = 120,
  });

  final String studentName;
  final String phone;
  final DateTime date;
  final Zone zone;
  final String stop;
  final ReturnTime returnTime;
  final PaymentMethod method;

  /// Price snapshot taken when the booking was made.
  final num price;
}

const _firstNames = ['أحمد', 'محمد', 'مريم', 'يوسف', 'سارة', 'عمر', 'نور', 'خالد', 'هبة', 'مصطفى', 'آية', 'كريم'];
const _lastNames = ['علي', 'حسن', 'محمود', 'إبراهيم', 'السيد', 'عبد الله', 'منصور', 'فؤاد'];

/// Paid bookings for the week, generated deterministically.
final weekBookingsProvider = Provider<List<AdminBooking>>((ref) {
  final week = bookableWeek(ref.watch(clockProvider)());
  final random = Random(42);
  const baseByZone = [44, 29, 8, 61];
  final bookings = <AdminBooking>[];
  for (final day in operatingDays(week)) {
    for (var z = 0; z < demoZones.length; z++) {
      final zone = demoZones[z];
      final n = max(0, baseByZone[z] + random.nextInt(9) - 4);
      for (var i = 0; i < n; i++) {
        bookings.add(
          AdminBooking(
            studentName:
                '${_firstNames[random.nextInt(_firstNames.length)]} ${_lastNames[random.nextInt(_lastNames.length)]}',
            phone: '+2010${(10000000 + random.nextInt(89999999))}',
            date: day,
            zone: zone,
            stop: zone.stops[random.nextInt(zone.stops.length)],
            returnTime: random.nextInt(10) < 3 ? ReturnTime.early : ReturnTime.main,
            method: switch (random.nextInt(10)) {
              < 5 => PaymentMethod.instapay,
              < 8 => PaymentMethod.wallet,
              _ => PaymentMethod.cash,
            },
          ),
        );
      }
    }
  }
  return bookings;
});

class SelectedDayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => operatingDays(bookableWeek(ref.watch(clockProvider)())).first;

  void select(DateTime day) => state = day;
}

final selectedDayProvider = NotifierProvider<SelectedDayNotifier, DateTime>(SelectedDayNotifier.new);

final dayBookingsProvider = Provider<List<AdminBooking>>((ref) {
  final day = ref.watch(selectedDayProvider);
  return ref.watch(weekBookingsProvider).where((b) => b.date == day).toList();
});

/// Working vehicle rates (owner-only in the real app).
const vehicleOptions = [
  VehicleOption(id: 'microbus', name: 'ميكروباص', seats: 14, dailyRate: 1000),
  VehicleOption(id: 'high_roof', name: 'سقف عالي', seats: 15, dailyRate: 1100),
  VehicleOption(id: 'bus', name: 'أتوبيس', seats: 28, dailyRate: 1800),
];

/// The 2:30 return runs only with full vehicles: whole microbuses leave,
/// the rest wait for 4:00.
({int vehicles, int leaving, int waiting}) earlyReturnPlan(int earlyStudents, {int seats = 14}) {
  final vehicles = earlyStudents ~/ seats;
  return (vehicles: vehicles, leaving: vehicles * seats, waiting: earlyStudents - vehicles * seats);
}

/// Plain-text manifest a staff member pastes into WhatsApp for the driver.
String manifestText({required Zone zone, required DateTime day, required List<AdminBooking> riders}) {
  final buffer = StringBuffer()
    ..writeln('ميعاد — كشف ${zone.name}')
    ..writeln('${arabicDayMonth(day)} · تحرك ${arabicDigits(zone.departure)}')
    ..writeln('عدد الركاب: ${arabicDigits(riders.length)}')
    ..writeln();
  for (final stop in zone.stops) {
    final atStop = riders.where((r) => r.stop == stop).toList();
    if (atStop.isEmpty) continue;
    buffer.writeln('📍 $stop (${arabicDigits(atStop.length)})');
    for (final (i, r) in atStop.indexed) {
      buffer.writeln(
        '${arabicDigits(i + 1)}. ${r.studentName} — ${displayEgyptianMobile(r.phone)} — رجوع ${r.returnTime.label}',
      );
    }
    buffer.writeln();
  }
  return buffer.toString().trimRight();
}
