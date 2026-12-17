import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'reciprocal_models.dart';

/// Reciprocal play for the signed-in player: partner clubs, whether they can
/// play one on a day, and their passes.
abstract class ReciprocalRepository {
  /// Active partners of [clubId] (default: the player's home club), then the
  /// partners that aren't on ScoreCaddie.
  Future<List<ReciprocalPartner>> partners({String? clubId});

  Future<ReciprocalEligibility> eligibility(String hostClubId, DateTime date, {int holes = 18});

  /// Issues a pass, linked to [bookingId] when given. Throws
  /// [ReciprocalException] with the reason when the player isn't eligible.
  Future<ReciprocalPass> requestPass(String hostClubId, DateTime date, {int holes = 18, String? bookingId});

  /// The player's passes, latest play date first.
  Future<List<ReciprocalPass>> myPasses();

  /// Cancels a waiting or approved pass, so it no longer counts against the cap.
  Future<void> cancelPass(String passId);
}

String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Calls the contract's SQL functions.
class SupabaseReciprocalRepository implements ReciprocalRepository {
  SupabaseReciprocalRepository(this._client);
  final SupabaseClient _client;

  Future<T> _rpc<T>(String fn, Map<String, dynamic> params) async {
    try {
      return await _client.rpc(fn, params: params) as T;
    } on PostgrestException catch (e) {
      // Refusals are raised with the reason code as the whole message.
      throw ReciprocalException(e.message.trim());
    }
  }

  static List<Map<String, dynamic>> _list(Object? v) => [for (final x in (v as List?) ?? const []) Map<String, dynamic>.from(x as Map)];

  @override
  Future<List<ReciprocalPartner>> partners({String? clubId}) async {
    final res = await _rpc<Object?>('reciprocal_partners', {'p_club': ?clubId});
    return [for (final j in _list(res)) ReciprocalPartner.fromJson(j)];
  }

