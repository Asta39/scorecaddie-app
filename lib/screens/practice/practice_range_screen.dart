import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database.dart' as db;
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

const _onAccent = ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02));
const _warn = ObColor(Color(0xFFC2410C), Color(0xFFFF7A45));
const _destructive = ObColor(Color(0xFFDC2626), Color(0xFFFF453A));
const _tileOrange = Color(0xFFFF9500);
const _tileBlue = ObColor(Color(0xFF007AFF), Color(0xFF0A84FF));

/// "Muthaiga Golf Club" → "Muthaiga"; "Royal Nairobi Golf Club" → "Royal Nairobi".
String _shortClub(String name) {
  final w = name.trim().split(RegExp(r'\s+'));
  if (w.length > 1 && const {'royal', 'the'}.contains(w.first.toLowerCase())) return '${w[0]} ${w[1]}';
  return w.first;
}

/// Today, a weekday within the last week, then "14 Dec".
String _when(DateTime t) {
  final days = DateUtils.dateOnly(DateTime.now()).difference(DateUtils.dateOnly(t)).inDays;
  if (days == 0) return 'Today';
  if (days > 0 && days < 7) return DateFormat('EEE').format(t);
  return DateFormat('d MMM').format(t);
}

/// Range: your carries and notes (the yardage book), drills to start, and
/// the sessions you've logged.
class PracticeRangeScreen extends ConsumerStatefulWidget {
  const PracticeRangeScreen({super.key});

  @override
  ConsumerState<PracticeRangeScreen> createState() => _PracticeRangeScreenState();
}

class _PracticeRangeScreenState extends ConsumerState<PracticeRangeScreen> {
  bool _allNotes = false;
  bool _allSessions = false;

  // ─── Starting a session ────────────────────────────────────────────────

