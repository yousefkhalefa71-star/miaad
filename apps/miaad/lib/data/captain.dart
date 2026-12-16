/// Trips of the day as the captain and staff see them, and the staff students list.
library;

enum Attendance { unknown, present, absent }

enum TripPhase { planned, departed, arrived }

class Rider {
  const Rider({
    required this.bookingId,
    required this.studentId,
    required this.name,
    required this.phone,
    required this.stop,
    this.attendance = Attendance.unknown,
  });

  final String bookingId;
  final String studentId;
  final String name;

  /// E.164 without "+", as stored.
  final String phone;
  final String stop;
  final Attendance attendance;

  Rider mark(Attendance a) =>
      Rider(bookingId: bookingId, studentId: studentId, name: name, phone: phone, stop: stop, attendance: a);
}

/// One vehicle run: to campus from a start point, or back at a return time.
class Trip {
  const Trip({
    required this.id,
    required this.toCampus,
    required this.label,
    required this.departs,
    required this.phase,
    required this.riders,
    this.captainId,
  });

  final String id;
  final bool toCampus;

  /// The start point's name, or "رجوع ٤:٠٠ م".
  final String label;

  /// "HH:MM".
  final String departs;
  final TripPhase phase;

  /// In pickup order.
  final List<Rider> riders;
  final String? captainId;

  String? get captainName => riders.where((r) => r.studentId == captainId).firstOrNull?.name;
  int count(Attendance a) => riders.where((r) => r.attendance == a).length;

  Trip copyWith({TripPhase? phase, List<Rider>? riders, String? Function()? captainId}) => Trip(
    id: id,
    toCampus: toCampus,
    label: label,
    departs: departs,
    phase: phase ?? this.phase,
    riders: riders ?? this.riders,
    captainId: captainId == null ? this.captainId : captainId(),
  );
}

/// A trip the signed-in student rides today, for «العربية فين؟» and the captain banner.
class TodayTrip {
  const TodayTrip({
    required this.id,
    required this.toCampus,
    required this.departs,
    required this.phase,
    required this.isCaptain,
    this.departedAt,
    this.eta,
  });

  final String id;
  final bool toCampus;

  /// "HH:MM" from the timetable.
  final String departs;
  final TripPhase phase;
  final bool isCaptain;
  final DateTime? departedAt;

  /// About when a morning vehicle that left reaches the student's stop.
  final DateTime? eta;
}

class StudentRow {
  const StudentRow({
    required this.id,
    required this.name,
    required this.phone,
    required this.university,
    required this.active,
    required this.joined,
    required this.upcoming,
  });

  final String id;
  final String name;
  final String phone;
  final String university;
  final bool active;
  final DateTime joined;

  /// Booked days from today on.
  final int upcoming;

  StudentRow withActive(bool value) => StudentRow(
    id: id,
    name: name,
    phone: phone,
    university: university,
    active: value,
    joined: joined,
    upcoming: upcoming,
  );
}

const tripIssueKinds = ['العربية اتأخرت', 'عطل في العربية', 'مشكلة مع راكب', 'حاجة تانية'];
