import 'package:flutter_test/flutter_test.dart';
import 'package:score_caddie/core/clubs/club_course.dart';

void main() {
  group('looksLikeClubsId', () {
    test('a clubs uuid', () {
      expect(looksLikeClubsId('0de30c1b-4a2e-4c7d-9b1e-5c1ab0000001'), isTrue);
      expect(looksLikeClubsId('0DE30C1B-4A2E-4C7D-9B1E-5C1AB0000001'), isTrue);
    });

    test('a Course id or anything else', () {
      expect(looksLikeClubsId('karen-cc'), isFalse);
      expect(looksLikeClubsId('clx2k9w0b0000qz8e1h2j3k4l'), isFalse);
      expect(looksLikeClubsId(''), isFalse);
      expect(looksLikeClubsId('0de30c1b4a2e4c7d9b1e5c1ab0000001'), isFalse);
    });
  });
}
