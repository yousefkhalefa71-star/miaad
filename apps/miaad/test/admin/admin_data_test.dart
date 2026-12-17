import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_app/admin/data/admin_data.dart';
import 'package:miaad_app/admin/data/money.dart';

void main() {
  final now = DateTime(2027, 2, 3, 12); // Wednesday

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [clockProvider.overrideWithValue(() => now)]);
    addTearDown(c.dispose);
    return c;
  }

  group('prices', () {
    test('a future rule does not change today\'s price', () {
      final c = container();
      c.read(pricesProvider.notifier).add(pricePerDay: 135, lateSurcharge: 10, effectiveFrom: DateTime(2027, 2, 13));
      final rules = c.read(pricesProvider);
      expect(priceAt(rules, now)!.pricePerDay, 110);
      expect(priceAt(rules, DateTime(2027, 2, 13))!.pricePerDay, 135);
      expect(rules.length, 2, reason: 'history keeps every rule');
    });

    test('a rule cannot start in the past', () {
      final c = container();
      expect(
        () => c
            .read(pricesProvider.notifier)
            .add(pricePerDay: 130, lateSurcharge: 10, effectiveFrom: DateTime(2027, 2, 1)),
        throwsArgumentError,
      );
    });
  });

  group('morning seats', () {
    const shibin = Zone('المحطة ١', '08:00', ['شبين'], id: 'z1', isStart: true);
    const kafrShibin = Zone('المحطة ٢', '08:02', ['كفر شبين'], id: 'z2', isStart: true);
    const morour = Zone('المحطة ٣', '08:05', ['المرور'], id: 'z3');
    List<AdminBooking> at(Zone z, int n) => [
      for (var i = 0; i < n; i++)
        AdminBooking(studentName: 's', phone: '', date: DateTime(2027), zone: z, stop: '', returnTime: ReturnTime.main),
    ];
    FleetRow from(Zone z, int n) => (startZoneId: z.id, returnTime: null, kind: 'microbus', vehicles: n);
    const seats = {'microbus': 14};

    test('fitting the vans: later stops ride from the nearest start before them; the plan then seats everyone', () {
      final zones = [shibin, kafrShibin, morour];
      final riders = [...at(shibin, 10), ...at(kafrShibin, 3), ...at(morour, 12)];
      final rows = fleetForRiders(zones: zones, riders: riders, kind: 'microbus', seats: 14);
      expect(rows.where((r) => r.startZoneId != null).map((r) => (r.startZoneId, r.vehicles)), [('z1', 1), ('z2', 2)]);
      expect(rows.where((r) => r.returnTime == ReturnTime.main).single.vehicles, 2);
      expect(morningCheck(rows: rows, zones: zones, riders: riders, seatsByKind: seats).short, 0);
    });

    test('each later stop is split over the start points\' free seats, nearest first', () {
      const tabalin = Zone('المحطة ٤', '08:10', ['الطبالين'], id: 'z4');
      List<AdminBooking> atStop(Zone z, String stop, int n) => [
        for (var i = 0; i < n; i++)
          AdminBooking(
            studentName: 's',
            phone: '',
            date: DateTime(2027),
            zone: z,
            stop: stop,
            returnTime: ReturnTime.main,
          ),
      ];
      final w = morningPickups(
        rows: [from(shibin, 2), from(kafrShibin, 1)],
        zones: const [shibin, kafrShibin, morour, tabalin],
        riders: [
          ...atStop(shibin, 'شبين', 20),
          ...atStop(kafrShibin, 'كفر شبين', 10),
          ...atStop(morour, 'المرور', 6),
          ...atStop(tabalin, 'الطبالين', 9),
        ],
        seatsByKind: seats,
      );
      // Kafr Shibin (4 free) is the nearest start before both stops, then Shibin (8 free).
      expect(w.pickups['z2'], {'المرور': 4});
      expect(w.pickups['z1'], {'المرور': 2, 'الطبالين': 6});
      expect(w.unseated, {'الطبالين': 3});
    });

    test('free seats of the start points take the other points', () {
      final c = morningCheck(
        rows: [from(shibin, 2), from(kafrShibin, 1)],
        zones: const [shibin, kafrShibin, morour],
        riders: [...at(shibin, 20), ...at(kafrShibin, 10), ...at(morour, 12)],
        seatsByKind: seats,
      );
      expect(c.seats, 42);
      expect(c.freeForOthers, 8 + 4);
      expect(c.short, 0);
    });

    test('a start point without enough vehicles is short even if others have room', () {
      final c = morningCheck(
        rows: [from(shibin, 3), from(kafrShibin, 0)],
        zones: const [shibin, kafrShibin, morour],
        riders: [...at(shibin, 10), ...at(kafrShibin, 5), ...at(morour, 40)],
        seatsByKind: seats,
      );
      expect(c.short, 5 + (40 - 32));
    });
  });

  test('management moves a student between return times', () async {
    final c = container();
    final b = c.read(dayBookingsProvider).firstWhere((b) => b.returnTime == ReturnTime.main);
    await c.read(returnMovesProvider.notifier).move(b, ReturnTime.early);
    expect(c.read(weekBookingsProvider).firstWhere((x) => x.id == b.id).returnTime, ReturnTime.early);
  });

  group('manifest', () {
    test('groups riders by stop in route order with counts', () {
      final c = container();
      final day = c.read(selectedDayProvider);
      final zone = demoZones.first;
      final riders = c.read(weekBookingsProvider).where((b) => b.date == day && b.zone == zone).toList();
      final text = manifestText(zone: zone, day: day, riders: riders);

      expect(text, contains('كشف ${zone.name}'));
      final positions = [for (final s in zone.stops) text.indexOf(s)].where((i) => i >= 0).toList();
      expect(positions, orderedEquals([...positions]..sort()));
      expect(RegExp(r'— رجوع').allMatches(text).length, riders.length);
    });
  });
}
