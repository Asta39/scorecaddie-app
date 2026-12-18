/// Reciprocal play: a member of one club plays a partner club at the
/// reciprocal rate under a bilateral agreement. The shapes here follow the
/// SQL functions in `supabase/migrations/20261219000000_reciprocal_play.sql`
/// (names fixed in `docs/reciprocal-play/contract.md`).
library;

int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');
double? _double(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v.toString());
List<int> _ints(Object? v) => [for (final x in (v as List?) ?? const []) ?_int(x)];

/// What a visiting member pays and may do at a host club.
class ReciprocalTerms {
  const ReciprocalTerms({
    this.id,
    required this.hostClubId,
    required this.fee18,
    this.fee9,
    this.visitsPerPeriod,
    this.period = 'month',
    this.eligibleTypes = const ['full'],
    this.blockedWeekdays = const [],
    this.certificateRequired = 'never',
    this.guestsAllowed = false,
    this.advanceDays = 14,
    this.homeApproval = 'auto',
  });

  final String? id;
  final String hostClubId;
  final int fee18;

  /// Null when the host doesn't offer 9 holes to reciprocal visitors.
  final int? fee9;

  /// Null means no cap.
  final int? visitsPerPeriod;

  /// month or year.
  final String period;
  final List<String> eligibleTypes;

  /// ISO weekdays, 1 = Monday … 7 = Sunday (the same numbering as [DateTime.weekday]).
  final List<int> blockedWeekdays;

  /// never, weekends or always.
  final String certificateRequired;
  final bool guestsAllowed;
  final int advanceDays;

  /// auto or manual, set by the home club.
  final String homeApproval;

  factory ReciprocalTerms.fromJson(Map<String, dynamic> j) => ReciprocalTerms(
    id: j['id']?.toString(),
    hostClubId: j['host_club_id']?.toString() ?? '',
    fee18: _int(j['fee_kes_18']) ?? 0,
    fee9: _int(j['fee_kes_9']),
    visitsPerPeriod: _int(j['visits_per_period']),
    period: j['period']?.toString() ?? 'month',
    eligibleTypes: [
      for (final t in (j['eligible_types'] as List?) ?? const ['full']) t.toString(),
    ],
    blockedWeekdays: _ints(j['blocked_weekdays']),
    certificateRequired: j['certificate_required']?.toString() ?? 'never',
    guestsAllowed: j['guests_allowed'] == true,
    advanceDays: _int(j['advance_days']) ?? 14,
    homeApproval: j['home_approval']?.toString() ?? 'auto',
  );
}

/// A partner of a club: on ScoreCaddie with terms, or only listed.
class ReciprocalPartner {
  const ReciprocalPartner({required this.name, this.onPlatform = true, this.agreementId, this.clubId, this.location, this.logoUrl, this.courseId, this.distanceKm, this.terms, this.notes});

  final String name;
  final bool onPlatform;
  final String? agreementId;
  final String? clubId;
  final String? location;
  final String? logoUrl;

  /// The partner's `Course` id (`clubs.course_id`), to match it to a course.
  final String? courseId;
  final double? distanceKm;

  /// What the club's members pay there.
  final ReciprocalTerms? terms;

  /// For off-platform partners, e.g. "Show your member card".
  final String? notes;

  factory ReciprocalPartner.fromJson(Map<String, dynamic> j) {
    final onPlatform = j['on_platform'] != false;
    final t = j['terms_as_visitor'];
    return ReciprocalPartner(
      name: j['name']?.toString() ?? 'Partner club',
      onPlatform: onPlatform,
      agreementId: j['agreement_id']?.toString(),
      clubId: j['club_id']?.toString(),
      location: j['location']?.toString(),
      logoUrl: j['logo_url']?.toString(),
      courseId: j['course_id']?.toString(),
      distanceKm: _double(j['distance_km']),
      terms: t is Map ? ReciprocalTerms.fromJson(Map<String, dynamic>.from(t)) : null,
      notes: j['notes']?.toString(),
    );
  }
}

/// Every reason `reciprocal_eligibility` gives when a member can't play at
/// the reciprocal rate.
abstract final class ReciprocalReason {
  static const noAgreement = 'no_agreement';
  static const notMember = 'not_member';
  static const notGoodStanding = 'not_good_standing';
  static const typeNotEligible = 'type_not_eligible';
  static const capReached = 'cap_reached';
  static const blockedDay = 'blocked_day';
  static const pastDate = 'past_date';
  static const tooFarAhead = 'too_far_ahead';
  static const holesNotOffered = 'holes_not_offered';

  static const all = [noAgreement, notMember, notGoodStanding, typeNotEligible, capReached, blockedDay, pastDate, tooFarAhead, holesNotOffered];

  /// Reasons that depend only on the day or holes picked: the member can
  /// still play here at the reciprocal rate, just not that way.
  static const dayOnly = {blockedDay, pastDate, tooFarAhead, holesNotOffered};
}

/// Whether the signed-in member may play a host club on a day at the
/// reciprocal rate. When an agreement exists the terms come back even if
/// not eligible, so the rate can be shown beside the reason.
class ReciprocalEligibility {
  const ReciprocalEligibility({
    required this.eligible,
    this.reason,
    this.feeKes,
    this.fee18,
    this.fee9,
    this.visitsUsed = 0,
    this.visitsCap,
    this.period,
    this.blockedWeekdays = const [],
    this.advanceDays,
    this.certificateRequired,
    this.guestsAllowed = false,
    this.homeApproval,
    this.homeClubId,
    this.homeClubName,
    this.termsId,
  });

