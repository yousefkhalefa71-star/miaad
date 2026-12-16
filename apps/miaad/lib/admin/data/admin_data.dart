import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart' show clockProvider, repositoryProvider, returnSlotsProvider;
import '../../data/supabase_repository.dart';
import 'money.dart' show isLiveProvider, liveWeekProvider, livePriceRulesProvider, liveVehiclesProvider;

/// Admin data: read from Supabase when it is connected, generated demo data otherwise.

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
    if (ref.watch(isLiveProvider)) return ref.watch(livePriceRulesProvider).value ?? const [];
    final now = ref.read(clockProvider)();
    return [
      PriceRule(
        pricePerDay: 110,
        lateSurcharge: 10,
        effectiveFrom: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 30)),
        createdAt: now.subtract(const Duration(days: 31)),
        createdBy: 'المالك',
        note: 'السعر الحالي',
      ),
    ];
  }

  /// Adds a rule. Effective date can't be in the past: changing the past would
  /// rewrite prices students already agreed to.
  /// Checks run before anything is saved, so they throw right away; the Supabase save is awaited.
  Future<void> add({
    required num pricePerDay,
    required num lateSurcharge,
    required DateTime effectiveFrom,
    String note = '',
  }) {
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    if (pricePerDay <= 0) throw ArgumentError('price_must_be_positive');
    if (lateSurcharge < 0) throw ArgumentError('surcharge_must_not_be_negative');
    if (effectiveFrom.isBefore(today)) throw ArgumentError('effective_date_in_past');
    if (ref.read(isLiveProvider)) {
      final repo = ref.read(repositoryProvider) as SupabaseBookingRepository;
      return repo
          .staffAddPriceRule(
            pricePerDay: pricePerDay,
            lateSurcharge: lateSurcharge,
            effectiveFrom: effectiveFrom,
            note: note,
          )
          .then((_) => ref.invalidate(livePriceRulesProvider));
    }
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
    return Future.value();
  }
}

final pricesProvider = NotifierProvider<PricesNotifier, List<PriceRule>>(PricesNotifier.new);

/// What the operator charges per vehicle per day, by type. Insert-only history (owner only).
typedef VehicleRate = ({String kind, String name, num dailyRate, DateTime effectiveFrom});

/// Vehicle types the operator can send (kind, name, seats).
typedef VehicleType = ({String kind, String name, int seats});

const demoVehicleTypes = <VehicleType>[
  (kind: 'microbus', name: 'ميكروباص', seats: 14),
  (kind: 'high_roof', name: 'سقف عالي', seats: 14),
  (kind: 'bus', name: 'أتوبيس', seats: 28),
];

final vehicleTypesProvider = FutureProvider<List<VehicleType>>(
  (ref) async => ref.watch(isLiveProvider)
      ? (ref.read(repositoryProvider) as SupabaseBookingRepository).staffVehicleTypes()
      : demoVehicleTypes,
);

final _liveVehicleRatesProvider = FutureProvider<List<VehicleRate>>(
  (ref) => (ref.read(repositoryProvider) as SupabaseBookingRepository).staffVehicleRates(),
);

class VehicleRatesNotifier extends Notifier<List<VehicleRate>> {
  @override
  List<VehicleRate> build() {
    if (ref.watch(isLiveProvider)) return ref.watch(_liveVehicleRatesProvider).value ?? const [];
    final now = ref.read(clockProvider)();
    return [(kind: 'microbus', name: 'ميكروباص', dailyRate: 1300, effectiveFrom: DateTime(now.year, now.month, 1))];
  }

  /// Same rules as prices: positive, and never back-dated.
  Future<void> add({required VehicleType type, required num dailyRate, required DateTime effectiveFrom}) async {
    final now = ref.read(clockProvider)();
    if (dailyRate <= 0) throw ArgumentError('price_must_be_positive');
    if (effectiveFrom.isBefore(DateTime(now.year, now.month, now.day))) throw ArgumentError('effective_date_in_past');
    if (ref.read(isLiveProvider)) {
      await (ref.read(repositoryProvider) as SupabaseBookingRepository).staffAddVehicleRate(
        kind: type.kind,
        dailyRate: dailyRate,
        effectiveFrom: effectiveFrom,
      );
      ref
        ..invalidate(_liveVehicleRatesProvider)
        ..invalidate(liveVehiclesProvider);
      return;
    }
    state = [...state, (kind: type.kind, name: type.name, dailyRate: dailyRate, effectiveFrom: effectiveFrom)];
  }
}

final vehicleRatesProvider = NotifierProvider<VehicleRatesNotifier, List<VehicleRate>>(VehicleRatesNotifier.new);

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
  const Zone(this.name, this.departure, this.stops, {this.id = '', this.isStart = false});
  final String id;
  final String name;
  final String departure;
  final List<String> stops;

  /// Vehicles leave from here (e.g. Shibin); later points fill their free seats.
  final bool isStart;
}

