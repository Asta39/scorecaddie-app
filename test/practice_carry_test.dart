import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/providers/stats_providers.dart';

void main() {
  test('the practice share card carry leaves misses out, like the yardage book', () {
    // Two good drives at 240 and 236; a topped one went 120.
    final carry = averageCarry([('GOOD', 240.0), ('GREAT', 236.0), ('MISS', 120.0)]);
    expect(carry, 238);
  });

  test('balls with no distance are not counted as zero', () {
    expect(averageCarry([('GOOD', 150.0), ('OKAY', null), ('GOOD', 0.0)]), 150);
  });

  test('no carry at all when every ball missed', () {
    expect(averageCarry([('MISS', 200.0)]), 0);
  });
}
