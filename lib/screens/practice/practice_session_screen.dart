import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:uuid/uuid.dart';
import 'package:drift/drift.dart' as drift;
import 'package:go_router/go_router.dart';
import '../onboarding/ob_style.dart';
import '../../providers/app_providers.dart';
import '../../core/database/database.dart' as db;
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import 'caddie_orb_screen.dart';

/// Logging a range session: pick a club, set its carry and shape once, then
/// one tap per ball. Club, carry and shape stay until changed.
class PracticeSessionScreen extends ConsumerStatefulWidget {
  final int sessionId;
  final bool isVoice;
  const PracticeSessionScreen({super.key, required this.sessionId, this.isVoice = false});

  @override
  ConsumerState<PracticeSessionScreen> createState() => _PracticeSessionScreenState();
}

class _PracticeSessionScreenState extends ConsumerState<PracticeSessionScreen> {
  db.PracticeSession? _session;
  String? _drillName;
  List<db.DrillStep> _steps = [];
  int _currentStepIndex = 0;
  int _stepShotCount = 0;
  List<db.Club> _clubs = [];
  int? _selectedClubId;
  bool _isEnding = false;

  /// Every ball of this session, oldest first (also those from before a resume).
  final List<db.PracticeShot> _shots = [];

  /// Carry per club in the player's units, as set for this session.
  final Map<int, int> _carry = {};
  String _shape = 'Straight';

  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _loadData();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  bool get _metres => ref.read(unitFormatterProvider).units == 'Meters';

  Future<void> _loadData() async {
    final database = ref.read(databaseProvider);
    final session = await (database.select(database.practiceSessions)..where((s) => s.id.equals(widget.sessionId))).getSingleOrNull();
    if (session == null) return;
    final clubs = await (database.select(database.clubs)..where((c) => c.userId.equals(session.userId) & c.kind.equals('club'))).get();
    final shots = await (database.select(database.practiceShots)
          ..where((s) => s.sessionId.equals(widget.sessionId))
          ..orderBy([(s) => drift.OrderingTerm.asc(s.timestamp)]))
        .get();

    List<db.DrillStep> steps = [];
    String? drillName;
    if (session.drillId != null) {
      final drill = await (database.select(database.drills)..where((d) => d.id.equals(session.drillId!))).getSingleOrNull();
      steps = await (database.select(database.drillSteps)
            ..where((s) => s.drillId.equals(session.drillId!))
            ..orderBy([(t) => drift.OrderingTerm.asc(t.stepOrder)]))
          .get();
      drillName = drill?.name;
    } else if (session.coachDrillId != null) {
      final coachDrill = await ref.read(coachingServiceProvider).getSessionById(session.coachDrillId!);
      if (coachDrill != null) {
        drillName = coachDrill.name;
        final rawSteps = await ref.read(coachingServiceProvider).getDrillSteps(session.coachDrillId!);
        steps = rawSteps
            .map((s) => db.DrillStep(id: 0, drillId: 0, stepOrder: s['step_order'], instruction: s['instruction'], ballsRequired: s['balls_required']))
            .toList();
      }
    }

    if (!mounted) return;
    setState(() {
      _session = session;
      _drillName = drillName;
      _steps = steps;
      _clubs = clubs;
      _shots
        ..clear()
        ..addAll(shots);
      // Pick up where the last ball left off.
      _selectedClubId = shots.isNotEmpty && clubs.any((c) => c.id == shots.last.clubId) ? shots.last.clubId : clubs.firstOrNull?.id;
      if (shots.isNotEmpty && shots.last.shotShape != null && const ['Left', 'Straight', 'Right'].contains(shots.last.shotShape)) _shape = shots.last.shotShape!;
      _replaySteps();
    });
  }

  /// Works out the drill step from the balls already logged.
  void _replaySteps() {
    _currentStepIndex = 0;
    _stepShotCount = 0;
    for (var i = 0; i < _shots.length; i++) {
      if (_steps.isEmpty) break;
      _stepShotCount++;
      if (_stepShotCount >= _steps[_currentStepIndex].ballsRequired && _currentStepIndex < _steps.length - 1) {
        _currentStepIndex++;
        _stepShotCount = 0;
      }
    }
  }

  db.Club? get _club => _clubs.where((c) => c.id == _selectedClubId).firstOrNull;

  /// The bag's carry in the player's units, or null when the bag has none.
  int? _bagCarry(db.Club club) {
    final yd = club.averageDistance;
    if (yd == null || yd <= 0) return null;
    return (_metres ? yd * 0.9144 : yd).round();
  }