const demoZones = [
  Zone('المحطة ١', '08:00', ['شبين القناطر — بجوار المحكمة'], id: 'z1', isStart: true),
  Zone('المحطة ٢', '08:05', ['المرور'], id: 'z2'),
  Zone('المحطة ٣', '08:10', ['الطبالين'], id: 'z3'),
  Zone('المحطة ٤', '08:20', ['كفر الشوبك'], id: 'z4'),
];

enum ReturnTime {
  early('٢:٣٠'),
  main('٤:٠٠');

  const ReturnTime(this.label);
  final String label;
}

class AdminBooking {
  const AdminBooking({
    this.id = '',
    required this.studentName,
    required this.phone,
    required this.date,
    required this.zone,
    required this.stop,
    required this.returnTime,
    this.method = PaymentMethod.instapay,
    this.price = 110,
  });

  /// The day's booking id (what management moves between return times).
  final String id;
  final String studentName;
  final String phone;
  final DateTime date;
  final Zone zone;
  final String stop;
  final ReturnTime returnTime;
  final PaymentMethod method;

  /// Price snapshot taken when the booking was made.
  final num price;

  AdminBooking withReturn(ReturnTime t) => AdminBooking(
    id: id,
    studentName: studentName,
    phone: phone,
    date: date,
    zone: zone,
    stop: stop,
    returnTime: t,
    method: method,
    price: price,
  );
}

const _firstNames = ['أحمد', 'محمد', 'مريم', 'يوسف', 'سارة', 'عمر', 'نور', 'خالد', 'هبة', 'مصطفى', 'آية', 'كريم'];
const _lastNames = ['علي', 'حسن', 'محمود', 'إبراهيم', 'السيد', 'عبد الله', 'منصور', 'فؤاد'];

/// Paid bookings for the week: from Supabase, or generated deterministically for the demo.
final weekBookingsProvider = Provider<List<AdminBooking>>((ref) {
  if (ref.watch(isLiveProvider)) return ref.watch(liveWeekProvider).value?.bookings ?? const [];
  final week = bookableWeek(ref.watch(clockProvider)());
  final random = Random(42);
  const baseByZone = [44, 29, 8, 61];
  final bookings = <AdminBooking>[];
  final moves = ref.watch(returnMovesProvider);
  for (final day in operatingDays(week)) {
    for (var z = 0; z < demoZones.length; z++) {
      final zone = demoZones[z];
      final n = max(0, baseByZone[z] + random.nextInt(9) - 4);
      for (var i = 0; i < n; i++) {
        final id = 'b${bookings.length}';
        final early = random.nextInt(10) < 3;
        bookings.add(
          AdminBooking(
            id: id,
            studentName:
                '${_firstNames[random.nextInt(_firstNames.length)]} ${_lastNames[random.nextInt(_lastNames.length)]}',
            phone: '+2010${(10000000 + random.nextInt(89999999))}',
            date: day,
            zone: zone,
            stop: zone.stops[random.nextInt(zone.stops.length)],
            returnTime: moves[id] ?? (early ? ReturnTime.early : ReturnTime.main),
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

/// The agreed vehicle (demo; the live list comes from Supabase).
const demoVehicleOptions = [VehicleOption(id: 'microbus', name: 'ميكروباص', seats: 14, dailyRate: 1300)];

/// Management moves a student between return times (2:30 ↔ 4:00).
/// With Supabase it's an RPC; the demo keeps the moves here.
class ReturnMovesNotifier extends Notifier<Map<String, ReturnTime>> {
  @override
  Map<String, ReturnTime> build() => const {};

  Future<void> move(AdminBooking b, ReturnTime to) async {
    if (!ref.read(isLiveProvider)) {
      state = {...state, b.id: to};
      return;
    }
    final slots = await ref.read(returnSlotsProvider.future);
    final slot = slots.firstWhere((s) => s.isMain == (to == ReturnTime.main));
    await (ref.read(repositoryProvider) as SupabaseBookingRepository).staffSetReturnSlot(b.id, slot.id);
    ref.invalidate(liveWeekProvider);
  }
}

final returnMovesProvider = NotifierProvider<ReturnMovesNotifier, Map<String, ReturnTime>>(ReturnMovesNotifier.new);

/// Plain-text manifest a staff member pastes into WhatsApp for the driver.
String manifestText({required Zone zone, required DateTime day, required List<AdminBooking> riders}) {
  final buffer = StringBuffer()
    ..writeln('ميعاد — كشف ${zone.name}')
    ..writeln('${arabicDayMonth(day)} · التحرك ${arabicDigits(zone.departure)}')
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
