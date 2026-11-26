/// Picks the cheapest mix of vehicles that seats a given number of students.
///
/// The operator charges per vehicle per day, so for each zone the question is
/// "which combination of vehicle types covers N students for the least money?".
/// This is a small unbounded knapsack: minimise cost subject to seats >= N.
library;

class VehicleOption {
  const VehicleOption({required this.id, required this.name, required this.seats, required this.dailyRate})
    : assert(seats > 0),
      assert(dailyRate > 0);

  final String id;
  final String name;
  final int seats;

  /// Daily rate in EGP.
  final num dailyRate;
}

class FleetPlan {
  const FleetPlan(this.vehicles);

  /// Vehicle option id → how many of that vehicle to order.
  final Map<VehicleOption, int> vehicles;

  int get seats => vehicles.entries.fold(0, (sum, e) => sum + e.key.seats * e.value);

  num get cost => vehicles.entries.fold(0, (sum, e) => sum + e.key.dailyRate * e.value);

  int get vehicleCount => vehicles.values.fold(0, (sum, n) => sum + n);

  bool get isEmpty => vehicleCount == 0;

  static const empty = FleetPlan({});
}

class FleetPlanner {
  FleetPlanner(List<VehicleOption> options) : options = List.unmodifiable(options) {
    if (options.isEmpty) {
      throw ArgumentError.value(options, 'options', 'at least one vehicle type');
    }
  }

  final List<VehicleOption> options;

  /// Cheapest plan with at least [students] seats. Ties go to fewer vehicles.
  FleetPlan cheapestFor(int students) {
    if (students < 0) throw ArgumentError.value(students, 'students');
    if (students == 0) return FleetPlan.empty;

    final maxSeats = options.map((o) => o.seats).reduce((a, b) => a > b ? a : b);
    // Seats needed can overshoot by less than the biggest vehicle.
    final limit = students + maxSeats;
    final cost = List<num?>.filled(limit + 1, null);
    final count = List<int>.filled(limit + 1, 0);
    final pick = List<int>.filled(limit + 1, -1);
    cost[0] = 0;

    for (var s = 1; s <= limit; s++) {
      for (var i = 0; i < options.length; i++) {
        final o = options[i];
        if (o.seats > s) continue;
        final prev = cost[s - o.seats];
        if (prev == null) continue;
        final c = prev + o.dailyRate;
        final n = count[s - o.seats] + 1;
        final best = cost[s];
        if (best == null || c < best || (c == best && n < count[s])) {
          cost[s] = c;
          count[s] = n;
          pick[s] = i;
        }
      }
    }

    // Best exact seat total that is >= students.
    var bestSeats = -1;
    for (var s = students; s <= limit; s++) {
      final c = cost[s];
      if (c == null) continue;
      if (bestSeats == -1 || c < cost[bestSeats]! || (c == cost[bestSeats]! && count[s] < count[bestSeats])) {
        bestSeats = s;
      }
    }

    final result = <VehicleOption, int>{};
    for (var s = bestSeats; s > 0; s -= options[pick[s]].seats) {
      final o = options[pick[s]];
      result[o] = (result[o] ?? 0) + 1;
    }
    return FleetPlan(result);
  }
}
