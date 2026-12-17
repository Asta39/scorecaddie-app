import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/demo/demo_club.dart';
import 'package:score_caddie/core/demo/demo_coaching.dart';

void main() {
  test('golfers see the demo coach as the coach sees themself', () {
    // The coach's page said "Booked 120 times", the golfer's view of the same
    // coach said 114, with other specialities and another place to meet.
    final seen = DemoClub.pros.firstWhere((p) => p.name == DemoCoachingService.coachName);
    final own = DemoCoachingService.provider('demo-pro-amani');
    expect(seen.totalBookings, own.totalBookings);
    expect(seen.specializationsJson, own.specializationsJson);
    expect(seen.coachingLocation, own.coachingLocation);
    expect(seen.bio, own.bio);
    expect(seen.price, own.price);
    expect(seen.experience, own.experience);
    expect(seen.role, 'COACH');
  });
}
