import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:score_caddie/core/reciprocal/reciprocal_display.dart';
import 'package:score_caddie/core/reciprocal/reciprocal_models.dart';
import 'package:score_caddie/core/reciprocal/reciprocal_repository.dart';
import 'package:score_caddie/widgets/reciprocal_pass.dart';

/// Friday 18 December 2026, mid-morning in Nairobi.
final _friday = DateTime(2026, 12, 18, 9, 30);
final _monday = DateTime(2026, 12, 21);
final _tuesday = DateTime(2026, 12, 22);
final _wednesday = DateTime(2026, 12, 23);

const _karen = '0de30c1b-4a2e-4c7d-9b1e-5c1ab0000001';
const _sigona = DemoReciprocalRepository.sigonaId;
const _muthaiga = DemoReciprocalRepository.muthaigaId;

DemoReciprocalRepository _repo({DateTime? now}) =>
    DemoReciprocalRepository(homeClubId: _karen, homeClubName: 'Karen Country Club', now: () => now ?? _friday, random: Random(7))..handicapIndex = 12.4;

Future<String?> _reason(ReciprocalRepository r, String host, DateTime day, {int holes = 18}) async => (await r.eligibility(host, day, holes: holes)).reason;

void main() {
  group('demo repository: the contract’s demo story', () {
    test('Karen’s partners: Muthaiga and Sigona on ScoreCaddie, Arusha listed, Limuru only proposed', () async {
      final partners = await _repo().partners();
      expect([for (final p in partners) p.name], ['Muthaiga Golf Club', 'Sigona Golf Club', 'Arusha Gymkhana']);
      expect(partners.last.onPlatform, isFalse);
      final sigona = partners[1].terms!;
      expect((sigona.fee18, sigona.fee9, sigona.visitsPerPeriod, sigona.certificateRequired, sigona.homeApproval), (1500, 900, 2, 'weekends', 'auto'));
      expect(sigona.blockedWeekdays, [DateTime.wednesday]);
      final muthaiga = partners[0].terms!;
      expect((muthaiga.fee18, muthaiga.fee9, muthaiga.visitsPerPeriod, muthaiga.homeApproval), (2500, null, 2, 'manual'));
      expect(await _repo().partners(clubId: DemoReciprocalRepository.limuruId), isEmpty);
    });

    test('Sigona on Monday: KSh 1,500, 2 of 2 visits left', () async {
      final e = await _repo().eligibility(_sigona, _monday);
      expect(e.eligible, isTrue);
      expect(e.feeKes, 1500);
      expect(e.visitsLeft, 2);
      expect(e.homeClubName, 'Karen Country Club');
      expect((await _repo().eligibility(_sigona, _monday, holes: 9)).feeKes, 900);
    });

    test('every refusal the player can hit', () async {
      final r = _repo();
      expect(await _reason(r, _sigona, _wednesday), ReciprocalReason.blockedDay);
      expect(await _reason(r, _sigona, DateTime(2026, 12, 17)), ReciprocalReason.pastDate);
      expect(await _reason(r, _sigona, DateTime(2027, 1, 5)), ReciprocalReason.tooFarAhead);
      expect(await _reason(r, _muthaiga, _monday, holes: 9), ReciprocalReason.holesNotOffered);
      expect(await _reason(r, DemoReciprocalRepository.limuruId, _monday), ReciprocalReason.noAgreement);
      r.goodStanding = false;
      expect(await _reason(r, _sigona, _monday), ReciprocalReason.notGoodStanding);
      r
        ..goodStanding = true
        ..membershipType = 'social';
      expect(await _reason(r, _sigona, _monday), ReciprocalReason.typeNotEligible);
    });

    test('Sigona approves at once; the cap stops a third pass; cancelling frees a visit', () async {
      final r = _repo();
      final first = await r.requestPass(_sigona, _friday, bookingId: 'b1', teeTime: '09:10');
      expect(first.status, 'approved');
      expect(first.feeKes, 1500);
      expect(first.handicapIndex, 12.4);
      expect(first.handicapAsOf, _friday);
      expect(first.teeTime, '09:10');
      expect(first.qrPayload, 'scorecaddie://pass/${first.token}');
      expect(first.token, hasLength(64));
      expect(first.code, matches(RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$')));

      await r.requestPass(_sigona, _monday, holes: 9);
      expect((await r.eligibility(_sigona, _tuesday)).reason, ReciprocalReason.capReached);
      expect(() => r.requestPass(_sigona, _tuesday), throwsA(isA<ReciprocalException>().having((e) => e.code, 'code', ReciprocalReason.capReached)));

      await r.cancelPass(first.id);
      expect((await r.eligibility(_sigona, _tuesday)).visitsLeft, 1);
      expect(() => r.cancelPass(first.id), throwsA(isA<ReciprocalException>().having((e) => e.code, 'code', 'not_cancellable')));
    });

    test('last month’s used pass doesn’t count against this month', () async {
      final passes = await _repo().myPasses();
      expect(passes.single.status, 'used');
      expect(passes.single.playDate.month, 11);
      expect((await _repo().eligibility(_sigona, _monday)).visitsUsed, 0);
    });

    test('Muthaiga waits for Karen, then Karen approves', () async {
      final r = _repo();
      final pass = await r.requestPass(_muthaiga, _monday, bookingId: 'b2');
      expect(pass.status, 'requested');
      expect(pass.isPending, isTrue);
      expect(ReciprocalText.status(pass, now: _friday), 'Waiting for Karen Country Club');
      r.decide(pass.id, approve: true);
      expect((await r.myPasses()).firstWhere((p) => p.id == pass.id).status, 'approved');
      expect(() => r.decide(pass.id, approve: false), throwsA(isA<ReciprocalException>()));
    });

    test('a booking holds one pass', () async {
      final r = _repo();
      await r.requestPass(_sigona, _monday, bookingId: 'b3');
      expect(() => r.requestPass(_sigona, _friday, bookingId: 'b3'), throwsA(isA<ReciprocalException>().having((e) => e.code, 'code', 'booking_has_pass')));
    });

    test('passes list newest play date first', () async {
      final r = _repo();
      await r.requestPass(_sigona, _friday);
      await r.requestPass(_muthaiga, _tuesday);
      expect([for (final p in await r.myPasses()) p.playDate.day], [22, 18, isNot(18)]);
    });
  });

  group('eligibility rules', () {
    test('no membership at all is not_member', () {
      final e = evaluateEligibility(terms: null, isMember: false, goodStanding: false, membershipType: 'full', visitsUsed: 0, date: _monday, today: _friday, holes: 18);
      expect((e.eligible, e.reason, e.hasTerms, ReciprocalText.partnerLine(e)), (false, ReciprocalReason.notMember, false, null));
    });

    test('a yearly cap counts the whole year', () {
      expect(samePeriod('year', DateTime(2026, 1, 3), DateTime(2026, 12, 30)), isTrue);
      expect(samePeriod('month', DateTime(2026, 11, 30), DateTime(2026, 12, 1)), isFalse);
    });

    test('the cap is checked before the weekday, as on the server', () {
      const t = ReciprocalTerms(hostClubId: 'h', fee18: 1500, visitsPerPeriod: 2, blockedWeekdays: [3]);
      final e = evaluateEligibility(terms: t, isMember: true, goodStanding: true, membershipType: 'full', visitsUsed: 2, date: _wednesday, today: _friday, holes: 18);
      expect(e.reason, ReciprocalReason.capReached);
    });
  });

  group('parsing the server’s JSON', () {
    test('reciprocal_eligibility', () {
      final e = ReciprocalEligibility.fromJson({
        'eligible': false,
        'reason': 'blocked_day',
        'fee_kes': 1500,
        'fee_kes_18': 1500,
        'fee_kes_9': 900,
        'visits_used': 1,
        'visits_cap': 2,
        'period': 'month',
        'blocked_weekdays': [3],
        'advance_days': 14,
        'certificate_required': 'weekends',
        'guests_allowed': false,
        'home_approval': 'auto',
        'home_club_id': _karen,
        'home_club_name': 'Karen Country Club',
        'terms_id': 't1',
      });
      expect((e.visitsLeft, e.hasTerms), (1, true));
      expect(e.blockedWeekdays, [3]);
      expect(ReciprocalText.partnerLine(e), 'Reciprocal KSh 1,500 · 1 visit left this month');
    });

    test('my_reciprocal_passes row', () {
      final p = ReciprocalPass.fromJson({
        'id': 'p1',
        'token': 'a' * 64,
        'code': '3NMETU',
        'player_id': 'u1',
        'home_club_id': _karen,
        'host_club_id': _sigona,
        'booking_id': 'b1',
        'play_date': '2026-12-21',
        'holes': 18,
        'fee_kes': 1500,
        'status': 'approved',
        'handicap_index': 12.4,
        'handicap_as_of': '2026-12-18T06:30:00+00:00',
        'host_club_name': 'Sigona Golf Club',
        'home_club_name': 'Karen Country Club',
        'tee_time': '07:30:00',
        'qr_payload': 'scorecaddie://pass/${'a' * 64}',
      });
      expect((p.teeTime, p.playDate, p.handicapIndex, p.isApproved), ('07:30', DateTime(2026, 12, 21), 12.4, true));
      expect(p.qrPayload, 'scorecaddie://pass/${'a' * 64}');
    });

    test('reciprocal_partners rows', () {
      final on = ReciprocalPartner.fromJson({
        'on_platform': true,
        'club_id': _sigona,
        'name': 'Sigona Golf Club',
        'course_id': 'sigona-gc',
        'distance_km': 15.0,
        'terms_as_visitor': {'host_club_id': _sigona, 'fee_kes_18': 1500, 'fee_kes_9': null, 'visits_per_period': 2, 'period': 'month', 'blocked_weekdays': [3], 'eligible_types': ['full']},
      });
      final off = ReciprocalPartner.fromJson({'on_platform': false, 'name': 'Arusha Gymkhana', 'location': 'Arusha, Tanzania', 'club_id': null});
      expect((on.terms!.fee18, on.terms!.fee9, on.distanceKm, off.onPlatform, off.clubId), (1500, null, 15.0, false, null));
      expect(partnerForCourse([on, off], courseId: 'sigona-gc')?.name, 'Sigona Golf Club');
      expect(partnerForCourse([on, off], courseId: 'cuid-123', courseName: 'Sigona Golf Club')?.name, 'Sigona Golf Club');
      expect(partnerForCourse([on, off], courseName: 'Sigona'), isNotNull);
      expect(partnerForCourse([on, off], courseName: 'Arusha Gymkhana'), isNull, reason: 'off-platform partners can’t be booked');
      expect(partnerForCourse([on, off], courseName: 'Karen Country Club'), isNull);
    });
  });

  group('what the app says', () {
    ReciprocalEligibility e(String? reason, {int used = 0, int? cap = 2}) =>
        ReciprocalEligibility(eligible: reason == null, reason: reason, feeKes: 1500, fee18: 1500, visitsUsed: used, visitsCap: cap, period: 'month', homeClubName: 'Karen Country Club', termsId: 't1', blockedWeekdays: const [3]);

    test('money and weekdays', () {
      expect(ReciprocalText.kes(1500), 'KSh 1,500');
      expect(ReciprocalText.kes(900), 'KSh 900');
      expect(ReciprocalText.weekdays([3]), 'Wednesdays');
      expect(ReciprocalText.weekdays([7, 6]), 'Saturdays and Sundays');
      expect(ReciprocalText.weekdays([1, 2, 5]), 'Mondays, Tuesdays and Fridays');
      expect(ReciprocalText.isBlocked(_wednesday, [3]), isTrue);
      expect(ReciprocalText.isBlocked(_monday, [3]), isFalse);
      expect(ReciprocalText.code('3NMETU'), '3NM ETU');
    });

    test('the partner line: fee and visits left, or the one-line reason', () {
      expect(ReciprocalText.partnerLine(e(null)), 'Reciprocal KSh 1,500 · 2 visits left this month');
      expect(ReciprocalText.partnerLine(e(null, used: 1)), 'Reciprocal KSh 1,500 · 1 visit left this month');
      expect(ReciprocalText.partnerLine(e(null, cap: null)), 'Reciprocal KSh 1,500');
      // A refusal about the day alone still shows the rate.
      for (final r in ReciprocalReason.dayOnly) {
        expect(ReciprocalText.partnerLine(e(r)), 'Reciprocal KSh 1,500 · 2 visits left this month', reason: r);
      }
      expect(ReciprocalText.partnerLine(e(ReciprocalReason.capReached, used: 2)), 'Partner of Karen Country Club · No visits left this month');
      expect(ReciprocalText.partnerLine(e(ReciprocalReason.notGoodStanding)), 'Partner of Karen Country Club · Renew your membership to use it');
      expect(ReciprocalText.partnerLine(e(ReciprocalReason.typeNotEligible)), 'Partner of Karen Country Club · Not open to your membership type');
      expect(ReciprocalText.partnerLine(e(ReciprocalReason.noAgreement)), isNull);
      expect(ReciprocalText.partnerLine(e(ReciprocalReason.notMember)), isNull);
    });

    test('every reason code has its own sentence', () {
      final said = {for (final r in ReciprocalReason.all) r: ReciprocalText.reason(r, host: 'Sigona Golf Club', home: 'Karen Country Club', blockedWeekdays: const [3])};
      expect(said.values.toSet(), hasLength(ReciprocalReason.all.length));
      expect(said[ReciprocalReason.blockedDay], 'Sigona Golf Club doesn’t take reciprocal visitors on Wednesdays.');
      expect(said.values.every((s) => s.endsWith('.')), isTrue);
    });

    test('a blocked day reads as a sentence even when the server leaves out the days', () {
      expect(ReciprocalText.reason(ReciprocalReason.blockedDay, host: 'Sigona Golf Club'), 'Sigona Golf Club doesn’t take reciprocal visitors that day.');
      expect(ReciprocalText.reason(ReciprocalReason.blockedDay, host: 'Sigona Golf Club', day: _wednesday), 'Sigona Golf Club doesn’t take reciprocal visitors on Wednesdays.');
    });

    test('a day without reciprocal visitors can still be booked at the visitor rate', () {
      expect(
        ReciprocalText.visitorOnlyDay('Sigona Golf Club', const [3]),
        'Sigona Golf Club doesn’t take reciprocal visitors on Wednesdays. You can still book at the visitor rate.',
      );
    });

    test('a pass comes with the booking only when the golfer can and wants to use the rate', () {
      expect(issuesReciprocalPass(e(null), asVisitor: false), isTrue);
      expect(issuesReciprocalPass(e(null), asVisitor: true), isFalse, reason: 'chose the visitor rate');
      expect(issuesReciprocalPass(e(ReciprocalReason.blockedDay), asVisitor: false), isFalse, reason: 'blocked day books as a visitor');
      expect(issuesReciprocalPass(e(ReciprocalReason.capReached, used: 2), asVisitor: false), isFalse);
      expect(issuesReciprocalPass(null, asVisitor: false), isFalse, reason: 'not a partner, or not checked yet');
    });

    test('certificate and pass status', () {
      expect(ReciprocalText.certificateNeeded('weekends', DateTime(2026, 12, 19)), isTrue);
      expect(ReciprocalText.certificateNeeded('weekends', _monday), isFalse);
      expect(ReciprocalText.certificateNeeded('always', _monday), isTrue);
      final p = ReciprocalPass(id: 'p', token: 't', code: 'ABCDEF', hostClubId: _sigona, homeClubId: _karen, playDate: _monday, status: 'approved');
      expect(ReciprocalText.status(p, now: _friday), 'Ready');
      expect(ReciprocalText.status(p, now: DateTime(2026, 12, 22)), 'Expired');
      expect(ReciprocalText.status(p.copyWith(status: 'used'), now: DateTime(2026, 12, 22)), 'Used');
    });
  });

  group('the pass card', () {
    ReciprocalPass pass(String status) => ReciprocalPass(
          id: 'p1',
          token: 'f' * 64,
          code: '3NMETU',
          hostClubId: _sigona,
          homeClubId: _karen,
          playDate: _monday,
          status: status,
          feeKes: 1500,
          handicapIndex: 12.4,
          handicapAsOf: _friday,
          hostClubName: 'Sigona Golf Club',
          homeClubName: 'Karen Country Club',
          teeTime: '07:30',
        );

    Future<void> show(WidgetTester tester, ReciprocalPass p) => tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: ReciprocalPassCard(pass: p, playerName: 'Wanjiru Kamau', membershipLabel: 'Full member', certificateRule: 'weekends', now: _friday))),
        ));

    testWidgets('approved: QR of the pass link, the code, host, day, fee and index with its date', (tester) async {
      await show(tester, pass('approved'));
      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(qr, isNotNull);
      expect(find.text('3NM ETU'), findsOneWidget);
      expect(find.text('Sigona Golf Club'), findsOneWidget);
      expect(find.text('Mon 21 Dec · 07:30'), findsOneWidget);
      expect(find.text('KSh 1,500'), findsOneWidget);
      expect(find.text('12.4'), findsOneWidget);
      expect(find.text('As of 18 Dec'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
    });

    testWidgets('waiting: no QR yet, says who it waits for', (tester) async {
      await show(tester, pass('requested'));
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('3NM ETU'), findsNothing);
      expect(find.text('Waiting for Karen Country Club'), findsOneWidget);
      expect(find.text('Needs approval'), findsOneWidget);
    });
  });
}