  int _carryFor(db.Club club) {
    final set = _carry[club.id];
    if (set != null) return set;
    final bag = _bagCarry(club);
    if (bag != null) return bag;
    // A starting guess by club type; the player sets it once with − and +.
    final t = club.type.toLowerCase();
    final yd = t.contains('driver')
        ? 230
        : t.contains('wood')
            ? 210
            : t.contains('hybrid')
                ? 190
                : t.contains('putter')
                    ? 10
                    : t.contains('wedge') || t == 'pw' || t == 'sw' || t == 'gw' || t == 'lw'
                        ? 100
                        : 150;
    return (_metres ? yd * 0.9144 : yd).round();
  }

  void _nudgeCarry(int by) {
    final club = _club;
    if (club == null) return;
    HapticFeedback.selectionClick();
    setState(() => _carry[club.id] = (_carryFor(club) + by).clamp(5, 400));
  }

  Future<void> _logShot(String quality, {double? distanceInUnits}) async {
    final club = _club;
    if (club == null) return;
    final database = ref.read(databaseProvider);
    final syncService = ref.read(syncServiceProvider);
    final formatter = ref.read(unitFormatterProvider);
    final distance = formatter.toYards(distanceInUnits ?? _carryFor(club).toDouble());

    HapticFeedback.mediumImpact();
    final shotId = await database.into(database.practiceShots).insert(db.PracticeShotsCompanion.insert(
          sessionId: widget.sessionId,
          supabaseId: drift.Value(const Uuid().v4()),
          clubId: club.id,
          quality: drift.Value(quality),
          distance: drift.Value(distance),
          // Typed sessions record the shape picked above the buttons.
          shotShape: drift.Value(widget.isVoice ? null : _shape),
          timestamp: drift.Value(DateTime.now()),
        ));
    final shot = await (database.select(database.practiceShots)..where((s) => s.id.equals(shotId))).getSingleOrNull();
    if (shot == null || !mounted) return;
    syncService.syncPracticeShot(shot).catchError((e) => debugPrint('Sync error: $e'));
    setState(() {
      _shots.add(shot);
      if (_steps.isNotEmpty) {
        _stepShotCount++;
        if (_stepShotCount >= _steps[_currentStepIndex].ballsRequired && _currentStepIndex < _steps.length - 1) {
          _currentStepIndex++;
          _stepShotCount = 0;
        }
      }
    });
    await (database.update(database.practiceSessions)..where((s) => s.id.equals(widget.sessionId)))
        .write(db.PracticeSessionsCompanion(totalBalls: drift.Value(_shots.length)));
  }

  Future<void> _undoLastShot() async {
    if (_shots.isEmpty) return;
    final last = _shots.last;
    final database = ref.read(databaseProvider);
    HapticFeedback.lightImpact();
    await (database.delete(database.practiceShots)..where((s) => s.id.equals(last.id))).go();
    if (!mounted) return;
    setState(() {
      _shots.removeLast();
      _replaySteps();
    });
    await (database.update(database.practiceSessions)..where((s) => s.id.equals(widget.sessionId)))
        .write(db.PracticeSessionsCompanion(totalBalls: drift.Value(_shots.length)));
  }

  Future<void> _endSession() async {
    if (_isEnding || _shots.isEmpty) return;
    setState(() => _isEnding = true);
    final database = ref.read(databaseProvider);
    await (database.update(database.practiceSessions)..where((s) => s.id.equals(widget.sessionId)))
        .write(db.PracticeSessionsCompanion(endTime: drift.Value(DateTime.now()), totalBalls: drift.Value(_shots.length)));
    final updated = await (database.select(database.practiceSessions)..where((s) => s.id.equals(widget.sessionId))).getSingleOrNull();
    if (updated != null) await ref.read(syncServiceProvider).syncPracticeSession(updated);
    if (mounted) context.pushReplacement('/practice/summary/${widget.sessionId}');
  }

