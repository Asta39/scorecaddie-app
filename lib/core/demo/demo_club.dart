import 'dart:convert';

import '../database/database.dart' as db;
import '../database/demo_seed.dart' show demoJoinedAt;
import '../models/competition.dart';
import '../models/notification_model.dart';
import '../services/leaderboard_service.dart';
import '../providers/club_feed_provider.dart';
import '../providers/restaurant_provider.dart';

/// A whole club for DEMO_MODE builds: membership, members, news, events,
/// results and reactions. It lives on the device only and never reaches the
/// server; the providers return it in place of their Supabase queries when
/// `AppConfig.demoMode` is on.
class DemoClub {
  DemoClub._();

  static const id = '0de30c1b-4a2e-4c7d-9b1e-5c1ab0000001';
  static const name = 'Karen Country Club';
  static const location = 'Karen, Nairobi';

  /// Stands in for the signed-in player wherever demo data names "you".
  static const me = '__me__';

  static final UserClubMembership membership = UserClubMembership(
    id: 'demo-membership',
    clubId: id,
    status: 'active',
    isHomeClub: true,
    clubName: name,
    membershipNumber: 'KCC 2417',
    renewalDate: DateTime(DateTime.now().year + 1, 3, 31),
    membershipType: 'full',
    joinedAt: DateTime(2024, 3, 4),
  );

  static const Map<String, dynamic> club = {'id': id, 'name': name, 'location': location};

  // ── Members ─────────────────────────────────────────────────────────────

  static const _people = <(String, double, bool)>[
    ('Kevin Kiprop', 16.2, true),
    ('Achieng Otieno', 12.4, true),
    ('Brian Mwangi', 22.1, true),
    ('Wanjiru Kamau', 23.0, false),
    ('Faith Wanjiku', 17.3, true),
    ('Kevin Ochieng', 9.8, true),
    ('Grace Njeri', 14.5, true),
    ('Samuel Kariuki', 6.2, true),
    ('Mercy Atieno', 28.0, false),
    ('Peter Mutua', 11.1, true),
    ('Joyce Chebet', 19.4, true),
    ('James Odhiambo', 4.3, true),
    ('Esther Wambui', 25.6, false),
    ('David Kipchoge', 13.0, true),
    ('Lucy Nyambura', 20.7, true),
    ('Michael Omondi', 8.5, true),
    ('Ann Muthoni', 31.2, false),
    ('Joseph Kimani', 15.9, true),
    ('Caroline Akinyi', 18.2, true),
    ('Paul Njoroge', 2.1, true),
  ];

  static String _pid(int i) => 'demo-m${i + 1}';

  static final List<ClubMember> members = [
    for (final (i, p) in _people.indexed)
      ClubMember(
        id: 'demo-pcm-${i + 1}',
        playerId: _pid(i),
        name: p.$1,
        status: 'active',
        handicap: p.$2,
        privacyLevel: p.$3 ? 'Public' : 'Private',
      ),
  ];

  /// Demo members who are already your friends: Brian, Kevin, Faith and Achieng.
  static final Set<String> friendIds = {_pid(2), _pid(0), _pid(4), _pid(1)};

  /// Your demo friends' figures: handicap, then their last round
  /// (course, gross, days ago) and how it moved their index.
  static final Map<String, ({double hi, String course, int score, int daysAgo, double change})> friendRounds = {
    _pid(2): (hi: 22.1, course: 'Muthaiga Golf Club', score: 94, daysAgo: 2, change: -0.3),
    _pid(0): (hi: 16.2, course: name, score: 88, daysAgo: 3, change: -0.5),
    _pid(4): (hi: 17.3, course: 'Royal Nairobi Golf Club', score: 91, daysAgo: 4, change: 0.2),
    _pid(1): (hi: 12.4, course: name, score: 85, daysAgo: 9, change: 0),
    _pid(6): (hi: 14.5, course: name, score: 87, daysAgo: 5, change: -0.2),
  };