  final bool eligible;
  final String? reason;
  final int? feeKes;
  final int? fee18;
  final int? fee9;
  final int visitsUsed;
  final int? visitsCap;
  final String? period;
  final List<int> blockedWeekdays;
  final int? advanceDays;
  final String? certificateRequired;
  final bool guestsAllowed;
  final String? homeApproval;
  final String? homeClubId;
  final String? homeClubName;
  final String? termsId;

  /// True when there is an agreement with terms (eligible or not).
  bool get hasTerms => termsId != null;

  /// Visits left this period; null when there is no cap.
  int? get visitsLeft => visitsCap == null ? null : (visitsCap! - visitsUsed).clamp(0, visitsCap!);

  factory ReciprocalEligibility.fromJson(Map<String, dynamic> j) => ReciprocalEligibility(
    eligible: j['eligible'] == true,
    reason: j['reason']?.toString(),
    feeKes: _int(j['fee_kes']),
    fee18: _int(j['fee_kes_18']),
    fee9: _int(j['fee_kes_9']),
    visitsUsed: _int(j['visits_used']) ?? 0,
    visitsCap: _int(j['visits_cap']),
    period: j['period']?.toString(),
    blockedWeekdays: _ints(j['blocked_weekdays']),
    advanceDays: _int(j['advance_days']),
    certificateRequired: j['certificate_required']?.toString(),
    guestsAllowed: j['guests_allowed'] == true,
    homeApproval: j['home_approval']?.toString(),
    homeClubId: j['home_club_id']?.toString(),
    homeClubName: j['home_club_name']?.toString(),
    termsId: j['terms_id']?.toString(),
  );
}

/// A pass for one round on one day at a partner club.
class ReciprocalPass {
  const ReciprocalPass({
    required this.id,
    required this.token,
    required this.code,
    required this.hostClubId,
    required this.homeClubId,
    required this.playDate,
    required this.status,
    this.holes = 18,
    this.feeKes = 0,
    this.bookingId,
    this.termsId,
    this.handicapIndex,
    this.handicapAsOf,
    this.decidedAt,
    this.createdAt,
    this.hostClubName,
    this.hostLogoUrl,
    this.hostCourseId,
    this.homeClubName,
    this.teeTime,
  });

  final String id;
  final String token;

  /// Six characters the shop can type when the QR won't scan.
  final String code;
  final String hostClubId;
  final String homeClubId;
  final DateTime playDate;

  /// requested, approved, declined, used, expired or revoked.
  final String status;
  final int holes;
  final int feeKes;
  final String? bookingId;
  final String? termsId;
  final double? handicapIndex;
  final DateTime? handicapAsOf;
  final DateTime? decidedAt;
  final DateTime? createdAt;
  final String? hostClubName;
  final String? hostLogoUrl;
  final String? hostCourseId;
  final String? homeClubName;

  /// "07:30" when the pass came with a booking.
  final String? teeTime;

  /// What the QR holds; the host's portal scans it.
  String get qrPayload => 'scorecaddie://pass/$token';

  bool get isPending => status == 'requested';
  bool get isApproved => status == 'approved';

  /// Still to be played: waiting or approved, today or later.
  bool isLive(DateTime now) => (status == 'requested' || status == 'approved') && !DateTime(playDate.year, playDate.month, playDate.day).isBefore(DateTime(now.year, now.month, now.day));

  ReciprocalPass copyWith({String? status, DateTime? decidedAt}) => ReciprocalPass(
    id: id,
    token: token,
    code: code,
    hostClubId: hostClubId,
    homeClubId: homeClubId,
    playDate: playDate,
    status: status ?? this.status,
    holes: holes,
    feeKes: feeKes,
    bookingId: bookingId,
    termsId: termsId,
    handicapIndex: handicapIndex,
    handicapAsOf: handicapAsOf,
    decidedAt: decidedAt ?? this.decidedAt,
    createdAt: createdAt,
    hostClubName: hostClubName,
    hostLogoUrl: hostLogoUrl,
    hostCourseId: hostCourseId,
    homeClubName: homeClubName,
    teeTime: teeTime,
  );

  factory ReciprocalPass.fromJson(Map<String, dynamic> j) {
    final tee = j['tee_time']?.toString();
    return ReciprocalPass(
      id: j['id'].toString(),
      token: j['token']?.toString() ?? '',
      code: j['code']?.toString() ?? '',
      hostClubId: j['host_club_id']?.toString() ?? '',
      homeClubId: j['home_club_id']?.toString() ?? '',
      playDate: _date(j['play_date']) ?? DateTime.now(),
      status: j['status']?.toString() ?? 'requested',
      holes: _int(j['holes']) ?? 18,
      feeKes: _int(j['fee_kes']) ?? 0,
      bookingId: j['booking_id']?.toString(),
      termsId: j['terms_id']?.toString(),
      handicapIndex: _double(j['handicap_index']),
      handicapAsOf: _date(j['handicap_as_of']),
      decidedAt: _date(j['decided_at']),
      createdAt: _date(j['created_at']),
      hostClubName: j['host_club_name']?.toString(),
      hostLogoUrl: j['host_logo_url']?.toString(),
      hostCourseId: j['host_course_id']?.toString(),
      homeClubName: j['home_club_name']?.toString(),
      teeTime: tee == null || tee.length < 5 ? tee : tee.substring(0, 5),
    );
  }
}

/// A refusal from the server, carrying the contract's code (`cap_reached`,
/// `booking_mismatch`, …).
class ReciprocalException implements Exception {
  const ReciprocalException(this.code);
  final String code;

  @override
  String toString() => 'ReciprocalException($code)';
}