  @override
  Future<ReciprocalEligibility> eligibility(String hostClubId, DateTime date, {int holes = 18}) async {
    final res = await _rpc<Object?>('reciprocal_eligibility', {'p_host_club': hostClubId, 'p_date': _ymd(date), 'p_holes': holes});
    return ReciprocalEligibility.fromJson(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<ReciprocalPass> requestPass(String hostClubId, DateTime date, {int holes = 18, String? bookingId}) async {
    final res = await _rpc<Object?>('request_reciprocal_pass', {'p_host_club': hostClubId, 'p_date': _ymd(date), 'p_holes': holes, 'p_booking_id': bookingId});
    final pass = ReciprocalPass.fromJson(Map<String, dynamic>.from(res as Map));
    // The insert's row has no club names; read them back from the list.
    return (await myPasses()).where((p) => p.id == pass.id).firstOrNull ?? pass;
  }

  @override
  Future<List<ReciprocalPass>> myPasses() async {
    final res = await _rpc<Object?>('my_reciprocal_passes', {});
    return [for (final j in _list(res)) ReciprocalPass.fromJson(j)];
  }

  @override
  Future<void> cancelPass(String passId) => _rpc<Object?>('cancel_reciprocal_pass', {'p_pass': passId});
}

/// The rules of `reciprocal_eligibility`, for the demo repository. Checks run
/// in the SQL's order so the same reason wins.
ReciprocalEligibility evaluateEligibility({
  required ReciprocalTerms? terms,
  required bool isMember,
  required bool goodStanding,
  required String membershipType,
  required int visitsUsed,
  required DateTime date,
  required DateTime today,
  required int holes,
  String? homeClubId,
  String? homeClubName,
}) {
  final t = terms;
  String? reason;
  if (!isMember) {
    reason = ReciprocalReason.notMember;
  } else if (t == null) {
    reason = ReciprocalReason.noAgreement;
  } else {
    final day = DateTime(date.year, date.month, date.day);
    final now = DateTime(today.year, today.month, today.day);
    if (!goodStanding) {
      reason = ReciprocalReason.notGoodStanding;
    } else if (!t.eligibleTypes.contains(membershipType)) {
      reason = ReciprocalReason.typeNotEligible;
    } else if (t.visitsPerPeriod != null && visitsUsed >= t.visitsPerPeriod!) {
      reason = ReciprocalReason.capReached;
    } else if (t.blockedWeekdays.contains(day.weekday)) {
      reason = ReciprocalReason.blockedDay;
    } else if (day.isBefore(now)) {
      reason = ReciprocalReason.pastDate;
    } else if (day.isAfter(now.add(Duration(days: t.advanceDays)))) {
      reason = ReciprocalReason.tooFarAhead;
    } else if (holes == 9 && t.fee9 == null) {
      reason = ReciprocalReason.holesNotOffered;
    }
  }
  return ReciprocalEligibility(
    eligible: reason == null,
    reason: reason,
    feeKes: t == null ? null : (holes == 9 ? t.fee9 : t.fee18),
    fee18: t?.fee18,
    fee9: t?.fee9,
    visitsUsed: t == null ? 0 : visitsUsed,
    visitsCap: t?.visitsPerPeriod,
    period: t?.period,
    blockedWeekdays: t?.blockedWeekdays ?? const [],
    advanceDays: t?.advanceDays,
    certificateRequired: t?.certificateRequired,
    guestsAllowed: t?.guestsAllowed ?? false,
    homeApproval: t?.homeApproval,
    homeClubId: isMember ? homeClubId : null,
    homeClubName: isMember ? homeClubName : null,
    termsId: t?.id,
  );
}

/// Whether two days fall in the same cap period.
bool samePeriod(String period, DateTime a, DateTime b) => period == 'year' ? a.year == b.year : a.year == b.year && a.month == b.month;

/// Reciprocal play on the phone for DEMO_MODE builds: the demo story from
/// the contract, kept in memory. Nothing reaches the server.
///
/// Karen Country Club (the demo player's home) ↔ Sigona: active, KSh 1,500
/// (18) / KSh 900 (9), 2 visits a month, Wednesdays blocked, certificate on
/// weekends, approved automatically. Karen ↔ Muthaiga: active, KSh 2,500,
/// 2 a month, no 9-hole rate, Karen approves each pass. Limuru → Karen is
/// only proposed, so players don't see it. Arusha Gymkhana is listed but
/// not on ScoreCaddie.
class DemoReciprocalRepository implements ReciprocalRepository {
  DemoReciprocalRepository({required this.homeClubId, required this.homeClubName, this.membershipType = 'full', this.goodStanding = true, DateTime Function()? now, Random? random})
    : _now = now ?? DateTime.now,
      _random = random ?? Random.secure() {
    _seedHistory();
  }

  final String homeClubId;
  final String homeClubName;
  String membershipType;
  bool goodStanding;

  /// The player's current index, snapshotted onto each new pass.
  double? handicapIndex;

  final DateTime Function() _now;
  final Random _random;

  static const sigonaId = '0de30c1b-4a2e-4c7d-9b1e-5c1ab0000002';
  static const muthaigaId = '0de30c1b-4a2e-4c7d-9b1e-5c1ab0000003';
  static const limuruId = '0de30c1b-4a2e-4c7d-9b1e-5c1ab0000004';

  late final List<ReciprocalPartner> _partners = [
    ReciprocalPartner(
      name: 'Muthaiga Golf Club',
      agreementId: 'demo-agreement-muthaiga',
      clubId: muthaigaId,
      location: 'Muthaiga, Nairobi',
      courseId: 'muthaiga-gc',
      distanceKm: 17.9,
      terms: const ReciprocalTerms(id: 'demo-terms-muthaiga', hostClubId: muthaigaId, fee18: 2500, visitsPerPeriod: 2, homeApproval: 'manual'),
    ),
    ReciprocalPartner(
      name: 'Sigona Golf Club',
      agreementId: 'demo-agreement-sigona',
      clubId: sigonaId,
      location: 'Kikuyu',
      courseId: 'sigona-gc',
      distanceKm: 15.0,
      terms: const ReciprocalTerms(id: 'demo-terms-sigona', hostClubId: sigonaId, fee18: 1500, fee9: 900, visitsPerPeriod: 2, blockedWeekdays: [DateTime.wednesday], certificateRequired: 'weekends'),
    ),
    const ReciprocalPartner(name: 'Arusha Gymkhana', onPlatform: false, location: 'Arusha, Tanzania', notes: 'Show your member card at the office'),
  ];

  final List<ReciprocalPass> _passes = [];

  /// Last month's round at Sigona, so the passes list isn't empty.
  void _seedHistory() {
    final now = _now();
    var day = DateTime(now.year, now.month - 1, 1);
    while (day.weekday != DateTime.saturday) {
      day = day.add(const Duration(days: 1));
    }
    _passes.add(
      ReciprocalPass(
        id: 'demo-pass-history',
        token: _token(),
        code: _code(),
        hostClubId: sigonaId,
        homeClubId: homeClubId,
        playDate: day,
        status: 'used',
        feeKes: 1500,
        termsId: 'demo-terms-sigona',
        handicapIndex: 12.9,
        handicapAsOf: day.subtract(const Duration(days: 3)),
        decidedAt: day.subtract(const Duration(days: 3)),
        createdAt: day.subtract(const Duration(days: 3)),
        hostClubName: 'Sigona Golf Club',
        hostCourseId: 'sigona-gc',
        homeClubName: homeClubName,
        teeTime: '08:10',
      ),
    );
  }

  String _token() => List.generate(64, (_) => _random.nextInt(16).toRadixString(16)).join();

  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  String _code() {
    while (true) {
      final c = List.generate(6, (_) => _alphabet[_random.nextInt(_alphabet.length)]).join();
      if (!_passes.any((p) => p.code == c)) return c;
    }
  }

  ReciprocalPartner? _partner(String clubId) => _partners.where((p) => p.clubId == clubId).firstOrNull;

  int _used(String hostClubId, ReciprocalTerms t, DateTime day) =>
      _passes.where((p) => p.hostClubId == hostClubId && ['requested', 'approved', 'used'].contains(p.status) && samePeriod(t.period, p.playDate, day)).length;

  @override
  Future<List<ReciprocalPartner>> partners({String? clubId}) async {
    if (clubId != null && clubId != homeClubId) return const [];
    return [..._partners.where((p) => p.onPlatform), ..._partners.where((p) => !p.onPlatform)];
  }

  @override
  Future<ReciprocalEligibility> eligibility(String hostClubId, DateTime date, {int holes = 18}) async {
    final terms = _partner(hostClubId)?.terms;
    return evaluateEligibility(
      terms: terms,
      isMember: true,
      goodStanding: goodStanding,
      membershipType: membershipType,
      visitsUsed: terms == null ? 0 : _used(hostClubId, terms, date),
      date: date,
      today: _now(),
      holes: holes,
      homeClubId: homeClubId,
      homeClubName: homeClubName,
    );
  }

  @override
  Future<ReciprocalPass> requestPass(String hostClubId, DateTime date, {int holes = 18, String? bookingId, String? teeTime}) async {
    if (holes != 9 && holes != 18) throw const ReciprocalException(ReciprocalReason.holesNotOffered);
    final e = await eligibility(hostClubId, date, holes: holes);
    if (!e.eligible) throw ReciprocalException(e.reason ?? 'not_allowed');
    if (bookingId != null && _passes.any((p) => p.bookingId == bookingId)) throw const ReciprocalException('booking_has_pass');
    final partner = _partner(hostClubId)!;
    final auto = partner.terms!.homeApproval == 'auto';
    final now = _now();
    final pass = ReciprocalPass(
      id: 'demo-pass-${now.microsecondsSinceEpoch}',
      token: _token(),
      code: _code(),
      hostClubId: hostClubId,
      homeClubId: homeClubId,
      playDate: DateTime(date.year, date.month, date.day),
      status: auto ? 'approved' : 'requested',
      holes: holes,
      feeKes: e.feeKes ?? 0,
      bookingId: bookingId,
      termsId: partner.terms!.id,
      handicapIndex: handicapIndex,
      handicapAsOf: now,
      decidedAt: auto ? now : null,
      createdAt: now,
      hostClubName: partner.name,
      hostLogoUrl: partner.logoUrl,
      hostCourseId: partner.courseId,
      homeClubName: homeClubName,
      teeTime: teeTime,
    );
    _passes.add(pass);
    return pass;
  }

  /// The home club's decision on a waiting pass (the portal's side, for tests).
  void decide(String passId, {required bool approve}) {
    final i = _passes.indexWhere((p) => p.id == passId && p.status == 'requested');
    if (i < 0) throw const ReciprocalException('not_requested');
    _passes[i] = _passes[i].copyWith(status: approve ? 'approved' : 'declined', decidedAt: _now());
  }

  @override
  Future<void> cancelPass(String passId) async {
    final i = _passes.indexWhere((p) => p.id == passId);
    if (i < 0) throw const ReciprocalException('not_allowed');
    if (_passes[i].status != 'requested' && _passes[i].status != 'approved') throw const ReciprocalException('not_cancellable');
    _passes[i] = _passes[i].copyWith(status: 'revoked', decidedAt: _now());
  }

  @override
  Future<List<ReciprocalPass>> myPasses() async => [..._passes]
    ..sort((a, b) {
      final d = b.playDate.compareTo(a.playDate);
      return d != 0 ? d : (b.createdAt ?? b.playDate).compareTo(a.createdAt ?? a.playDate);
    });
}