  /// Whether [id] is one of the demo club's members.
  static bool isMember(String id) => _people.indexed.any((e) => _pid(e.$1) == id);

  /// A demo member's public profile, shaped like the server's UserPublic row.
  static Map<String, dynamic>? profile(String id) {
    for (final (i, p) in _people.indexed) {
      if (_pid(i) == id) return {'uid': id, 'name': p.$1, 'avatarUrl': null, 'handicapIndex': friendRounds[id]?.hi ?? p.$2, 'homeClub': name, 'isPublic': p.$3};
    }
    return null;
  }

  /// A demo member's rounds, newest first: about four months of golf that
  /// ends on the last round [friendRounds] gives for them.
  static List<({DateTime at, String course, int score, int par, int holes, double hi})> history(String id) {
    final i = [for (var k = 0; k < _people.length; k++) _pid(k)].indexOf(id);
    if (i < 0) return const [];
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day, 7, 40);
    final last = friendRounds[id];
    final hiNow = last?.hi ?? _people[i].$2;
    final count = 10 + (i * 7) % 7;
    // Index a few months ago: most were a little higher, some lower.
    final hiStart = hiNow + const [1.4, 0.9, -0.6, 2.1, 0.4, 1.1, -0.3][i % 7];
    const courses = [name, name, 'Muthaiga Golf Club', name, 'Royal Nairobi Golf Club', name, 'Sigona Golf Club', name, 'Limuru Country Club', 'Windsor Golf Hotel & Country Club'];
    const jitter = [3, -1, 5, 1, 7, 0, 4, -2, 6, 2, 8, 1, 3, 5, -1, 4];
    // How each golfer tends to play against their handicap, so the boards spread out.
    final form = const [1, -2, 4, 2, 6, -1, 3, 5, 0, 7, 2, -3, 4, 1, 6, 3, 0, 5, 2, 8][i % 20];
    final out = <({DateTime at, String course, int score, int par, int holes, double hi})>[];
    var daysAgo = last?.daysAgo ?? 1 + (i * 3) % 9;
    for (var k = 0; k < count; k++) {
      // k = 0 is the newest round.
      final f = count == 1 ? 1.0 : 1 - k / (count - 1);
      final hi = k == 0 ? hiNow : (k == 1 && last != null ? hiNow - last.change : hiStart + (hiNow - hiStart) * f + (jitter[(k + i) % jitter.length] - 3) * .05);
      final course = k == 0 && last != null ? last.course : courses[(k + i) % courses.length];
      final score = k == 0 && last != null ? last.score : (72 + hi + form + jitter[(k * 3 + i) % jitter.length] - 1).round();
      out.add((at: day.subtract(Duration(days: daysAgo)), course: course, score: score, par: 72, holes: 18, hi: double.parse(hi.toStringAsFixed(1))));
      daysAgo += 5 + (k * 5 + i) % 7;
    }
    return out;
  }

  /// Your friends as the device stores them, made in the weeks after you
  /// joined (a friend's page says when you became friends).
  static List<db.Friend> friends({DateTime? now}) => [
        for (final i in [2, 0, 4, 1])
          db.Friend(id: -(i + 1), userId: me, friendId: _pid(i), friendName: _people[i].$1, isCoach: false, isStudent: false, addedAt: demoJoinedAt(now ?? DateTime.now()).add(Duration(days: 4 + i * 9))),
      ];

  /// A request waiting for you, from Grace.
  static List<Map<String, dynamic>> requests() => [
        {'id': 'demo-req-1', 'from': _pid(6), 'fromName': _people[6].$1, 'fromAvatar': null},
      ];

  /// Player id → name, for "who reacted".
  static final Map<String, String> names = {for (final m in members) m.playerId: m.name};

  // ── News ────────────────────────────────────────────────────────────────

  static List<ClubPost> posts() {
    final n = DateTime.now();
    return [
      ClubPost(
        id: 'demo-post-1',
        title: 'Holes 10 to 12 are closed until Friday',
        content: 'We’re hollow-tining the greens. The back nine plays as a six-hole loop from the 13th tee. Thank you for your patience while the greens recover.',
        postType: 'announcement',
        imageUrl: 'assets/images/club-feed-greens.webp',
        createdAt: n.subtract(const Duration(hours: 2)),
        authorName: 'Club office',
      ),
      ClubPost(
        id: 'demo-post-2',
        title: 'January tee times are open. Book up to 14 days ahead.',
        content: 'Tee times for January are now open in the app. Members can book up to 14 days ahead and guests up to 7.',
        postType: 'announcement',
        createdAt: n.subtract(const Duration(days: 2, hours: 3)),
        authorName: 'Club office',
      ),
      ClubPost(
        id: 'demo-post-3',
        title: 'Back nine greens get hollow-tined from 4 January',
        content: 'The work takes about a week. Expect temporary greens on 13 and 17 while the cores settle.',
        postType: 'news',
        imageUrl: 'assets/images/club-news-greens.webp',
        createdAt: n.subtract(const Duration(days: 4)),
        authorName: 'Greenkeeping',
      ),
      ClubPost(
        id: 'demo-post-4',
        title: 'The junior clinic is back every Saturday at 9',
        content: 'Ages 8 to 16, with clubs provided. Sign up at the pro shop or ask any of our coaches.',
        postType: 'news',
        imageUrl: 'assets/images/club-news-junior.webp',
        createdAt: n.subtract(const Duration(days: 6)),
        authorName: 'Juniors',
      ),
      ClubPost(
        id: 'demo-post-5',
        title: 'Christmas lunch on the terrace, 25 December',
        content: 'Three courses from 12:30, with a children’s menu. Book a table from the Restaurant tile.',
        postType: 'news',
        imageUrl: 'assets/images/club-chef-pick.webp',
        createdAt: n.subtract(const Duration(days: 9)),
        authorName: 'Restaurant',
      ),
      ClubPost(
        id: 'demo-post-6',
        title: 'November Medal: Kevin Kiprop wins on net 68',
        content: 'Thanks to everyone who played. Achieng Otieno was second on 69 and Brian Mwangi third on 70. Full results are in the app.',
        postType: 'result',
        createdAt: n.subtract(const Duration(days: 17)),
        authorName: 'Competitions',
      ),
      ClubPost(
        id: 'demo-post-7',
        title: 'New tee boxes on the 7th',
        content: 'The 7th now plays from a new back tee, adding 22 metres. The card has been updated.',
        postType: 'news',
        imageUrl: 'assets/images/club-news-tee.webp',
        createdAt: n.subtract(const Duration(days: 23)),
        authorName: 'Greenkeeping',
      ),
    ];
  }

  // ── Reactions ───────────────────────────────────────────────────────────

  static Map<String, Map<String, Set<String>>>? _reactions;

  /// Post id → emoji → who reacted. Kept for the session, so your own
  /// reactions stay when you leave the tab.
  static Map<String, Map<String, Set<String>>> reactions(String meId) {
    Set<String> ids(int from, int count) => {for (var i = from; i < from + count; i++) _pid(i % _people.length)};
    return _reactions ??= {
      'demo-post-1': {'👍': {...ids(0, 14), meId}, '❤️': ids(4, 6), '😂': ids(9, 2)},
      'demo-post-2': {'👍': ids(2, 7), '🎉': ids(11, 4)},
      'demo-post-3': {'👍': ids(5, 4), '⛳': ids(1, 3)},
      'demo-post-4': {'❤️': {...ids(0, 9), meId}, '👏': ids(10, 5), '🎉': ids(3, 2)},
      'demo-post-5': {'❤️': ids(6, 5), '😂': ids(12, 2), '🎉': ids(0, 3)},
      'demo-post-6': {'👏': ids(0, 12), '🎉': ids(7, 6), '⛳': ids(15, 2)},
      'demo-post-7': {'👍': ids(8, 3)},
    };
  }

  static void saveReactions(Map<String, Map<String, Set<String>>> r) => _reactions = r;

  // ── Competitions ────────────────────────────────────────────────────────

  static DateTime _day(int offset, [int h = 7, int m = 30]) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + offset, h, m);
  }

  static Map<String, dynamic> _comp(String cid, String title, String status, DateTime start, {String type = 'strokeplay', String? description, int? entries, DateTime? close, num fee = 0}) => {
        'id': cid,
        'club_id': id,
        'club_name': name,
        'name': title,
        'description': description,
        'competition_type': type,
        'status': status,
        'start_date': start.toIso8601String(),
        'entry_deadline': close?.toIso8601String(),
        'entry_fee': fee,
        'currency': 'KES',
        'created_at': start.subtract(const Duration(days: 21)).toIso8601String(),
        'updated_at': start.subtract(const Duration(days: 21)).toIso8601String(),
        'entry_count': entries,
      };

  static List<Competition> competitions() => [
        Competition.fromJson(_comp('demo-comp-medal', 'Monthly Medal', 'open_for_entry', _day(3),
            description: 'The December Monthly Medal over 18 holes, off handicap. Off the 1st tee from 07:30.', entries: 20, close: _day(2, 18, 0), fee: 1500)),
        Competition.fromJson(_comp('demo-comp-captain', 'Captain’s Prize', 'upcoming', _day(24, 7, 0),
            type: 'stableford', description: 'The Captain’s Prize: 18 holes Stableford, followed by prize giving on the terrace.', fee: 3000)),
        Competition.fromJson(_comp('demo-comp-november', 'November Medal', 'completed', _day(-18), entries: 8)),
        Competition.fromJson(_comp('demo-comp-sunday', 'Sunday Stableford', 'completed', _day(-(DateTime.now().weekday % 7) - 28, 8, 0), type: 'stableford', entries: 7)),
      ];

  static Competition? competition(String cid) => competitions().where((c) => c.id == cid).firstOrNull;

  static List<LeaderboardRow> leaderboard(String cid, {required String meId, String myName = 'You'}) {
    final c = competition(cid);
    if (c == null || c.status != 'completed') return const [];
    final start = c.startDate.toIso8601String();
    final stableford = c.competitionType == 'stableford';
    // (member index, gross, playing handicap, net or points)
    final rows = stableford
        ? const [(7, 78, 6, 39), (1, 86, 12, 37), (13, 88, 13, 36), (5, 85, 10, 35), (17, 92, 16, 34), (10, 97, 19, 33)]
        : const [(0, 84, 16, 68), (1, 81, 12, 69), (2, 92, 22, 70), (3, 94, 23, 71), (4, 88, 17, 71), (6, 86, 14, 72), (9, 84, 11, 73)];
    Map<String, dynamic> row(int pos, String pid, String who, int gross, int hc, int score) => {
          'competition_id': cid,
          'competition_type': c.competitionType,
          'competition_name': c.name,
          'competition_status': c.status,
          'position': pos,
          'player_id': pid,
          'full_name': who,
          'playing_handicap': hc,
          'gross_score': gross,
          if (stableford) 'stableford_points': score else 'net_score': score,
          'start_date': start,
          'certified': true,
        };
    // You played both: 8th of 8 in the Medal, 3rd in the Stableford.
    final me = stableford ? (-1, 84, 13, 36) : (-1, 87, 13, 74);
    final all = [...rows, me]..sort((a, b) => stableford ? b.$4.compareTo(a.$4) : a.$4.compareTo(b.$4));
    return [
      for (final (i, r) in all.indexed)
        r.$1 < 0 ? LeaderboardRow.fromJson(row(i + 1, meId, myName, r.$2, r.$3, r.$4)) : LeaderboardRow.fromJson(row(i + 1, _pid(r.$1), _people[r.$1].$1, r.$2, r.$3, r.$4)),
    ];
  }

  // ── Leaderboard ─────────────────────────────────────────────────────────

  /// The club's course, for the Club leaderboard.
  static const courseId = 'demo-course-karen';

  /// Golfers from other clubs, for the Kenya board: (name, handicap, course).
  static const _elsewhere = <(String, double, String)>[
    ('Tom Wekesa', 1.4, 'Muthaiga Golf Club'),
    ('Sharon Moraa', 7.9, 'Royal Nairobi Golf Club'),
    ('Victor Langat', 3.6, 'Vipingo Ridge'),
    ('Irene Nduta', 11.8, 'Windsor Golf Hotel & Country Club'),
    ('Collins Barasa', 5.2, 'Limuru Country Club'),
    ('Mary Achola', 15.1, 'Nyali Golf & Country Club'),
    ('Kennedy Rotich', 9.4, 'Eldoret Golf Club'),
    ('Agnes Wairimu', 21.3, 'Sigona Golf Club'),
  ];

  /// Ranks for [scope] ('friends', 'course' or 'global') over [period]
  /// ('week', 'month' or 'all'): each golfer's best round, net or gross.
  /// Club members' rounds come from [history], so the board and their
  /// profiles agree. You're on every board, one shot off the podium.
  static List<LeaderboardEntry> rankings({required String scope, required String period, required bool net, required String meId, String myName = 'You', double? myHi}) {
    final now = DateTime.now();
    final window = switch (period) { 'week' => 6, 'month' => 28, _ => 300 };
    final days = switch (period) { 'week' => 7, 'month' => 30, _ => 3650 };
    // Fewer rounds in a shorter window, so best scores are a little higher.
    final slack = switch (period) { 'week' => 2, 'month' => 0, _ => -2 };
    LeaderboardEntry entry(String id, String who, double hi, int i, String course) {
      // Each golfer's form on their best day, in shots against handicap.
      final jitter = const [5, -1, 9, 2, 7, 0, 11, 4, -3, 6, 1, 10, 3, 8, 12, -2, 6, 13, 3, 7, -4, 9, 1, 14, 5, 0, 8][i % 27];
      final gross = (72 + hi + jitter + slack).round();
      return LeaderboardEntry(
        userId: id,
        displayName: who,
        handicap: hi,
        score: (net ? gross - hi.round() : gross).toDouble(),
        roundsPlayed: 1,
        courseId: course == name ? courseId : null,
        courseName: course,
        roundDate: now.subtract(Duration(days: (i * 5) % (window + 1))),
        isProvisional: false,
      );
    }

    // A member's best round in the window; on the club board, only rounds here.
    LeaderboardEntry? member(int i) {
      final id = _pid(i);
      // Golfers who keep their rounds private only show to their friends.
      if (!_people[i].$3 && !friendIds.contains(id)) return null;
      final rounds = [
        for (final r in history(id))
          if (now.difference(r.at).inDays < days && (scope != 'course' || r.course == name)) r,
      ];
      if (rounds.isEmpty) return null;
      int score(({DateTime at, String course, int score, int par, int holes, double hi}) r) => net ? r.score - r.hi.round() : r.score;
      final best = rounds.reduce((a, b) => score(b) < score(a) ? b : a);
      return LeaderboardEntry(
        userId: id,
        displayName: _people[i].$1,
        handicap: (profile(id)!['handicapIndex'] as num).toDouble(),
        score: score(best).toDouble(),
        roundsPlayed: rounds.length,
        courseId: best.course == name ? courseId : null,
        courseName: best.course,
        roundDate: best.at,
        isProvisional: false,
      );
    }

    final hi = myHi ?? 12.8;
    final pool = <LeaderboardEntry>[
      for (var i = 0; i < _people.length; i++)
        if (scope != 'friends' || friendIds.contains(_pid(i))) ?member(i),
      if (scope == 'global')
        for (final (j, o) in _elsewhere.indexed)
          if (period == 'all' || j % (period == 'month' ? 2 : 3) == 0) entry('demo-k${j + 1}', o.$1, o.$2, j + 20, o.$3),
    ]..sort((a, b) => a.score.compareTo(b.score));
    // You: one shot behind third.
    final mine = pool.isEmpty ? 70.0 : pool[pool.length < 3 ? pool.length - 1 : 2].score + 1;
    pool
      ..add(LeaderboardEntry(
        userId: meId,
        displayName: myName,
        handicap: hi,
        score: mine,
        roundsPlayed: 1,
        courseId: courseId,
        courseName: name,
        roundDate: now.subtract(const Duration(days: 4)),
        isProvisional: false,
      ))
      ..sort((a, b) => a.score.compareTo(b.score));

    // Competition ranking: ties share a place.
    return [
      for (final e in pool)
        LeaderboardEntry(
          userId: e.userId,
          displayName: e.displayName,
          handicap: e.handicap,
          score: e.score,
          roundsPlayed: e.roundsPlayed,
          courseId: e.courseId,
          courseName: e.courseName,
          roundDate: e.roundDate,
          isProvisional: false,
          rank: pool.indexWhere((x) => x.score == e.score) + 1,
        ),
    ];
  }

  // ── Start sheets ────────────────────────────────────────────────────────

  /// Players' names for the start sheet, by id.
  static String _name(String pid) => names[pid] ?? 'A member';

  static double? _hi(String pid) => members.where((m) => m.playerId == pid).firstOrNull?.handicap;

  /// One slot on a start sheet; [pid] null leaves it open.
  static StartingSheetRow slot(String cid, String id, DateTime time, int group, {String? pid, String? name, double? hi, double? ph}) => StartingSheetRow.fromJson({
        'id': id,
        'competition_id': cid,
        'entry_id': pid == null ? null : 'demo-entry-$cid-$pid',
        'tee_time': time.toIso8601String(),
        'tee_number': 1,
        'group_number': group,
        'round_number': 1,
        'player_id': pid,
        'full_name': pid == null ? null : (name ?? _name(pid)),
        'handicap_index': pid == null ? null : (hi ?? _hi(pid)),
        'playing_handicap': pid == null ? null : (ph ?? _hi(pid)?.roundToDouble()),
        'tee_color': pid == null ? null : 'White',
        'entry_status': pid == null ? null : 'confirmed',
      });

  /// The same slot with someone else in it (or nobody).
  static StartingSheetRow refill(StartingSheetRow r, {String? pid, String? name, double? hi, double? ph}) =>
      slot(r.competitionId, r.id, r.teeTime, r.groupNumber, pid: pid, name: name, hi: hi, ph: ph);

  /// Four-balls off the 1st tee, nine minutes apart from the first tee time.
  /// The Medal has a few open slots left; finished competitions are full.
  /// You ([meId]) are in the last group of each finished competition.
  static List<StartingSheetRow> startSheet(String cid, {String? meId, String myName = 'You', double? myHi}) {
    final c = competition(cid);
    if (c == null || c.status == 'upcoming') return const [];
    final List<List<int>> groups = switch (cid) {
      'demo-comp-medal' => const [[0, 1, 2, 5], [3, 4, 6, 7], [8, 9, 10], [11, 12, 13], [14, 15], [16, 17], [18, 19]],
      'demo-comp-november' => const [[0, 1, 2, 3], [4, 6, 9, -1]],
      'demo-comp-sunday' => const [[7, 1, 13], [5, 17, 10, -1]],
      _ => const [],
    };
    return [
      for (final (g, players) in groups.indexed)
        for (var s = 0; s < 4; s++)
          s < players.length && players[s] < 0
              ? slot(cid, 'demo-ss-$cid-${g + 1}-${s + 1}', c.startDate.add(Duration(minutes: 9 * g)), g + 1, pid: meId ?? me, name: myName, hi: myHi, ph: 13)
              : slot(cid, 'demo-ss-$cid-${g + 1}-${s + 1}', c.startDate.add(Duration(minutes: 9 * g)), g + 1, pid: s < players.length ? _pid(players[s]) : null),
    ];
  }

  // ── Restaurant ──────────────────────────────────────────────────────────

  static final List<RestaurantLocation> diningAreas = [
    RestaurantLocation.fromJson({'id': 'demo-loc-terrace', 'name': 'Terrace', 'is_bookable': true}),
    RestaurantLocation.fromJson({'id': 'demo-loc-dining', 'name': 'Dining room', 'is_bookable': true}),
  ];

  static List<RestaurantTable> tables(String locationId) => [
        for (var i = 1; i <= (locationId == 'demo-loc-terrace' ? 8 : 10); i++)
          RestaurantTable.fromJson({
            'id': '$locationId-t$i',
            'location_id': locationId,
            'table_number': '${locationId == 'demo-loc-terrace' ? 'T' : 'D'}$i',
            'shape': i.isEven ? 'round' : 'square',
            'seat_count': i % 3 == 0 ? 6 : (i.isEven ? 4 : 2),
          }),
      ];

  /// A few tables already taken, so the plan looks like a real evening.
  static Set<String> booked(String locationId) => {'$locationId-t2', '$locationId-t5'};

  static final List<MenuItem> menu = [
    for (final m in const [
      ('Samosa trio', 'Beef, chicken and vegetable, with tamarind chutney.', 'starter', 650, null, false),
      ('Tilapia fillet', 'Pan-fried Lake Victoria tilapia, ugali and sukuma wiki.', 'main', 1650, null, false),
      ('Nyama choma platter', 'Grilled goat ribs, kachumbari and roast potatoes. Serves two.', 'special', 2800, 'assets/images/club-chef-pick.webp', true),
      ('Club burger', 'Beef patty, cheddar, onion jam and hand-cut chips.', 'main', 1450, null, false),
      ('Chicken curry', 'Coconut chicken curry with pilau or chapati.', 'main', 1350, null, false),
      ('Beef stew', 'Slow-cooked, with ugali and sukuma wiki.', 'main', 1150, null, false),
      ('Passion fruit cheesecake', 'Baked cheesecake with a passion fruit glaze.', 'dessert', 700, null, true),
      ('Dawa', 'Vodka, lime, honey and crushed ice.', 'drink', 600, null, false),
      ('Fresh mango juice', 'Pressed to order.', 'drink', 350, null, false),
    ].indexed)
      MenuItem.fromJson({
        'id': 'demo-menu-${m.$1}',
        'name': m.$2.$1,
        'description': m.$2.$2,
        'category': m.$2.$3,
        'price_kes': m.$2.$4,
        'chef_name': m.$2.$3 == 'special' ? 'Wanjiku' : null,
        'photo_url': m.$2.$5,
        'is_new': m.$2.$6,
        'created_at': DateTime.now().subtract(Duration(days: m.$2.$6 ? 0 : 40)).toIso8601String(),
      }),
  ];

  // ── Pros ────────────────────────────────────────────────────────────────

  /// Caddies and coaches, shaped the way the server gives them: coaches set
  /// their own rate and specialities; caddies only have a level and whether
  /// they've signed in at the club today.
  static final List<db.Provider> pros = [
    _pro('demo-pro-amani', 'coach', 'Amani Odhiambo', 9, ['Swing', 'Short game'], 3500, 4.9, 38, true, name),
    _pro('demo-pro-ruth', 'coach', 'Ruth Mutua', 5, ['Juniors', 'Beginners'], 2500, 4.8, 21, false, name),
    _pro('demo-pro-peter', 'caddie', 'Peter Ochieng', 10, const [], null, 5, 0, true, name),
    _pro('demo-pro-david', 'caddie', 'David Kiplagat', 10, const [], null, 5, 0, true, name),
    _pro('demo-pro-joseph', 'caddie', 'Joseph Kamau', 5, const [], null, 5, 0, false, name),
    _pro('demo-pro-mercy', 'caddie', 'Mercy Atieno', 0, const [], null, 5, 0, false, name),
    _pro('demo-pro-grace', 'coach', 'Grace Wambui', 12, ['Putting', 'Course management'], 4000, 4.9, 54, true, 'Muthaiga Golf Club'),
    _pro('demo-pro-samuel', 'caddie', 'Samuel Mwangi', 5, const [], null, 5, 0, false, 'Limuru Country Club'),
  ];

  static db.Provider _pro(String id, String role, String name, int exp, List<String> specs, double? price, double rating, int reviews, bool present, String club) => db.Provider(
        id: 0,
        userId: id,
        role: role.toUpperCase(),
        name: name,
        phone: '+254 700 000 000',
        whatsapp: role == 'coach' ? '+254 700 000 000' : null,
        experience: exp,
        coursesJson: jsonEncode([club]),
        specializationsJson: jsonEncode(specs),
        availabilityJson: '{}',
        price: price,
        rating: rating,
        totalReviews: reviews,
        totalBookings: reviews * 3,
        totalCalls: 0,
        isAvailable: role == 'caddie' ? present : true,
        profileComplete: true,
        certificatesJson: '[]',
        coachingLocation: role == 'coach' ? (id == 'demo-pro-amani' ? 'Driving range, $club' : club) : null,
        bio: role == 'coach'
            ? (id == 'demo-pro-amani' ? 'I teach juniors, beginners and single-figure golfers. Every lesson comes with a swing video and notes in the app.' : null)
            : 'Caddies at $club carry your bag, clean your clubs, read greens and keep you on pace. Book through the caddie master or call your caddie.',
        personalityType: switch (id) { 'demo-pro-peter' => 'Strategic', 'demo-pro-david' => 'Quiet & Focused', 'demo-pro-joseph' => 'Talkative & Fun', _ => null },
        hasCertification: role == 'coach' && exp >= 9,
        certificationName: role == 'coach' && exp >= 9 ? 'PGA Professional' : null,
        views: 0,
        streak: 0,
        createdAt: DateTime(2025, 1, 1),
      );

  // ── Notifications ───────────────────────────────────────────────────────

  /// The inbox: two new, the rest read. Names are your demo friends.
  static List<AppNotification> notifications() {
    final n = DateTime.now();
    AppNotification note(String id, NotificationType type, String title, String body, Duration ago, {bool read = true}) =>
        AppNotification(id: 'demo-note-$id', type: type, title: title, body: body, payload: const {}, read: read, createdAt: n.subtract(ago));
    return [
      note('1', NotificationType.friendCompletedRound, '${_people[2].$1} finished a round', 'Shot 94 at Karen Country Club.', const Duration(minutes: 40), read: false),
      note('2', NotificationType.leaderboardRankUp, 'You moved up the club leaderboard', 'Two places up at Karen Country Club this month.', const Duration(hours: 3), read: false),
      note('3', NotificationType.handicapImproved, 'Your handicap index went down', 'Your last round counted towards your index. See where it stands now.', const Duration(days: 1, hours: 2)),
      note('4', NotificationType.friendJoined, '${_people[4].$1} is now your friend', 'You can see each other’s rounds and compare on the leaderboard.', const Duration(days: 3)),
      note('5', NotificationType.friendOvertook, '${_people[0].$1} passed you', '${_people[0].$1.split(' ').first} is one place above you among your friends.', const Duration(days: 5)),
    ];
  }
}
