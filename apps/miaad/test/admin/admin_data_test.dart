import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_app/admin/data/admin_data.dart';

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

  group('return at 2:30', () {
    test('only full vehicles leave early; the rest wait for 4:00', () {
      expect(earlyReturnPlan(13), (vehicles: 0, leaving: 0, waiting: 13));
      expect(earlyReturnPlan(14), (vehicles: 1, leaving: 14, waiting: 0));
      expect(earlyReturnPlan(31), (vehicles: 2, leaving: 28, waiting: 3));
    });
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
