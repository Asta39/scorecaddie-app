import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/cloud/sync_service.dart';

void main() {
  final now = DateTime(2026, 12, 15, 12);
  const every = SyncService.kguPullInterval;

  test('pulls on first run', () {
    expect(SyncService.kguPullDue(null, now), isTrue);
  });

  test('skips while the last pull is fresh', () {
    expect(SyncService.kguPullDue(now.subtract(const Duration(minutes: 1)), now), isFalse);
    expect(SyncService.kguPullDue(now.subtract(every - const Duration(seconds: 1)), now), isFalse);
  });

  test('pulls once the interval has passed', () {
    expect(SyncService.kguPullDue(now.subtract(every), now), isTrue);
    expect(SyncService.kguPullDue(now.subtract(const Duration(days: 3)), now), isTrue);
  });

  test('a timestamp from the future does not block refreshes', () {
    expect(SyncService.kguPullDue(now.add(const Duration(days: 1)), now), isTrue);
  });
}
