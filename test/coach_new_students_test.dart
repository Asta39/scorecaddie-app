import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/screens/provider/coach_dashboard_screen.dart';

Map<String, dynamic> _enrol(String player, DateTime at) => {'player_id': player, 'enrolled_at': at.toIso8601String()};

void main() {
  final now = DateTime(2026, 12, 17, 9, 41);

  test('the students figure counts new students in 30 days, not bookings', () {
    final rows = [
      // Brian booked three sessions this month: one new student, not three.
      _enrol('brian', now.subtract(const Duration(days: 2))),
      _enrol('brian', now.subtract(const Duration(days: 5))),
      _enrol('brian', now.subtract(const Duration(days: 9))),
      // Achieng is new this month too.
      _enrol('achieng', now.subtract(const Duration(days: 12))),
      // Kevin has been a student since September; a new booking doesn't make him new.
      _enrol('kevin', now.subtract(const Duration(days: 90))),
      _enrol('kevin', now.subtract(const Duration(days: 3))),
    ];
    expect(newStudentsSince(rows, now.subtract(const Duration(days: 30))), 2);
  });

  test('never more new students than students', () {
    final rows = [
      for (var i = 0; i < 19; i++) _enrol('p${i % 12}', now.subtract(Duration(days: i))),
    ];
    final students = {for (final r in rows) r['player_id']}.length;
    expect(newStudentsSince(rows, now.subtract(const Duration(days: 30))), lessThanOrEqualTo(students));
  });
}
