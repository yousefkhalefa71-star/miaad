import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  // Working figures from docs/business-model.md.
  const microbus = VehicleOption(id: 'mb', name: 'ميكروباص', seats: 14, dailyRate: 1000);
  const highRoof = VehicleOption(id: 'hr', name: 'سقف عالي', seats: 15, dailyRate: 1100);
  const bus = VehicleOption(id: 'bus', name: 'أتوبيس', seats: 28, dailyRate: 1800);
  final planner = FleetPlanner([microbus, highRoof, bus]);

  Map<String, int> plan(int n) => {for (final e in planner.cheapestFor(n).vehicles.entries) e.key.id: e.value};

  test('no students needs no vehicle', () {
    expect(planner.cheapestFor(0).isEmpty, isTrue);
  });

  test('matches the cheapest-mix table in the business model', () {
    expect(plan(1), {'mb': 1});
    expect(plan(14), {'mb': 1});
    expect(plan(15), {'hr': 1});
    expect(plan(16), {'bus': 1});
    expect(plan(28), {'bus': 1});
    expect(plan(29), {'mb': 1, 'hr': 1}); // 2100
    expect(plan(30), {'hr': 2}); // 2200
    expect(plan(31), {'bus': 1, 'mb': 1}); // 2800
    expect(plan(42), {'bus': 1, 'mb': 1});
    expect(plan(43), {'bus': 1, 'hr': 1}); // 2900
    expect(plan(44), {'mb': 1, 'hr': 2}); // 3200
    expect(plan(45), {'hr': 3}); // 3300
    expect(plan(46), {'bus': 2}); // 3600
    expect(plan(56), {'bus': 2});
  });

  test('plan always seats everyone', () {
    for (var n = 1; n <= 120; n++) {
      expect(planner.cheapestFor(n).seats, greaterThanOrEqualTo(n), reason: 'n=$n');
    }
  });

  test('cost of 300 students with buses available', () {
    expect(planner.cheapestFor(300).cost, lessThanOrEqualTo(11 * 1800));
  });
}