  Future<void> _createSession(String type, {required bool isVoice, int? drillId, String? coachDrillId, int? targetDistance}) async {
    final database = ref.read(databaseProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final syncService = ref.read(syncServiceProvider);
    if (user == null) return;

    final sessionId = await database.into(database.practiceSessions).insert(
          db.PracticeSessionsCompanion.insert(
            userId: user.uid,
            supabaseId: drift.Value(const Uuid().v4()),
            startTime: drift.Value(DateTime.now()),
            sessionType: drift.Value(type),
            drillId: drift.Value(drillId),
            coachDrillId: drift.Value(coachDrillId),
            targetDistance: drift.Value(targetDistance),
          ),
        );
    final full = await (database.select(database.practiceSessions)..where((s) => s.id.equals(sessionId))).getSingleOrNull();
    if (full != null) syncService.syncPracticeSession(full).catchError((e) => debugPrint('Sync error: $e'));
    if (mounted) context.push('/practice/session/$sessionId?isVoice=$isVoice');
  }

  /// Voice with Daniel, or typing each shot: asked before any session starts.
  Future<void> _start(String type, {String title = 'New session', int? drillId, String? coachDrillId}) async {
    final voice = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: title,
        subtitle: 'How do you want to log your shots?',
        children: [
          FoList(color: Fo.sheetCard, [
            FoRow('Talk to Daniel', tone: FoTone.green, icon: LucideIcons.mic, subtitle: 'Say each shot out loud, Daniel keeps the count', onTap: () => Navigator.pop(ctx, true)),
            FoRow('Type each shot', tone: FoTone.blue, icon: LucideIcons.penLine, subtitle: 'Pick the club and how it went', onTap: () => Navigator.pop(ctx, false)),
          ]),
        ],
      ),
    );
    if (voice == null || !mounted) return;
    await _createSession(type, isVoice: voice, drillId: drillId, coachDrillId: coachDrillId);
  }

  // ─── Notes ─────────────────────────────────────────────────────────────

  Future<void> _editNote([db.YardageNote? note]) => showYardageNoteSheet(context, ref, note: note);

  // ─── Page ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final database = ref.watch(databaseProvider);
    final user = ref.watch(authStateProvider).valueOrNull;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(
          style: Ob.textBase,
          child: Stack(children: [
            SafeArea(
              bottom: false,
              child: StreamBuilder<List<db.Drill>>(
                stream: (database.select(database.drills)..where((d) => d.userId.isNull() | d.userId.equals(user?.uid ?? ''))).watch(),
                builder: (context, snap) {
                  final drills = snap.data ?? const <db.Drill>[];
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    padding: const EdgeInsets.fromLTRB(0, kFoTopBarSpace, 0, 60),
                    children: [
                      _pad(Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Semantics(header: true, child: Text('Range', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
                      )),
                      const SizedBox(height: 28),
                      _pad(_yardageBook()),
                      const SizedBox(height: 28),
                      _pad(_h2('Drills for you')),
                      _drills(drills),
                      const SizedBox(height: 28),
                      _pad(_sessions(database, user?.uid, drills)),
                    ],
                  );
                },
              ),
            ),
            FoTopBar(
              // Its own back, to keep the "Back to Play" label.
              showBack: false,
              middle: Align(alignment: Alignment.centerLeft, child: FoRoundButton(LucideIcons.chevronLeft, 'Back to Play', () => context.pop())),
              actions: [
                FoRoundButton(LucideIcons.chartColumn, 'Practice stats', () => context.push('/practice/analytics')),
                FoRoundButton(LucideIcons.plus, 'New session', () => _start('FREE')),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pad(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child);

  Widget _h2(String text, {String? link, VoidCallback? onLink}) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
          if (link != null)
            Semantics(
              button: true,
              label: link,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onLink,
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(link, style: Fo.t(17, color: Fo.green))),
              ),
            ),
        ]),
      );

  Widget _card({required Widget child, EdgeInsets padding = EdgeInsets.zero}) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Container(color: Ob.cardFill, padding: padding, child: child),
      );

  // ─── Yardage book ──────────────────────────────────────────────────────

  Widget _yardageBook() {
    final carries = ref.watch(carriesProvider).valueOrNull ?? const Carries([], 0);
    final notes = ref.watch(yardageNotesProvider).valueOrNull ?? const <db.YardageNote>[];
    final metres = ref.watch(unitFormatterProvider).units == 'Meters';
    final shown = _allNotes ? notes : notes.take(3).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _h2('Yardage book', link: notes.length > 3 ? (_allNotes ? 'Show less' : 'See all') : null, onLink: () => setState(() => _allNotes = !_allNotes)),
      _card(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text('My carries', style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
            const Spacer(),
            if (carries.sessions > 0) Text('From ${carries.sessions} range session${carries.sessions == 1 ? '' : 's'}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
          ]),
          const SizedBox(height: 12),
          if (carries.clubs.isEmpty)
            Text('Log a range session and your average carry with each club shows up here.', style: Fo.t(15, color: Fo.sec, height: 20 / 15))
          else
            for (var i = 0; i < carries.clubs.length; i += 3) ...[
              if (i > 0) const SizedBox(height: 8),
              Row(children: [
                for (var j = i; j < i + 3; j++) ...[
                  if (j > i) const SizedBox(width: 8),
                  Expanded(child: j < carries.clubs.length ? _carry(carries.clubs[j], metres) : const SizedBox()),
                ],
              ]),
            ],
        ]),
      ),
      if (shown.isNotEmpty) ...[
        const SizedBox(height: 10),
        _card(child: Column(children: [for (var i = 0; i < shown.length; i++) _noteRow(shown[i], last: i == shown.length - 1)])),
      ],
      const SizedBox(height: 10),
      FoPill(label: 'New note', icon: LucideIcons.plus, background: Fo.tint, foreground: Fo.green, onTap: () => _editNote()),
    ]);
  }

  Widget _carry(ClubCarry c, bool metres) {
    final value = (metres ? c.yards * 0.9144 : c.yards).round();
    final unit = metres ? 'm' : 'yd';
    final name = c.club == 'Pitching wedge' ? 'P wedge' : c.club;
    return Semantics(
      label: '${c.club}, $value ${metres ? 'metres' : 'yards'}, from ${c.shots} shots',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: Fo.track, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '$value', style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20)),
              TextSpan(text: ' $unit', style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec)),
            ]),
            maxLines: 1,
          ),
        ]),
      ),
    );
  }

  Widget _noteRow(db.YardageNote n, {required bool last}) {
    final course = n.courseName;
    final when = _when(n.updatedAt);
    return Semantics(
      button: true,
      label: '${n.title}, $when. ${n.body}',
      hint: 'Edit note',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _editNote(n),
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: course != null
                  ? FoCrest(course, size: 36, radius: 10)
                  : Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: _tileOrange, borderRadius: BorderRadius.circular(10)),
                      child: const Icon(LucideIcons.crosshair, size: 18, color: Colors.white),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(0, 11, 16, 11),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Expanded(child: Text(n.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17))),
                    const SizedBox(width: 8),
                    Text(when, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                  ]),
                  const SizedBox(height: 1),
                  Text(n.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ─── Drills ────────────────────────────────────────────────────────────

  /// What a drill works on and its colours. The shipped drills are all filed
  /// as "General", so their kind comes from what each one is.
  static (String, Color, Color, IconData) _kind(db.Drill d) {
    final n = d.name.toLowerCase();
    if (d.isCustom || d.userId != null) return ('Your drill', Fo.green, Fo.green, LucideIcons.penLine);
    if (n.contains('putt')) return ('Putting', Fo.blue, _tileBlue, LucideIcons.circleDot);
    if (n.contains('bunker')) return ('Bunkers', Fo.violet, const Color(0xFFAF52DE), LucideIcons.waves);
    if (n.contains('chip') || n.contains('clock')) return ('Short game', Fo.orange, _tileOrange, LucideIcons.flag);
    return ('Full swing', Fo.green, Fo.green, LucideIcons.target);
  }

  static String _level(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

  Widget _drills(List<db.Drill> drills) {
    final assigned = ref.watch(assignedDrillsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    final cards = <Widget>[
      for (final a in assigned)
        () {
          final d = a['drill'] as Map<String, dynamic>;
          final coach = (a['coach']?['name'] as String?) ?? 'your coach';
          final name = (d['name'] as String?) ?? 'Drill';
          return _drillCard(
            kind: 'From $coach',
            kindColor: Fo.green,
            tile: Fo.green,
            icon: LucideIcons.userRound,
            level: _level((d['difficulty'] as String?) ?? ''),
            name: name,
            desc: (d['description'] as String?) ?? '',
            minutes: (d['duration_minutes'] as num?)?.toInt(),
            onStart: () => _start('COACH_DRILL', title: name, coachDrillId: d['id'] as String?),
          );
        }(),
      for (final d in drills)
        () {
          final (kind, kindColor, tile, icon) = _kind(d);
          return _drillCard(
            kind: kind,
            kindColor: kindColor,
            tile: tile,
            icon: icon,
            level: _level(d.difficulty),
            name: d.name,
            desc: d.description,
            minutes: d.durationMinutes,
            onStart: () => _start('DRILL', title: d.name, drillId: d.id),
          );
        }(),
      _buildOwn(),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(width: 12), cards[i]],
        ]),
      ),
    );
  }

  Widget _drillCard({
    required String kind,
    required Color kindColor,
    required Color tile,
    required IconData icon,
    required String level,
    required String name,
    required String desc,
    required int? minutes,
    required VoidCallback onStart,
  }) {
    return Semantics(
      container: true,
      label: '$kind, $name${level.isEmpty ? '' : ', $level'}${minutes == null ? '' : ', $minutes minutes'}',
      child: Container(
        width: 260,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, size: 20, color: Colors.white),
            ),
            const Spacer(),
            if (level.isNotEmpty)
              Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Fo.track, borderRadius: BorderRadius.circular(12)),
                child: Text(level, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)),
              ),
          ]),
          const SizedBox(height: 14),
          ExcludeSemantics(child: Text(kind, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, weight: FontWeight.w600, color: kindColor, height: 18 / 13))),
          ExcludeSemantics(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ),
          const Spacer(),
          Container(height: 1, margin: const EdgeInsets.only(top: 14, bottom: 12), color: Fo.sep),
          Row(children: [
            if (minutes != null) ...[
              Icon(LucideIcons.clock, size: 16, color: Fo.sec),
              const SizedBox(width: 5),
              ExcludeSemantics(child: Text('$minutes min', style: Fo.t(15, color: Fo.sec, height: 20 / 15))),
            ],
            const Spacer(),
            FoPress(
              onTap: onStart,
              label: 'Start $name',
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Fo.green, borderRadius: BorderRadius.circular(16)),
                child: Text('Start', style: Fo.t(15, weight: FontWeight.w600, color: _onAccent)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _buildOwn() => FoPress(
        onTap: () => context.push('/practice/drills/new'),
        label: 'Build your own drill',
        child: Container(
          width: 170,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(22)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: Fo.green, shape: BoxShape.circle),
              child: Icon(LucideIcons.plus, size: 22, color: _onAccent),
            ),
            const SizedBox(height: 12),
            Text('Build a drill', style: Fo.t(17, weight: FontWeight.w600, color: Fo.green, height: 22 / 17)),
            const SizedBox(height: 2),
            Text('Your own steps and targets', textAlign: TextAlign.center, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
          ]),
        ),
      );

  // ─── Recent sessions ───────────────────────────────────────────────────

  Widget _sessions(db.AppDatabase database, String? uid, List<db.Drill> drills) {
    if (uid == null) return const SizedBox();
    return StreamBuilder<List<db.PracticeSession>>(
      stream: (database.select(database.practiceSessions)
            ..where((s) => s.userId.equals(uid) & s.endTime.isNotNull())
            ..orderBy([(t) => drift.OrderingTerm.desc(t.startTime)]))
          .watch(),
      builder: (context, snap) {
        final list = snap.data ?? const <db.PracticeSession>[];
        final shown = _allSessions ? list : list.take(5).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h2('Recent sessions', link: list.length > 5 ? (_allSessions ? 'Show less' : 'See all ${list.length}') : null, onLink: () => setState(() => _allSessions = !_allSessions)),
          if (list.isEmpty)
            _card(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Sessions you finish show up here, with every ball you logged.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
                const SizedBox(height: 12),
                FoPill(label: 'Start a session', height: 44, fontSize: 15, background: Fo.green, foreground: _onAccent, onTap: () => _start('FREE')),
              ]),
            )
          else
            _card(child: Column(children: [for (var i = 0; i < shown.length; i++) _sessionRow(shown[i], drills, last: i == shown.length - 1)])),
        ]);
      },
    );
  }

  Widget _sessionRow(db.PracticeSession s, List<db.Drill> drills, {required bool last}) {
    final title = switch (s.sessionType) {
      'DRILL' => drills.where((d) => d.id == s.drillId).firstOrNull?.name ?? 'Drill',
      'COACH_DRILL' => 'Coach’s drill',
      _ => 'Free practice',
    };
    final mins = s.endTime!.difference(s.startTime).inMinutes;
    final sub = '${s.totalBalls} ball${s.totalBalls == 1 ? '' : 's'} · ${mins < 1 ? 'under a minute' : '$mins min'}';
    return Semantics(
      button: true,
      label: '${DateFormat('EEEE d MMMM').format(s.startTime)}, $title, $sub',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push('/practice/summary/${s.id}'),
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(children: [
            SizedBox(
              width: 40,
              child: Column(children: [
                Text(DateFormat('MMM').format(s.startTime), style: Fo.t(12, weight: FontWeight.w600, color: _warn, height: 14 / 12)),
                Text('${s.startTime.day}', style: Fo.t(20, weight: FontWeight.w600, height: 24 / 20)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 62),
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                      const SizedBox(height: 1),
                      Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Icon(LucideIcons.chevronRight, size: 16, color: Fo.chev),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Opens the note editor: a new note, or [note] to edit. [onSaved] hears the
/// title and text once it is written (the session summary keeps a copy).
Future<void> showYardageNoteSheet(BuildContext context, WidgetRef ref, {db.YardageNote? note, void Function(String title, String body)? onSaved}) async {
  final rounds = ref.read(roundsProvider).valueOrNull ?? const <db.Round>[];
  final played = <String>[];
  for (final r in [...rounds]..sort((a, b) => b.playedAt.compareTo(a.playedAt))) {
    if (!played.contains(r.courseName)) played.add(r.courseName);
  }
  if (note?.courseName != null && !played.contains(note!.courseName)) played.insert(0, note.courseName!);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _NoteSheet(note: note, courses: played, onSaved: onSaved),
  );
}

/// Writing or editing a yardage book note: what it's about (your swing, or a
/// course and maybe a hole), a title and the note itself.
class _NoteSheet extends ConsumerStatefulWidget {
  const _NoteSheet({required this.note, required this.courses, this.onSaved});
  final db.YardageNote? note;
  final List<String> courses;
  final void Function(String title, String body)? onSaved;

  @override
  ConsumerState<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends ConsumerState<_NoteSheet> {
  late bool _aboutCourse = widget.note?.courseName != null;
  late String? _course = widget.note?.courseName ?? widget.courses.firstOrNull;
  late int? _hole = widget.note?.hole;
  // A title that is just the automatic one ("Karen · Hole 7") starts empty,
  // so it keeps following the course and hole.
  late final _title = TextEditingController(text: widget.note == null || widget.note!.title == _autoTitle ? '' : widget.note!.title);
  late final _body = TextEditingController(text: widget.note?.body ?? '');
  bool _confirmDelete = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  String? get _autoTitle {
    if (!_aboutCourse || _course == null) return null;
    return _hole == null ? _shortClub(_course!) : '${_shortClub(_course!)} · Hole $_hole';
  }

  bool get _canSave => _body.text.trim().isNotEmpty && (_title.text.trim().isNotEmpty || _autoTitle != null);

  // Close first, then write: the sheet is popped exactly once, even if it
  // is already being dragged away when the write would have finished.
  Future<void> _save() async {
    final title = _title.text.trim().isNotEmpty ? _title.text.trim() : _autoTitle!;
    final notes = ref.read(yardageNotesServiceProvider);
    final existing = widget.note;
    final body = _body.text.trim();
    final course = _aboutCourse ? _course : null;
    final hole = _aboutCourse ? _hole : null;
    final onSaved = widget.onSaved;
    _close();
    final saved = title.length > 80 ? title.substring(0, 80) : title;
    await notes.save(existing: existing, title: saved, body: body, courseName: course, hole: hole);
    onSaved?.call(saved, body);
  }

  Future<void> _delete() async {
    if (!_confirmDelete) {
      setState(() => _confirmDelete = true);
      return;
    }
    final notes = ref.read(yardageNotesServiceProvider);
    final note = widget.note!;
    _close();
    await notes.delete(note);
  }

  void _close() {
    FocusManager.instance.primaryFocus?.unfocus();
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) Navigator.of(context).pop();
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(t, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)),
      );

  Widget _chip({required bool selected, required String label, required VoidCallback onTap, Widget? leading, String? semantics}) => FoPress(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        label: semantics ?? label,
        child: Container(
          height: 36,
          constraints: const BoxConstraints(minWidth: 36),
          padding: EdgeInsets.only(left: leading == null ? 12 : 5, right: 12),
          decoration: BoxDecoration(
            color: selected ? Fo.tint : Fo.sheetCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? Fo.green : Colors.transparent, width: 1.5),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (leading != null) ...[leading, const SizedBox(width: 6)],
            Text(label, style: Fo.t(15, weight: selected ? FontWeight.w600 : FontWeight.w400, color: selected ? Fo.green : null)),
          ]),
        ),
      );

  Widget _field(TextEditingController c, String hint, {int minLines = 1, int maxLines = 1, int maxLength = 80}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(12)),
        child: TextField(
          controller: c,
          onChanged: (_) => setState(() {}),
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          cursorColor: Fo.green,
          textCapitalization: TextCapitalization.sentences,
          style: Fo.t(17, height: 22 / 17),
          decoration: InputDecoration(
            isCollapsed: true,
            border: InputBorder.none,
            counterText: '',
            hintText: hint,
            hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final editing = widget.note != null;
    return FoSheet(
      title: editing ? 'Edit note' : 'New note',
      subtitle: 'For your next round or range session.',
      footer: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Opacity(
          opacity: _canSave ? 1 : .4,
          child: FoPill(label: 'Save', background: Fo.green, foreground: _onAccent, onTap: _canSave ? _save : null),
        ),
        if (editing) ...[
          const SizedBox(height: 10),
          FoPill(label: _confirmDelete ? 'Tap again to delete' : 'Delete note', background: Fo.fill, foreground: _destructive, onTap: _delete),
        ],
      ]),
      children: [
        FoSegmented<bool>(
          options: const [(false, 'Swing or range'), (true, 'A course')],
          selected: _aboutCourse,
          onChanged: (v) => setState(() => _aboutCourse = v),
        ),
        if (_aboutCourse) ...[
          _label('Course'),
          if (widget.courses.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Courses you’ve played show up here.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            )
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in widget.courses.take(8))
                _chip(
                  selected: c == _course,
                  label: _shortClub(c),
                  semantics: c,
                  leading: FoCrest(c, size: 26, radius: 13),
                  onTap: () => setState(() => _course = c),
                ),
            ]),
          if (widget.courses.isNotEmpty) ...[
            _label('Hole'),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                children: [
                  _chip(selected: _hole == null, label: 'Whole course', onTap: () => setState(() => _hole = null)),
                  for (var h = 1; h <= 18; h++) ...[
                    const SizedBox(width: 6),
                    _chip(selected: _hole == h, label: '$h', semantics: 'Hole $h', onTap: () => setState(() => _hole = h)),
                  ],
                ],
              ),
            ),
          ],
        ],
        _label('Title'),
        _field(_title, _autoTitle ?? 'Pulled irons'),
        _label('Note'),
        _field(_body, _aboutCourse ? 'Wind comes off the left, take one more club.' : 'What fixed it, and how it went after.', minLines: 3, maxLines: 6, maxLength: 1000),
      ],
    );
  }
}
