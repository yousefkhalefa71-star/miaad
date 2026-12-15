/// Calendar rules of the booking week. The server is the source of truth for
/// cutoffs (it knows the route timezone); these helpers drive the UI.
library;

/// Operating days by default: Saturday → Thursday (Friday off).
const defaultOperatingWeekdays = <int>{
  DateTime.saturday,
  DateTime.sunday,
  DateTime.monday,
  DateTime.tuesday,
  DateTime.wednesday,
  DateTime.thursday,
};

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Midnight [days] calendar days after [d]. Adding a Duration instead lands on
/// 23:00 of the day before when Egypt's summer time ends (last Thursday of October).
DateTime _plusDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

/// The Saturday that starts the booking week containing [day].
DateTime weekStartOf(DateTime day) {
  // DateTime.weekday: Monday=1 … Saturday=6, Sunday=7.
  final daysSinceSaturday = (day.weekday - DateTime.saturday) % 7;
  return _plusDays(day, -daysSinceSaturday);
}

/// The operating days of the week that starts on [weekStart].
List<DateTime> operatingDays(DateTime weekStart, {Set<int> weekdays = defaultOperatingWeekdays}) {
  return [for (var i = 0; i < 7; i++) _plusDays(weekStart, i)]
      .where((d) => weekdays.contains(d.weekday))
      .toList(growable: false);
}

/// Local wall-clock cutoff for a week: [daysBefore] days before the Saturday
/// at [hour]:[minute] (default Thursday 23:30; same as routes.cutoff_time).
DateTime weeklyCutoff(DateTime weekStart, {int daysBefore = 2, int hour = 23, int minute = 30}) {
  final start = _dateOnly(weekStart);
  return DateTime(start.year, start.month, start.day - daysBefore, hour, minute);
}

/// Local wall-clock end of late booking for [serviceDate] (default 20:00 the
/// evening before).
DateTime lateCutoff(DateTime serviceDate, {int hour = 20, int minute = 0}) {
  final d = _dateOnly(serviceDate);
  return DateTime(d.year, d.month, d.day - 1, hour, minute);
}

/// The week a student should be booking right now: next week until the
/// cutoff passes, then the week after.
DateTime bookableWeek(DateTime now) {
  final next = _plusDays(weekStartOf(now), 7);
  return now.isBefore(weeklyCutoff(next)) ? next : _plusDays(next, 7);
}
