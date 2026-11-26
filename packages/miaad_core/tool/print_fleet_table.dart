// Prints the cheapest vehicle mix for 1..60 students with the working rates.
// Run: dart run tool/print_fleet_table.dart
import 'package:miaad_core/src/fleet_planner.dart';

void main() {
  const options = [
    VehicleOption(id: 'mb', name: 'ميكروباص', seats: 14, dailyRate: 1000),
    VehicleOption(id: 'hr', name: 'سقف عالي', seats: 15, dailyRate: 1100),
    VehicleOption(id: 'bus', name: 'أتوبيس', seats: 28, dailyRate: 1800),
  ];
  final planner = FleetPlanner(options);
  String? last;
  int? from;
  void flush(int to) {
    if (last != null) print('$from-$to\t$last');
  }

  for (var n = 1; n <= 60; n++) {
    final p = planner.cheapestFor(n);
    final key = '${p.vehicles.entries.map((e) => '${e.value}x${e.key.id}').join('+')}\t${p.cost}';
    if (key != last) {
      flush(n - 1);
      last = key;
      from = n;
    }
  }
  flush(60);
}
