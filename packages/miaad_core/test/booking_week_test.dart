import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  // 6 February 2027 is a Saturday.
  final saturday = DateTime(2027, 2, 6);

  test('week starts on Saturday for every day of the week', () {
    for (var i = 0; i < 7; i++) {
      expect(weekStartOf(saturday.add(Duration(days: i))), saturday);
    }
    expect(weekStartOf(DateTime(2027, 2, 5)), DateTime(2027, 1, 30)); // Friday
  });

  test('six operating days, Friday off', () {
    final days = operatingDays(saturday);
    expect(days.length, 6);
    expect(days.any((d) => d.weekday == DateTime.friday), isFalse);
  });

  test('weekly cutoff is Thursday 23:30 before the week', () {
    expect(weeklyCutoff(saturday), DateTime(2027, 2, 4, 23, 30));
  });

  test('late booking closes at 20:00 the evening before', () {
    expect(lateCutoff(DateTime(2027, 2, 8)), DateTime(2027, 2, 7, 20));
  });

  test('bookable week flips after the Thursday cutoff', () {
    expect(bookableWeek(DateTime(2027, 2, 4, 23, 29)), saturday);
    expect(bookableWeek(DateTime(2027, 2, 4, 23, 30)), DateTime(2027, 2, 13));
  });
}
