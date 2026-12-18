import 'package:intl/intl.dart';

import 'reciprocal_models.dart';

/// The words the app uses for reciprocal play, kept apart from the widgets so
/// they can be tested.
abstract final class ReciprocalText {
  static final _n = NumberFormat.decimalPattern('en');

  /// "KSh 1,500".
  static String kes(int amount) => 'KSh ${_n.format(amount)}';

  static const _days = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];
  static const _day = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  /// "Wednesdays", "Saturdays and Sundays", "Mondays, Tuesdays and Fridays".
  static String weekdays(List<int> isoDays) {
    final names = [
      for (final d in [...isoDays]..sort())
        if (d >= 1 && d <= 7) _days[d - 1],
    ];
    if (names.isEmpty) return '';
    if (names.length == 1) return names.first;
    return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }

  static String weekday(DateTime d) => _day[d.weekday - 1];

  /// Whether a day is closed to reciprocal visitors.
  static bool isBlocked(DateTime day, List<int> blockedWeekdays) => blockedWeekdays.contains(day.weekday);

  static String _period(String? p) => p == 'year' ? 'this year' : 'this month';

  /// "2 visits left this month", "1 visit left this year", "No visits left
  /// this month"; null when there is no cap.
  static String? visitsLeft(ReciprocalEligibility e) {
    final left = e.visitsLeft;
    if (left == null) return null;
    if (left == 0) return 'No visits left ${_period(e.period)}';
    return '$left ${left == 1 ? 'visit' : 'visits'} left ${_period(e.period)}';
  }

  /// "2 visits a month", "6 a year", or null when there is no cap.
  static String? cap(ReciprocalTerms t) {
    final n = t.visitsPerPeriod;
    if (n == null) return null;
    return '$n ${n == 1 ? 'visit' : 'visits'} a ${t.period == 'year' ? 'year' : 'month'}';
  }

  /// The one line under a partner course in a list or on its page: the fee
  /// and visits left, or why the rate doesn't apply. Null when the course
  /// isn't a partner (no agreement, or the player has no club).
  static String? partnerLine(ReciprocalEligibility e) {
    if (!e.hasTerms) return null;
    final home = e.homeClubName ?? 'your club';
    switch (e.reason) {
      case ReciprocalReason.noAgreement:
      case ReciprocalReason.notMember:
        return null;
      case ReciprocalReason.notGoodStanding:
        return 'Partner of $home · Renew your membership to use it';
      case ReciprocalReason.typeNotEligible:
        return 'Partner of $home · Not open to your membership type';
      case ReciprocalReason.capReached:
        return 'Partner of $home · ${visitsLeft(e) ?? 'No visits left'}';
    }
    final fee = e.fee18 ?? e.feeKes;
    return [if (fee != null) 'Reciprocal ${kes(fee)}', ?visitsLeft(e)].join(' · ');
  }

  /// A full sentence for why a pass can't be issued for this day.
  static String reason(String? code, {String? host, String? home, DateTime? day, List<int> blockedWeekdays = const [], int? advanceDays}) {
    final at = host == null ? 'here' : 'at $host';
    final club = home ?? 'your club';
    return switch (code) {
      ReciprocalReason.noAgreement => '$club has no reciprocal agreement with ${host ?? 'this club'}.',
      ReciprocalReason.notMember => 'Reciprocal play is for members of a partner club.',
      ReciprocalReason.notGoodStanding => 'Your $club membership needs renewing before you can play $at at the reciprocal rate.',
      ReciprocalReason.typeNotEligible => 'The reciprocal rate $at isn’t open to your membership type.',
      ReciprocalReason.capReached => 'You’ve used your reciprocal visits $at for now. Visitor rates apply.',
      ReciprocalReason.blockedDay => '${host ?? 'This club'} doesn’t take reciprocal visitors ${blockedWeekdays.isNotEmpty ? 'on ${weekdays(blockedWeekdays)}' : day != null ? 'on ${weekday(day)}s' : 'that day'}.',
      ReciprocalReason.pastDate => 'That day has passed.',
      ReciprocalReason.tooFarAhead => 'You can book reciprocal play up to ${advanceDays ?? 14} days ahead.',
      ReciprocalReason.holesNotOffered => '${host ?? 'This club'} has no 9-hole reciprocal rate.',
      'booking_mismatch' => 'The booking is for a different day or club.',
      'booking_has_pass' => 'This booking already has a pass.',
      _ => 'Couldn’t issue the reciprocal pass. Visitor rates apply.',
    };
  }

  /// The note on a day the host turns reciprocal visitors away: the tee
  /// sheet still shows, for a booking at the visitor rate.
  static String visitorOnlyDay(String host, List<int> blockedWeekdays) =>
      '${reason(ReciprocalReason.blockedDay, host: host, blockedWeekdays: blockedWeekdays)} You can still book at the visitor rate.';

  /// Whether the host asks for a handicap certificate on this day.
  static bool certificateNeeded(String? rule, DateTime day) => rule == 'always' || (rule == 'weekends' && (day.weekday == DateTime.saturday || day.weekday == DateTime.sunday));

  /// The pass's state in a few words.
  static String status(ReciprocalPass p, {DateTime? now}) {
    final today = now ?? DateTime.now();
    if ((p.status == 'approved' || p.status == 'requested') && !p.isLive(today)) return 'Expired';
    return switch (p.status) {
      'requested' => 'Waiting for ${p.homeClubName ?? 'your club'}',
      'approved' => 'Ready',
      'declined' => 'Declined',
      'used' => 'Used',
      'expired' => 'Expired',
      'revoked' => 'Cancelled',
      _ => p.status,
    };
  }

  /// "3NM ETU": the code split in two so it reads aloud at the shop.
  static String code(String code) => code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;
}

String _norm(String n) => n.toLowerCase().replaceAll(RegExp(r'\b(golf|country|club|and|&|gc|cc)\b'), '').replaceAll(RegExp(r'[^a-z0-9 ]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The on-platform partner that plays [courseId] (or, failing an id match,
/// the course called [courseName]). Course ids differ between the server's
/// `Course` table and older local copies, so the name is the fallback.
ReciprocalPartner? partnerForCourse(List<ReciprocalPartner> partners, {String? courseId, String? courseName}) {
  final on = partners.where((p) => p.onPlatform && p.clubId != null);
  if (courseId != null && courseId.isNotEmpty) {
    final byId = on.where((p) => p.courseId == courseId).firstOrNull;
    if (byId != null) return byId;
  }
  if (courseName == null || courseName.trim().isEmpty) return null;
  final n = _norm(courseName);
  return on.where((p) => _norm(p.name) == n).firstOrNull;
}

/// Whether a booking at a partner should come with a reciprocal pass: only
/// when the golfer can use the rate and didn't choose the visitor rate.
bool issuesReciprocalPass(ReciprocalEligibility? e, {required bool asVisitor}) => !asVisitor && (e?.eligible ?? false);