  void _openCaddieOrb(String clubType) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.94,
        child: CaddieOrbScreen(
          preselectedClub: clubType,
          onShotSaved: (shotData) {
            final quality = shotData['quality']?.toString().toUpperCase() ?? 'GOOD';
            final distance = double.tryParse(shotData['distance']?.toString() ?? '');
            _logShot(quality, distanceInUnits: distance);
          },
        ),
      ),
    );
  }

  // ─── Page ──────────────────────────────────────────────────────────────

  static Color _qualityColor(String? q) => switch (q) {
        'GREAT' => Fo.green,
        'GOOD' => Fo.good,
        'OKAY' => Fo.okay,
        _ => Fo.destructive,
      };

  String _elapsed() {
    final start = _session?.startTime;
    if (start == null) return '0:00';
    final d = DateTime.now().difference(start);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) return '${d.inHours}:${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:$s';
    return '${d.inMinutes}:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_session == null) {
      return Scaffold(backgroundColor: Ob.bg, body: Center(child: CupertinoActivityIndicator(color: Fo.sec)));
    }
    final bottom = MediaQuery.of(context).padding.bottom;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(
          style: Fo.t(17),
          child: SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Stack(children: [
                  ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, kFoTopBarSpace + 6, 16, 16),
                    children: [
                      _header(),
                      const SizedBox(height: 22),
                      if (_steps.isNotEmpty) ...[_stepCard(), const SizedBox(height: 22)],
                      if (_clubs.isEmpty)
                        _noClubs()
                      else ...[
                        _clubChips(),
                        const SizedBox(height: 10),
                        _clubCard(),
                      ],
                    ],
                  ),
                  // Inside the SafeArea, so it sits 12 below the status bar.
                  _topBar(),
                ]),
              ),
              if (_clubs.isNotEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, bottom + 12),
                  child: widget.isVoice ? _voiceLogger() : _typedLogger(),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  /// Pinned over the list: back until the first ball, then undo; finishing
  /// is the way out.
  Widget _topBar() {
    final balls = _shots.length;
    return FoTopBar(
      showBack: false,
      middle: Align(
        alignment: Alignment.centerLeft,
        child: _shots.isEmpty
            ? FoRoundButton(LucideIcons.chevronLeft, 'Back to Range', () => context.pop())
            : FoRoundButton(LucideIcons.undo2, 'Undo last ball', _undoLastShot),
      ),
      actions: [
        Opacity(
          opacity: balls == 0 ? .4 : 1,
          child: SizedBox(
            width: 100,
            child: FoPill(
              label: _isEnding ? 'Saving…' : 'Finish',
              height: 44,
              background: Fo.green,
              foreground: Fo.onAccent,
              onTap: balls == 0 || _isEnding ? null : _endSession,
            ),
          ),
        ),
      ],
    );
  }

  Widget _header() {
    final location = _session!.locationName?.trim();
    final where = location == null || location.isEmpty ? 'Range session' : '$location range';
    final balls = _shots.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                header: true,
                child: Text(_drillName ?? 'Free practice', maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4)),
              ),
              const SizedBox(height: 2),
              Text('$where · ${_elapsed()}', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
          const SizedBox(width: 12),
          Semantics(
            label: '$balls ${balls == 1 ? 'ball' : 'balls'}',
            excludeSemantics: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('$balls', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              Text(balls == 1 ? 'ball' : 'balls', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ),
        ]),
      ),
    ]);
  }

  /// The drill's current step, in the slot the mock gives today's focus.
  Widget _stepCard() {
    final step = _steps[_currentStepIndex];
    final done = _currentStepIndex == _steps.length - 1 && _stepShotCount >= step.ballsRequired;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(LucideIcons.target, size: 22, color: Fo.green),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Step ${_currentStepIndex + 1} of ${_steps.length}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            Text(step.instruction, maxLines: 3, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
          ]),
        ),
        const SizedBox(width: 12),
        Text(done ? 'Done' : '${_stepShotCount.clamp(0, step.ballsRequired)}/${step.ballsRequired}', style: Fo.t(20, weight: FontWeight.w700, color: Fo.green, height: 25 / 20)),
      ]),
    );
  }

  Widget _clubChips() {
    final counts = <int, int>{};
    for (final s in _shots) {
      counts[s.clubId] = (counts[s.clubId] ?? 0) + 1;
    }
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: _clubs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final c = _clubs[i];
          final on = c.id == _selectedClubId;
          final n = counts[c.id] ?? 0;
          final fg = on ? Ob.bg : Ob.textBase.color!;
          return FoPress(
            onTap: () {
              setState(() => _selectedClubId = c.id);
              if (widget.isVoice) _openCaddieOrb(c.type);
            },
            label: '${c.type}${n > 0 ? ', $n balls' : ''}',
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(color: on ? Ob.textBase.color : Ob.cardFill, borderRadius: BorderRadius.circular(18)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(c.type, style: Fo.t(15, weight: on ? FontWeight.w600 : FontWeight.w500, color: fg)),
                if (n > 0) ...[
                  const SizedBox(width: 6),
                  Text('$n', style: Fo.t(13, weight: FontWeight.w500, color: fg.withValues(alpha: on ? .7 : .55))),
                ],
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _clubCard() {
    final club = _club!;
    final mine = _shots.where((s) => s.clubId == club.id).toList();
    final last = mine.length > 9 ? mine.sublist(mine.length - 9) : mine;
    final good = last.where((s) => s.quality == 'GREAT' || s.quality == 'GOOD').length;
    final carry = _carryFor(club);
    final bag = _bagCarry(club);
    final unit = _metres ? 'm' : 'yd';
    final carrySub = _carry[club.id] == null
        ? (bag != null ? 'From your bag' : 'A starting guess: set it with − and +')
        : (bag != null && carry == bag ? 'From your bag' : 'Set for this session');
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(
              last.isEmpty ? '${club.type} · no balls yet' : '${club.type} · last ${last.length} ${last.length == 1 ? 'ball' : 'balls'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Fo.t(15, color: Fo.sec, height: 20 / 15),
            ),
          ),
          if (last.isNotEmpty) Text('$good of ${last.length} good', style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
        ]),
        const SizedBox(height: 14),
        Semantics(
          label: last.isEmpty ? 'No balls with this club yet' : 'Last ${last.length} balls: ${last.map((s) => (s.quality ?? 'miss').toLowerCase()).join(', ')}',
          excludeSemantics: true,
          child: Row(children: [
            for (var i = 0; i < 9; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(color: i < last.length ? _qualityColor(last[i].quality) : Fo.track, borderRadius: BorderRadius.circular(4)),
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        Container(height: 1, color: Fo.sep),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Carry', style: Fo.t(17, height: 22 / 17)),
              Text(carrySub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ),
          _stepper(LucideIcons.minus, '5 $unit shorter', () => _nudgeCarry(-5)),
          SizedBox(
            width: 76,
            child: Semantics(
              label: 'Carry $carry $unit',
              excludeSemantics: true,
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '$carry', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)),
                  TextSpan(text: ' $unit', style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec)),
                ]),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          _stepper(LucideIcons.plus, '5 $unit longer', () => _nudgeCarry(5)),
        ]),
      ]),
    );
  }

  Widget _stepper(IconData icon, String label, VoidCallback onTap) => FoPress(
        onTap: onTap,
        label: label,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: Fo.fill, shape: BoxShape.circle),
          child: Icon(icon, size: 20, color: Ob.textBase.color),
        ),
      );

  Widget _typedLogger() {
    const qualities = [
      ('GREAT', 'Great', 'Pured it'),
      ('GOOD', 'Good', 'Solid'),
      ('OKAY', 'Okay', 'Thin or heavy'),
      ('MISS', 'Miss', 'Mishit'),
    ];
    Widget button((String, String, String) q) {
      final (code, label, sub) = q;
      final great = code == 'GREAT';
      final dark = ObAppearance.isDark;
      final bg = switch (code) {
        'GREAT' => Fo.green as Color,
        'GOOD' => (Fo.good as Color).withValues(alpha: .22),
        'OKAY' => (Fo.okay as Color).withValues(alpha: dark ? .22 : .20),
        _ => (Fo.destructive as Color).withValues(alpha: dark ? .22 : .14),
      };
      final fg = great ? Fo.onAccent as Color : Ob.textBase.color!;
      return Expanded(
        child: FoPress(
          onTap: () => _logShot(code),
          label: 'Log a $label ball',
          child: Container(
            height: 84,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(22)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(label, style: Fo.t(22, weight: FontWeight.w700, color: fg, height: 28 / 22)),
              const SizedBox(height: 2),
              Text(sub, style: Fo.t(13, color: fg.withValues(alpha: .8), height: 18 / 13)),
            ]),
          ),
        ),
      );
    }

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        label: 'Shape',
        child: FoSegmented<String>(
          options: const [('Left', 'Left'), ('Straight', 'Straight'), ('Right', 'Right')],
          selected: _shape,
          onChanged: (v) => setState(() => _shape = v),
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [button(qualities[0]), const SizedBox(width: 10), button(qualities[1])]),
      const SizedBox(height: 10),
      Row(children: [button(qualities[2]), const SizedBox(width: 10), button(qualities[3])]),
      const SizedBox(height: 10),
      Text(
        'One tap logs a ball. Club, carry and shape stay until you change them.',
        textAlign: TextAlign.center,
        style: Fo.t(13, color: Fo.sec, height: 18 / 13),
      ),
    ]);
  }

  Widget _voiceLogger() {
    final club = _club;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Hit, then tell Daniel how it went', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
        const SizedBox(height: 2),
        Text('He logs the club, carry and strike for you.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 14),
        FoPill(
          label: 'Talk to Daniel',
          icon: LucideIcons.mic,
          background: Fo.green,
          foreground: Fo.onAccent,
          onTap: club == null ? null : () => _openCaddieOrb(club.type),
        ),
      ]),
    );
  }

  Widget _noClubs() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Add your clubs first', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
        const SizedBox(height: 2),
        Text('Each ball is logged against a club, so the bag comes first.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 14),
        FoPill(
          label: 'Set up my bag',
          background: Fo.tint,
          foreground: Fo.green,
          onTap: () async {
            await context.push('/profile/bag');
            _loadData();
          },
        ),
      ]),
    );
  }
}
