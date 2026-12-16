import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:drift/drift.dart' as drift;
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:video_player/video_player.dart';
import 'package:go_router/go_router.dart';
import '../onboarding/ob_style.dart';
import '../../providers/app_providers.dart';
import '../../core/database/database.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/folio/fo_practice_share.dart';
import '../../core/services/highlight_card_service.dart';
import 'practice_range_screen.dart' show showYardageNoteSheet;

/// One club in this session.
class _ClubStat {
  _ClubStat(this.club, this.count, this.quality, this.avgYards, this.shape);
  final Club club;
  final int count;
  final int quality; // great + good, percent
  final double? avgYards;
  final String? shape; // most common shape, if any were recorded
}

/// A carry worth updating in the bag: today blended with recent sessions.
class _CarryUpdate {
  _CarryUpdate(this.club, this.bagYards, this.todayYards, this.nextYards);
  final Club club;
  final double? bagYards;
  final double todayYards;
  final double nextYards;
}

class _Summary {
  _Summary({required this.session, required this.shots, required this.title, required this.clubs, required this.stats, required this.carries, this.drill, this.previous});
  final PracticeSession session;
  final Drill? drill;
  final List<PracticeShot> shots;
  final String title;
  final List<Club> clubs;
  final List<_ClubStat> stats;
  final List<_CarryUpdate> carries;

  /// The last finished session before this one with balls, and its strike quality.
  final (DateTime, int)? previous;
}

/// After a range session: how well you struck it, club by club, a note for
/// the yardage book, and carries to bring the bag up to date.
class SessionSummaryScreen extends ConsumerStatefulWidget {
  final int sessionId;
  const SessionSummaryScreen({super.key, required this.sessionId});

  @override
  ConsumerState<SessionSummaryScreen> createState() => _SessionSummaryScreenState();
}

class _SessionSummaryScreenState extends ConsumerState<SessionSummaryScreen> {
  late Future<_Summary> _data = _load();
  String? _note;
  final Set<int> _savedCarries = {};

  static bool _struck(PracticeShot s) => s.quality == 'GREAT' || s.quality == 'GOOD';
  static int _pct(int n, int of) => of == 0 ? 0 : (n / of * 100).round();

  Future<_Summary> _load() async {
    final db = ref.read(databaseProvider);
    final session = await (db.select(db.practiceSessions)..where((s) => s.id.equals(widget.sessionId))).getSingle();
    final shots = await (db.select(db.practiceShots)
          ..where((s) => s.sessionId.equals(widget.sessionId))
          ..orderBy([(s) => drift.OrderingTerm.asc(s.timestamp)]))
        .get();
    final clubs = await (db.select(db.clubs)..where((c) => c.userId.equals(session.userId))).get();

    String title = 'Free practice';
    Drill? drill;
    if (session.sessionType == 'DRILL' && session.drillId != null) {
      drill = await (db.select(db.drills)..where((d) => d.id.equals(session.drillId!))).getSingleOrNull();
      title = drill?.name ?? 'Drill';
    } else if (session.sessionType == 'COACH_DRILL') {
      title = 'Coach’s drill';
    }

    // Club by club, most balls first.
    final byClub = <int, List<PracticeShot>>{};
    for (final s in shots) {
      byClub.putIfAbsent(s.clubId, () => []).add(s);
    }
    final stats = <_ClubStat>[];
    for (final e in byClub.entries) {
      final club = clubs.where((c) => c.id == e.key).firstOrNull;
      if (club == null) continue;
      final dists = e.value.where((s) => (s.distance ?? 0) > 0 && s.quality != 'MISS').map((s) => s.distance!).toList();
      final shapes = <String, int>{};
      for (final s in e.value) {
        if (s.shotShape != null) shapes[s.shotShape!] = (shapes[s.shotShape!] ?? 0) + 1;
      }
      final shape = shapes.isEmpty ? null : (shapes.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      stats.add(_ClubStat(
        club,
        e.value.length,
        _pct(e.value.where(_struck).length, e.value.length),
        dists.isEmpty ? null : dists.reduce((a, b) => a + b) / dists.length,
        shape,
      ));
    }
    stats.sort((a, b) => b.count.compareTo(a.count));

    // The session before this one, to compare strike quality.
    (DateTime, int)? previous;
    final earlier = await (db.select(db.practiceSessions)
          ..where((s) => s.userId.equals(session.userId) & s.id.equals(session.id).not() & s.endTime.isNotNull() & s.startTime.isSmallerThanValue(session.startTime))
          ..orderBy([(s) => drift.OrderingTerm.desc(s.startTime)])
          ..limit(10))
        .get();
    for (final p in earlier) {
      final ps = await (db.select(db.practiceShots)..where((s) => s.sessionId.equals(p.id))).get();
      if (ps.isEmpty) continue;
      previous = (p.startTime, _pct(ps.where(_struck).length, ps.length));
      break;
    }

    // Carries: today's average blended with the last 6 sessions with that
    // club, so one good day doesn't rewrite the bag.
    final carries = <_CarryUpdate>[];
    for (final st in stats) {
      final today = st.avgYards;
      if (today == null || st.club.kind != 'club') continue;
      final hits = byClub[st.club.id]!.where((s) => (s.distance ?? 0) > 0 && s.quality != 'MISS').length;
      if (hits < 3) continue;
      final q = db.select(db.practiceShots).join([drift.innerJoin(db.practiceSessions, db.practiceSessions.id.equalsExp(db.practiceShots.sessionId))])
        ..where(db.practiceSessions.userId.equals(session.userId) &
            db.practiceSessions.id.equals(session.id).not() &
            db.practiceSessions.startTime.isSmallerThanValue(session.startTime) &
            db.practiceShots.clubId.equals(st.club.id) &
            db.practiceShots.distance.isBiggerThanValue(0) &
            db.practiceShots.quality.equals('MISS').not());
      final rows = await q.get();
      final perSession = <int, List<double>>{};
      final startOf = <int, DateTime>{};
      for (final r in rows) {
        final sh = r.readTable(db.practiceShots);
        perSession.putIfAbsent(sh.sessionId, () => []).add(sh.distance!);
        startOf[sh.sessionId] = r.readTable(db.practiceSessions).startTime;
      }
      final recent = perSession.keys.toList()..sort((a, b) => startOf[b]!.compareTo(startOf[a]!));
      final avgs = [today, for (final id in recent.take(6)) perSession[id]!.reduce((a, b) => a + b) / perSession[id]!.length];
      final next = avgs.reduce((a, b) => a + b) / avgs.length;
      carries.add(_CarryUpdate(st.club, st.club.averageDistance, today, next));
    }

    return _Summary(session: session, shots: shots, title: title, clubs: clubs, stats: stats, carries: carries, drill: drill, previous: previous);
  }

  // ─── Actions ───────────────────────────────────────────────────────────

  void _back() => context.canPop() ? context.pop() : context.go('/range');

  void _share(_Summary d) {
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(userProfileProvider).valueOrNull;
    final profileName = profile?.name.trim();
    final name = (profileName != null && profileName.isNotEmpty) ? profileName : (user?.displayName ?? 'Golfer');
    final avatar = profile?.avatarUrl ?? user?.photoUrl;
    showPracticeShare(
      context,
      service: ref.read(highlightCardServiceProvider),
      avatarUrl: avatar,
      title: 'Share the session',
      subtitle: 'Your strike quality and clubs, ready for WhatsApp or Instagram.',
      text: 'My range session on ScoreCaddie',
      card: PracticeSessionShareCard(
        session: d.session,
        shots: d.shots,
        clubs: d.clubs,
        drill: d.drill,
        formatter: ref.read(unitFormatterProvider),
        name: name,
        avatarUrl: avatar,
      ),
    );
  }

  Future<void> _addNote(PracticeSession session) async {
    await showYardageNoteSheet(context, ref, onSaved: (title, body) async {
      final db = ref.read(databaseProvider);
      await (db.update(db.practiceSessions)..where((s) => s.id.equals(session.id))).write(PracticeSessionsCompanion(notes: drift.Value(body)));
      final updated = await (db.select(db.practiceSessions)..where((s) => s.id.equals(session.id))).getSingleOrNull();
      if (updated != null) ref.read(syncServiceProvider).syncPracticeSession(updated).catchError((e) => debugPrint('Sync error: $e'));
      if (mounted) setState(() => _note = body);
    });
  }

  Future<void> _saveCarry(_CarryUpdate c, double yards) async {
    final db = ref.read(databaseProvider);
    HapticFeedback.mediumImpact();
    await (db.update(db.clubs)..where((x) => x.id.equals(c.club.id))).write(ClubsCompanion(averageDistance: drift.Value(yards)));
    if (mounted) setState(() => _savedCarries.add(c.club.id));
  }

  // ─── Page ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(
          style: Fo.t(17),
          child: SafeArea(
            bottom: false,
            child: FutureBuilder<_Summary>(
              future: _data,
              // The top bar is pinned over the page, inside the SafeArea, so it
              // sits 12 below the status bar.
              builder: (context, snap) => Stack(children: [
                _page(snap),
                _topBar(snap.hasError ? null : snap.data),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(AsyncSnapshot<_Summary> snap) {
    if (snap.hasError) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, kFoTopBarSpace + 26, 16, 48), children: [
        _card(Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Couldn’t load this session', style: Fo.t(17, weight: FontWeight.w600)),
            const SizedBox(height: 10),
            FoPill(label: 'Try again', height: 44, fontSize: 15, background: Fo.tint, foreground: Fo.green, onTap: () => setState(() => _data = _load())),
          ]),
        )),
      ]);
    }
    if (!snap.hasData) {
      return Padding(
        padding: const EdgeInsets.only(top: kFoTopBarSpace + 6),
        child: Center(child: CupertinoActivityIndicator(color: Fo.sec)),
      );
    }
    final d = snap.data!;
    final note = _note ?? d.session.notes;
    final videos = d.shots.where((s) => s.videoUrl != null).toList();
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, kFoTopBarSpace + 6, 16, 48),
      children: [
        _title(d),
        if (d.shots.isEmpty) ...[
          const SizedBox(height: 28),
          _card(Padding(padding: const EdgeInsets.all(18), child: Text('No balls were logged in this session.', style: Fo.t(17, color: Fo.sec)))),
        ] else ...[
          if (d.previous != null) ...[const SizedBox(height: 28), _compare(d)],
          const SizedBox(height: 28),
          _strike(d.shots),
          const SizedBox(height: 28),
          _byClub(d.stats),
          if (videos.isNotEmpty) ...[const SizedBox(height: 28), _h2('Recorded swings'), const SizedBox(height: 10), _videoGallery(videos, d.clubs)],
          const SizedBox(height: 28),
          _noteSection(d.session, note),
          if (d.carries.isNotEmpty) ...[const SizedBox(height: 28), _carriesSection(d.carries)],
        ],
      ],
    );
  }

  Widget _circle({required IconData icon, required String label, VoidCallback? onTap}) => Opacity(
        opacity: onTap == null ? .4 : 1,
        child: FoPress(
          onTap: onTap,
          label: label,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: Ob.cardFill, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: Ob.textBase.color),
          ),
        ),
      );

  Widget _topBar(_Summary? d) => FoTopBar(
        // Its own back, to keep the label and _back's behaviour.
        showBack: false,
        middle: Align(alignment: Alignment.centerLeft, child: _circle(icon: LucideIcons.chevronLeft, label: 'Back to Range', onTap: _back)),
        actions: [
          _circle(icon: LucideIcons.share, label: 'Share session', onTap: d == null || d.shots.isEmpty ? null : () => _share(d)),
        ],
      );

  Widget _title(_Summary d) {
    final s = d.session;
    final parts = [
      DateFormat('EEE d MMM').format(s.startTime),
      '${d.shots.length} ${d.shots.length == 1 ? 'ball' : 'balls'}',
      if (s.endTime != null) s.endTime!.difference(s.startTime).inMinutes < 1 ? 'under a minute' : '${s.endTime!.difference(s.startTime).inMinutes} min',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(d.title, style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
        const SizedBox(height: 2),
        Text(parts.join(' · '), style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
      ]),
    );
  }

  Widget _h2(String t) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Semantics(header: true, child: Text(t, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
      );

  Widget _card(Widget child) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: child,
      );

  Widget _foot(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
        child: Text(t, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      );

  /// Strike quality against the previous session.
  Widget _compare(_Summary d) {
    final (prevStart, before) = d.previous!;
    final now = _pct(d.shots.where(_struck).length, d.shots.length);
    final days = DateUtils.dateOnly(d.session.startTime).difference(DateUtils.dateOnly(prevStart)).inDays;
    final on = days == 0 ? 'earlier today' : (days < 7 ? 'on ${DateFormat('EEE').format(prevStart)}' : 'on ${DateFormat('d MMM').format(prevStart)}');
    final diff = now - before;
    return _card(Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(children: [
        SizedBox(width: 48, child: FoTrend(change: diff, value: '${diff.abs()}%')),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Strike quality · last session', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            Text('$now%, was $before% $on', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
          ]),
        ),
      ]),
    ));
  }

  Widget _strike(List<PracticeShot> shots) {
    int n(String q) => shots.where((s) => s.quality == q).length;
    final total = shots.length;
    final rows = [('Great', n('GREAT'), Fo.green as Color), ('Good', n('GOOD'), Fo.good as Color), ('Okay', n('OKAY'), Fo.okay as Color), ('Miss', n('MISS'), Fo.destructive as Color)];
    final struck = rows[0].$2 + rows[1].$2;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _h2('Strike quality'),
      const SizedBox(height: 10),
      _card(Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text('${_pct(struck, total)}%', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34)),
            const SizedBox(width: 8),
            Flexible(child: Text('great or good · $struck of $total', style: Fo.t(15, color: Fo.sec, height: 20 / 15))),
          ]),
          const SizedBox(height: 14),
          Semantics(
            label: rows.map((r) => '${r.$1} ${_pct(r.$2, total)}%').join(', '),
            excludeSemantics: true,
            child: Row(children: [
              for (final (i, r) in rows.where((r) => r.$2 > 0).indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Expanded(flex: r.$2, child: Container(height: 12, decoration: BoxDecoration(color: r.$3, borderRadius: BorderRadius.circular(3)))),
              ],
            ]),
          ),
          const SizedBox(height: 14),
          for (final (i, r) in rows.indexed)
            Container(
              constraints: const BoxConstraints(minHeight: 44),
              decoration: BoxDecoration(border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: Fo.sep, width: 1))),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: r.$3, shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(child: Text(r.$1, style: Fo.t(17, height: 22 / 17))),
                Text('${r.$2}', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                SizedBox(width: 52, child: Text('${_pct(r.$2, total)}%', textAlign: TextAlign.right, style: Fo.t(15, color: Fo.sec, height: 20 / 15))),
              ]),
            ),
        ]),
      )),
    ]);
  }

  Widget _byClub(List<_ClubStat> stats) {
    final formatter = ref.watch(unitFormatterProvider);
    final metres = formatter.units == 'Meters';
    String dist(double yd) => metres ? '${(yd * 0.9144).round()} m' : '${yd.round()} yd';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _h2('By club'),
      const SizedBox(height: 10),
      _card(Column(children: [
        for (final (i, s) in stats.indexed)
          Container(
            margin: const EdgeInsets.only(left: 16),
            padding: const EdgeInsets.fromLTRB(0, 14, 16, 14),
            decoration: BoxDecoration(border: i == stats.length - 1 ? null : Border(bottom: BorderSide(color: Fo.sep, width: 1))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.club.type, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                    const SizedBox(height: 1),
                    Text(
                      [
                        '${s.count} ${s.count == 1 ? 'shot' : 'shots'}',
                        if (s.avgYards != null) '${dist(s.avgYards!)} average',
                        if (s.shape != null) 'mostly ${s.shape!.toLowerCase()}',
                      ].join(' · '),
                      style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                Text('${s.quality}%', style: Fo.t(20, weight: FontWeight.w600, height: 25 / 20)),
              ]),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(
                  height: 6,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (s.quality > 0) Expanded(flex: s.quality, child: ColoredBox(color: Fo.green)),
                    if (s.quality < 100) Expanded(flex: 100 - s.quality, child: ColoredBox(color: Fo.track)),
                  ]),
                ),
              ),
            ]),
          ),
      ])),
      _foot('Great and good strikes, out of every shot with that club.'),
    ]);
  }

  Widget _noteSection(PracticeSession session, String? note) {
    final has = note != null && note.trim().isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _h2('Your note'),
      const SizedBox(height: 10),
      if (has)
        _card(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(note.trim(), style: Fo.t(17, height: 23 / 17)),
            const SizedBox(height: 10),
            Row(children: [
              Icon(LucideIcons.bookOpen, size: 14, color: Fo.sec),
              const SizedBox(width: 6),
              Text('Saved to your Yardage book', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ]),
        ))
      else
        _card(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('What worked, and what to take to the course. It goes in your Yardage book.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            const SizedBox(height: 12),
            FoPill(label: 'Add a note', icon: LucideIcons.plus, height: 44, fontSize: 15, background: Fo.tint, foreground: Fo.green, onTap: () => _addNote(session)),
          ]),
        )),
    ]);
  }

  Widget _carriesSection(List<_CarryUpdate> carries) {
    final metres = ref.watch(unitFormatterProvider).units == 'Meters';
    final unit = metres ? 'm' : 'yd';
    int show(double yd) => (metres ? yd * 0.9144 : yd).round();
    // Only carries that would move the bag by a few yards; a yard either way is noise.
    final rows = carries.where((c) => _savedCarries.contains(c.club.id) || c.bagYards == null || (show(c.bagYards!) - show(c.nextYards)).abs() >= 3).toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _h2('Update your carries'),
      const SizedBox(height: 10),
      _card(Column(children: [
        for (final (i, c) in rows.indexed)
          Container(
            margin: const EdgeInsets.only(left: 16),
            padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
            decoration: BoxDecoration(border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: Fo.sep, width: 1))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.club.type, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                  const SizedBox(height: 1),
                  Text(
                    _savedCarries.contains(c.club.id)
                        ? 'Bag now ${show(c.nextYards)} $unit'
                        : '${c.bagYards == null ? 'Not in your bag yet' : 'Bag ${show(c.bagYards!)} $unit'} · today ${show(c.todayYards)} $unit',
                    style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              if (_savedCarries.contains(c.club.id))
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(LucideIcons.check, size: 16, color: Fo.green),
                  const SizedBox(width: 4),
                  Text('Saved', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
                ])
              else
                FoPill(
                  label: 'Make it ${show(c.nextYards)}',
                  height: 32,
                  fontSize: 15,
                  background: Fo.tint,
                  foreground: Fo.green,
                  onTap: () => _saveCarry(c, metres ? show(c.nextYards) / 0.9144 : show(c.nextYards).toDouble()),
                ),
            ]),
          ),
      ])),
      _foot('Blends today with your last 6 sessions, so one good day doesn’t rewrite your bag.'),
    ]);
  }

  Widget _videoGallery(List<PracticeShot> videoShots, List<Club> clubs) {
    final formatter = ref.watch(unitFormatterProvider);
    return SizedBox(
      height: 140,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: videoShots.length,
        separatorBuilder: (context, index) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final shot = videoShots[index];
          final clubName = clubs.where((c) => c.id == shot.clubId).firstOrNull?.type ?? 'Club';
          return FoPress(
            onTap: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.black,
              builder: (_) => _VideoPlayerModal(url: shot.videoUrl!),
            ),
            label: 'Play $clubName swing',
            child: Container(
              width: 100,
              decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(16)),
              child: Stack(children: [
                const Center(child: Icon(LucideIcons.playCircle, color: Colors.white, size: 28)),
                Positioned(
                  bottom: 8,
                  left: 8,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(clubName, style: Fo.t(11, weight: FontWeight.w600, color: Colors.white)),
                    Text(formatter.formatDistance(shot.distance ?? 0), style: Fo.t(11, color: Colors.white70)),
                  ]),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _VideoPlayerModal extends StatefulWidget {
  final String url;
  const _VideoPlayerModal({required this.url});

  @override
  State<_VideoPlayerModal> createState() => _VideoPlayerModalState();
}

class _VideoPlayerModalState extends State<_VideoPlayerModal> {
  late VideoPlayerController _controller;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url))
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _initialized = true);
        _controller.play();
        _controller.setLooping(true);
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Stack(children: [
        if (_initialized)
          Center(child: AspectRatio(aspectRatio: _controller.value.aspectRatio, child: VideoPlayer(_controller)))
        else
          const Center(child: CupertinoActivityIndicator(color: Colors.white)),
        Positioned(
          top: 16,
          right: 16,
          child: IconButton(icon: const Icon(LucideIcons.x, color: Colors.white), onPressed: () => Navigator.pop(context)),
        ),
        Positioned(
          bottom: 40,
          left: 0,
          right: 0,
          child: Center(
            child: IconButton(
              icon: Icon(_controller.value.isPlaying ? LucideIcons.pause : LucideIcons.play, color: Colors.white, size: 32),
              onPressed: () => setState(() => _controller.value.isPlaying ? _controller.pause() : _controller.play()),
            ),
          ),
        ),
      ]),
    );
  }
}

