import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:drift/drift.dart' as drift;
import 'package:uuid/uuid.dart';
import '../onboarding/ob_style.dart';
import '../../providers/app_providers.dart';
import '../../core/database/database.dart';
import '../../core/utils/whs_engine.dart';
import '../../core/models/achievement_model.dart';
import '../../widgets/achievement_dialog.dart';
import '../../widgets/top_notification.dart';
import '../../widgets/certification_signature_dialog.dart';
import '../../widgets/folio/folio.dart';

class ScoringScreen extends ConsumerStatefulWidget {
  final int courseId;
  final int holesPlayed;
  final int? teeId;
  final int courseHandicap;
  final String? markerName;
  final String? markerId;

  const ScoringScreen({
    super.key,
    required this.courseId,
    required this.holesPlayed,
    this.teeId,
    required this.courseHandicap,
    this.markerName,
    this.markerId,
  });

  @override
  ConsumerState<ScoringScreen> createState() => _ScoringScreenState();
}

class _ScoringScreenState extends ConsumerState<ScoringScreen> {
  late PageController _pageController;
  int _currentHoleIndex = 0;
  
  // State for the round
  Course? _course;
  List<CourseHole> _masterHoles = [];
  /// Nine-hole stroke index per active hole; null for 18-hole rounds.
  List<int>? _nineHoleSI;

  bool get _isNineHoleRound => widget.holesPlayed.abs() == 9;
  List<int> _holeScores = [];
  
  // Advanced Stats
  List<int?> _holePutts = [];
  List<String?> _holeFairways = [];
  List<int?> _holePenalties = [];
  /// null until the golfer says; stats treat null as "not recorded", not a miss.
  List<bool?> _holeGIRs = [];

  
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _loadCourseData();
  }

  Future<void> _loadCourseData() async {
    final db = ref.read(databaseProvider);
    final course = await db.getCourse(widget.courseId);
    final holes = await db.getHolesForCourse(widget.courseId, teeId: widget.teeId);
    
    // Handle Front 9 vs Back 9 vs 18
    List<CourseHole> activeHoles = [];
    if (widget.holesPlayed == 9) {
      activeHoles = holes.where((h) => h.holeNumber <= 9).toList();
    } else if (widget.holesPlayed == -9) {
      activeHoles = holes.where((h) => h.holeNumber > 9).toList();
    } else {
      activeHoles = holes; 
    }

    // Fallback if no holes in DB
    if (activeHoles.isEmpty) {
       int startNum = widget.holesPlayed == -9 ? 10 : 1;
       activeHoles = List.generate(widget.holesPlayed.abs(), (i) => CourseHole(
         id: i, 
         courseId: widget.courseId, 
         holeNumber: startNum + i, 
         par: 4,
         handicapIndex: i + 1
       ));
    }

    setState(() {
      _course = course;
      _masterHoles = activeHoles;
      _nineHoleSI = _isNineHoleRound
          ? WHSEngine.nineHoleStrokeIndexes(
              activeHoles.map((h) => h.nineHoleIndex).toList(),
              activeHoles.map((h) => h.handicapIndex).toList(),
            )
          : null;
      _holeScores = List.filled(activeHoles.length, 0); // Initialize with 0 for unplayed
      _holePutts = List.filled(activeHoles.length, null);
      _holeFairways = List.filled(activeHoles.length, null);
      _holePenalties = List.filled(activeHoles.length, null);
      _holeGIRs = List<bool?>.filled(activeHoles.length, null);

      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  int _calculateESCCap(int holeIndex) {
    final hole = _masterHoles[holeIndex];
    final nineSI = _nineHoleSI;
    if (nineSI != null) {
      return WHSEngine.calculateESCCapNine(hole.par, widget.courseHandicap, nineSI[holeIndex]);
    }
    return WHSEngine.calculateESCCap(
      hole.par, 
      widget.courseHandicap, 
      hole.handicapIndex ?? (holeIndex + 1)
    );
  }

  Future<void> _finishRound({bool useForAnalytics = true}) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      final db = ref.read(databaseProvider);
      final user = ref.read(authStateProvider).valueOrNull;
      
      if (useForAnalytics) {
        final profile = ref.read(userProfileProvider).valueOrNull;
        final playerName = profile?.name ?? 'Player';
        final markerName = widget.markerName ?? 'Marker';

        final certified = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogCtx) => CertificationSignatureDialog(
            playerName: playerName,
            markerName: markerName,
          ),
        );

        if (certified != true) {
          setState(() => _isSaving = false);
          return;
        }
      }

      // 1. Calculate ESC Adjusted Gross Score
      int adjustedGross = 0;
      for (int i = 0; i < _holeScores.length; i++) {
        final cap = _calculateESCCap(i);
        adjustedGross += _holeScores[i] > cap ? cap : _holeScores[i];
      }

      // 2. Fetch Tee Ratings for Differential
      double cRating = 72.0;
      int sRating = 113;
      double? specificCR;
      int? specificSlope;
      String teeName = '';

      if (widget.teeId != null) {
        final tees = await db.getTeesForCourse(widget.courseId);
        final matches = tees.where((t) => t.id == widget.teeId);
        
        if (matches.isNotEmpty) {
          final selectedTee = matches.first;
          teeName = selectedTee.name;
          cRating = selectedTee.courseRating;
          sRating = selectedTee.slopeRating;
          
          final isFront9 = widget.holesPlayed == 9;
          specificCR = isFront9 ? selectedTee.courseRatingFront : selectedTee.courseRatingBack;
          specificSlope = isFront9 ? selectedTee.slopeRatingFront : selectedTee.slopeRatingBack;
        }
      }

      // FIX: Calculate coursePar from the ACTUAL holes played, not the tee's 18-hole par.
      // This fixes the "-37 To Par" bug for 9-hole rounds.
      // An early finish counts only the holes that have a score, so par and
      // "to par" match what was played (not -30 for nine holes of a par 72).
      final scored = [for (var i = 0; i < _holeScores.length; i++) if (_holeScores[i] > 0) i];
      final int actualCoursePar = useForAnalytics
          ? _masterHoles.map((h) => h.par).reduce((a, b) => a + b)
          : scored.fold<int>(0, (a, i) => a + _masterHoles[i].par);

      // 3. Calculate Differential
      final handicapStatus = ref.read(handicapProvider).valueOrNull;
      final playerHI = handicapStatus?.currentIndex ?? 36.0;

      double differential;
      if (widget.holesPlayed.abs() == 9) {
        // WHS 2024: Use specific 9-hole ratings if available, otherwise fallback to half of 18-hole
        final nineHoleCR = specificCR ?? (cRating / 2);
        final nineHoleSlope = specificSlope ?? sRating;
        
        differential = WHSEngine.calculate9HoleTotalDifferential(
          nineHoleAdjustedGrossScore: adjustedGross,
          nineHoleCourseRating: nineHoleCR,
          nineHoleSlopeRating: nineHoleSlope,
          playerHandicapIndex: playerHI,
        );
      } else {
        differential = WHSEngine.calculateScoreDifferential(
          adjustedGrossScore: adjustedGross, 
          courseRating: cRating, 
          slopeRating: sRating
        );
      }

      final int playedHolesCount = useForAnalytics ? _holeScores.length : scored.length;
      final totalScore = _holeScores.fold<int>(0, (a, b) => a + b);
      final supabaseId = const Uuid().v4();


      // FIX: Calculate front9/back9 scores for ALL round types (not just 9-hole)
      final allScored = !_holeScores.contains(0);
      int? front9 = widget.holesPlayed == 9 && allScored ? totalScore : null;
      int? back9 = widget.holesPlayed == -9 && allScored ? totalScore : null;
      if (widget.holesPlayed.abs() == 18) {
        // A nine's total is only real when every hole of it has a score;
        // otherwise three holes of 13 look like a sub-par front nine.
        int? nine(bool front) {
          final idx = [for (var i = 0; i < _holeScores.length; i++) if ((_masterHoles[i].holeNumber <= 9) == front) i];
          if (idx.length != 9 || idx.any((i) => _holeScores[i] == 0)) return null;
          return idx.fold<int>(0, (a, i) => a + _holeScores[i]);
        }
        front9 = nine(true);
        back9 = nine(false);
      }

      // Capture current HI as handicapBefore for WHS tracking
      final double? handicapBefore = handicapStatus?.currentIndex;

      // 4. Save Round
      final roundId = await db.into(db.rounds).insert(
        RoundsCompanion.insert(
          supabaseId: drift.Value(supabaseId),
          courseId: widget.courseId,
          useForAnalytics: drift.Value(useForAnalytics),
          teeId: drift.Value(widget.teeId),
          tee: drift.Value(teeName),
          courseName: drift.Value(_course?.name ?? 'Unknown'),
          holesPlayed: drift.Value(useForAnalytics ? widget.holesPlayed.abs() : playedHolesCount),
          totalScore: totalScore,
          totalNet: drift.Value(totalScore - widget.courseHandicap),
          adjustedGrossScore: drift.Value(adjustedGross),
          coursePar: actualCoursePar,
          scoreVsPar: totalScore - actualCoursePar,
          scoreDifferential: drift.Value(differential),
          handicapBefore: drift.Value(handicapBefore),
          front9Score: drift.Value(front9),
          back9Score: drift.Value(back9),
          playedAt: drift.Value(DateTime.now()),
          userId: drift.Value(user?.uid),
        ),
      );

      // 5. Save Hole Scores
      final List<HoleScoresCompanion> holeCompanions = [];
      
      for (int i = 0; i < _holeScores.length; i++) {
        holeCompanions.add(HoleScoresCompanion.insert(
          roundId: roundId,
          holeNumber: _masterHoles[i].holeNumber,
          par: _masterHoles[i].par,
          score: _holeScores[i], // 0 = not played
          putts: drift.Value(_holePutts[i]),
          fairwayHit: drift.Value(_holeFairways[i]),
          penalties: drift.Value(_holePenalties[i]),
          gir: drift.Value(_holeGIRs[i]),
        ));
      }
      await db.insertHoleScores(holeCompanions);


      // 6. Refresh UI & Sync
      ref.invalidate(roundsProvider);
      
      // Check achievements and show dialogs
      List<Achievement> newlyEarned = [];
      if (user != null) {
        newlyEarned = await ref.read(achievementServiceProvider).checkAllAchievements(user.id);
      }

      // Sync in background
      Future.microtask(() async {
        final savedRound = await db.getRound(roundId);
        final savedHoles = await db.getHoleScoresForRound(roundId);
        await ref.read(syncServiceProvider).syncRound(savedRound, savedHoles);
      });

      if (!mounted) return;

      // Show achievement dialogs sequentially
      for (var achievement in newlyEarned) {
        if (mounted) {
          await AchievementDialog.show(context, achievement);
        }
      }

      // Prompt for round notes
      if (mounted) {
        final notes = await _showNotesPrompt();
        if (notes != null && notes.isNotEmpty) {
          await (db.update(db.rounds)..where((r) => r.id.equals(roundId))).write(
            RoundsCompanion(notes: drift.Value(notes)),
          );
        }
      }

      if (mounted) {
        context.go('/');
        TopNotification.showSuccess(context, 'Round saved! WHS Differential calculated.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        TopNotification.showError(context, 'Error: $e');
      }
    }
  }

  /// Relative-to-par over the holes that have a score so far.
  (int strokes, int toPar, int played) _running() {
    var strokes = 0, par = 0, played = 0;
    for (var i = 0; i < _holeScores.length; i++) {
      if (_holeScores[i] == 0) continue;
      strokes += _holeScores[i];
      par += _masterHoles[i].par;
      played++;
    }
    return (strokes, strokes - par, played);
  }

  static String toParLabel(int toPar) => toPar == 0 ? 'E' : (toPar > 0 ? '+$toPar' : '$toPar');

  // Score colours from the mock: under par green, bogey blue, worse orange.
  static const _eagle = ObColor(Color(0xFFB7791F), Color(0xFFFFD60A));
  static const _birdie = ObColor(Color(0xFF15803D), Color(0xFF30D158));
  static const _bogey = ObColor(Color(0xFF007AFF), Color(0xFF0A84FF));
  static const _worse = ObColor(Color(0xFFC2410C), Color(0xFFFF7A45));

  Color _scoreColor(int score, int par) {
    if (score == 0) return Fo.sec;
    if (score <= par - 2) return _eagle;
    if (score == par - 1) return _birdie;
    if (score == par) return Ob.cream;
    if (score == par + 1) return _bogey;
    return _worse;
  }

  String _scoreName(int score, int par) {
    if (score == 0) return 'Tap + to start at par';
    if (score == 1) return 'Hole in one!';
    return switch (score - par) {
      <= -3 => 'Albatross',
      -2 => 'Eagle',
      -1 => 'Birdie',
      0 => 'Par',
      1 => 'Bogey',
      2 => 'Double bogey',
      3 => 'Triple bogey',
      _ => '+${score - par}',
    };
  }

  /// Neighbouring holes slide; a jump from the scorecard lands straight on the
  /// hole. Sliding past many pages let the current hole settle on one the
  /// screen had passed, so + scored the wrong hole.
  void _goTo(int i) {
    if (i == _currentHoleIndex) return;
    final far = (i - _currentHoleIndex).abs() > 1;
    setState(() => _currentHoleIndex = i);
    if (far) {
      _pageController.jumpToPage(i);
    } else {
      _pageController.animateToPage(i, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Scaffold(backgroundColor: Ob.bg, body: Center(child: CupertinoActivityIndicator()));
    final (strokes, toPar, played) = _running();
    final i = _currentHoleIndex;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            _header(strokes, toPar, played),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                onPageChanged: (idx) => setState(() => _currentHoleIndex = idx),
                itemCount: _holeScores.length,
                itemBuilder: (context, index) => _holeView(index),
              ),
            ),
            _controls(i),
          ]),
        ),
      ),
    );
  }

  Widget _circle(IconData icon, String label, VoidCallback onTap) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: FoPress(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: Ob.cardFill, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: Ob.cream),
          ),
        ),
      );

  Widget _header(int strokes, int toPar, int played) {
    final sub = played == 0 ? 'You get ${widget.courseHandicap} strokes' : '${toParLabel(toPar)} through $played';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(children: [
        _circle(LucideIcons.x, 'Quit round', _showQuitDialog),
        const SizedBox(width: 12),
        Expanded(
          child: Semantics(
            button: true,
            label: '${_course?.name ?? 'Course'}, $sub. Open the scorecard',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _showScorecard,
              child: Column(children: [
                Text(_course?.name ?? 'Course', maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
                const SizedBox(height: 1),
                Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Semantics(
          button: true,
          label: 'Finish round early',
          excludeSemantics: true,
          child: FoPress(
            onTap: _showFinishEarlyDialog,
            child: Container(
              width: 80,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
              child: Text('Finish', style: Fo.t(15, weight: FontWeight.w600)),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _holeView(int index) {
    final hole = _masterHoles[index];
    final score = _holeScores[index];
    final si = _nineHoleSI != null && index < _nineHoleSI!.length ? _nineHoleSI![index] : hole.handicapIndex;
    final meta = ['Par ${hole.par}', if ((hole.distance ?? 0) > 0) '${hole.distance} yd', if (si != null) 'Stroke index $si'].join(' · ');
    final name = _scoreName(score, hole.par);

    // Scrolls only when the text is too big to fit (largest text sizes, small phones).
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 16),
      child: Column(children: [
        Semantics(header: true, child: Text('Hole ${hole.holeNumber}', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
        const SizedBox(height: 4),
        Text(meta, textAlign: TextAlign.center, style: Fo.t(17, color: Fo.sec, height: 22 / 17)),
        const SizedBox(height: 18),
        Semantics(
          liveRegion: true,
          label: score == 0 ? 'No score yet' : 'Score $score, $name',
          excludeSemantics: true,
          child: Column(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(a), child: c)),
              child: Text(
                // Before the first tap, par shows faded: + makes it your score.
                score == 0 ? '${hole.par}' : '$score',
                key: ValueKey(score),
                style: Fo.t(136, weight: FontWeight.w700, height: 1, spacing: -4, color: score == 0 ? Fo.sec.withValues(alpha: .35) : Ob.cream),
              ),
            ),
            const SizedBox(height: 4),
            Text(name, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17, color: _scoreColor(score, hole.par))),
          ]),
        ),
        const SizedBox(height: 14),
        _moreStatsLink(index),
      ]),
    );
  }

  /// Fairway, green and penalties live in a sheet, so the hole stays calm.
  Widget _moreStatsLink(int index) {
    final par3 = _masterHoles[index].par == 3;
    final parts = <String>[
      if (!par3 && _holeFairways[index] != null) _holeFairways[index] == 'Hit' ? 'Fairway hit' : 'Missed ${_holeFairways[index]!.toLowerCase()}',
      if (_holeGIRs[index] != null) _holeGIRs[index]! ? 'Green in regulation' : 'Missed the green',
      if ((_holePenalties[index] ?? 0) > 0) '${_holePenalties[index]} penalt${_holePenalties[index] == 1 ? 'y' : 'ies'}',
    ];
    final label = parts.isEmpty ? (par3 ? 'Add green, penalties' : 'Add fairway, green, penalties') : parts.join(' · ');
    return Semantics(
      button: true,
      label: parts.isEmpty ? label : 'Hole stats: $label. Edit',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _showHoleStats(index),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(label, textAlign: TextAlign.center, style: Fo.t(15, weight: FontWeight.w500, color: Fo.green))),
            const SizedBox(width: 2),
            Icon(LucideIcons.chevronRight, size: 16, color: Fo.green),
          ]),
        ),
      ),
    );
  }

  Widget _controls(int i) {
    final isLast = i == _holeScores.length - 1;
    final hole = _masterHoles[i];
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, mq.padding.bottom > 0 ? mq.padding.bottom : 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
          child: Row(children: [
            Expanded(child: Text('Putts', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17))),
            for (var n = 0; n <= 4; n++) ...[
              if (n > 0) const SizedBox(width: 8),
              _puttChoice(i, n),
            ],
          ]),
        ),
        Row(children: [
          Expanded(
            child: _bigButton(
              icon: LucideIcons.minus,
              label: 'One stroke less',
              background: Ob.cardFill,
              foreground: Ob.cream,
              onTap: () {
                if (_holeScores[i] == 0) return;
                _updateScore(-1, i);
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _bigButton(
              icon: LucideIcons.plus,
              label: 'One stroke more',
              background: Ob.lime,
              foreground: Ob.ink,
              onTap: () {
                if (_holeScores[i] == 0) {
                  setState(() => _holeScores[i] = hole.par);
                  HapticFeedback.lightImpact();
                } else {
                  _updateScore(1, i);
                }
              },
            ),
          ),
        ]),
        const SizedBox(height: 12),
        if (isLast)
          FoPill(
            label: _isSaving ? 'Saving…' : 'Finish round',
            icon: _isSaving ? null : LucideIcons.check,
            height: 56,
            background: Ob.lime,
            foreground: Ob.ink,
            onTap: _isSaving ? null : _finishFullRound,
          )
        else
          Semantics(
            button: true,
            label: 'Next hole, hole ${_masterHoles[i + 1].holeNumber}',
            excludeSemantics: true,
            child: FoPress(
              onTap: () => _goTo(i + 1),
              child: Container(
                height: 56,
                decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(28)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('Next hole', style: Fo.t(17, weight: FontWeight.w600, color: Fo.green)),
                  const SizedBox(width: 6),
                  Icon(LucideIcons.chevronRight, size: 20, color: Fo.green),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _puttChoice(int i, int n) {
    final on = _holePutts[i] == n;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      button: true,
      label: '$n putt${n == 1 ? '' : 's'}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _holePutts[i] = on ? null : n);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? Ob.cream : Ob.cardFill, shape: BoxShape.circle),
          child: Text('$n', style: Fo.t(17, weight: FontWeight.w600, color: on ? Ob.bg : Ob.cream)),
        ),
      ),
    );
  }

  Widget _bigButton({required IconData icon, required String label, required Color background, required Color foreground, required VoidCallback onTap}) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: FoPress(
          onTap: onTap,
          child: Container(
            height: 72,
            decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(36)),
            child: Icon(icon, size: 30, color: foreground),
          ),
        ),
      );

  void _updateScore(int delta, int index) {
    setState(() {
      final newScore = _holeScores[index] + delta;
      if (newScore >= 1) _holeScores[index] = newScore;
    });
    HapticFeedback.lightImpact();
  }

  Future<void> _showHoleStats(int index) {
    final hole = _masterHoles[index];
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void set(VoidCallback f) {
            setState(f);
            setSheet(() {});
          }

          Widget label(String t) => Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Semantics(header: true, child: Text(t, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17))),
              );
          return FoSheet(
            title: 'Hole ${hole.holeNumber}',
            subtitle: 'Par ${hole.par} · for your stats',
            footer: FoPill(label: 'Done', background: Ob.lime, foreground: Ob.ink, onTap: () => Navigator.pop(ctx)),
            children: [
              if (hole.par != 3) ...[
                label('Fairway'),
                FoSegmented<String?>(
                  options: const [('Left', 'Left'), ('Hit', 'Hit'), ('Right', 'Right')],
                  selected: _holeFairways[index],
                  onChanged: (v) => set(() => _holeFairways[index] = v),
                ),
                const SizedBox(height: 20),
              ],
              label('Green in regulation'),
              FoSegmented<bool?>(
                options: const [(true, 'Yes'), (false, 'No')],
                selected: _holeGIRs[index],
                onChanged: (v) => set(() => _holeGIRs[index] = v),
              ),
              const SizedBox(height: 20),
              label('Penalties'),
              FoSegmented<int?>(
                options: const [(0, 'None'), (1, '1'), (2, '2'), (3, '3')],
                selected: _holePenalties[index],
                onChanged: (v) => set(() => _holePenalties[index] = v),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showScorecard() {
    final (strokes, toPar, played) = _running();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Scorecard',
        subtitle: played == 0 ? 'No holes scored yet' : '$strokes strokes · ${toParLabel(toPar)} through $played',
        children: [
          FoList(
            color: Fo.sheetCard,
            [
              for (var i = 0; i < _masterHoles.length; i++)
                FoRow(
                  'Par ${_masterHoles[i].par}',
                  leading: SizedBox(
                    width: 30,
                    child: Text(
                      '${_masterHoles[i].holeNumber}',
                      textAlign: TextAlign.center,
                      style: Fo.t(17, weight: FontWeight.w700, color: i == _currentHoleIndex ? Fo.green : Fo.sec),
                    ),
                  ),
                  value: _holeScores[i] == 0 ? '–' : '${_holeScores[i]}',
                  semanticLabel: 'Hole ${_masterHoles[i].holeNumber}, par ${_masterHoles[i].par}, ${_holeScores[i] == 0 ? 'no score yet' : 'scored ${_holeScores[i]}'}. Go to this hole',
                  onTap: () {
                    Navigator.pop(ctx);
                    _goTo(i);
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  static const _destructive = ObColor(Color(0xFFDC2626), Color(0xFFFF453A));

  Widget _body(String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(text, style: Fo.t(17, height: 22 / 17)),
      );

  /// Two buttons side by side: the quiet choice, then the main one.
  Widget _twoButtons(BuildContext ctx, {required String quiet, required VoidCallback onQuiet, required String main, required VoidCallback onMain, bool destructive = false}) =>
      Row(children: [
        Expanded(child: FoPill(label: quiet, background: Fo.tint, foreground: Fo.green, onTap: onQuiet)),
        const SizedBox(width: 10),
        Expanded(
          child: FoPill(
            label: main,
            background: destructive ? Fo.fill : Ob.lime,
            foreground: destructive ? _destructive : Ob.ink,
            onTap: onMain,
          ),
        ),
      ]);

  Future<T?> _sheet<T>(Widget Function(BuildContext ctx) builder) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: builder,
      );

  Future<String?> _showNotesPrompt() async {
    final controller = TextEditingController();
    try {
      return await _sheet<String>(
        (ctx) => FoSheet(
          title: 'Any notes on the round?',
          subtitle: 'Optional. You’ll see them on the round later.',
          footer: _twoButtons(ctx, quiet: 'Skip', onQuiet: () => Navigator.pop(ctx), main: 'Save notes', onMain: () => Navigator.pop(ctx, controller.text)),
          children: [
            Container(
              decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(12)),
              child: TextField(
                controller: controller,
                maxLines: 4,
                minLines: 3,
                cursorColor: Ob.lime,
                textCapitalization: TextCapitalization.sentences,
                style: Fo.t(17, height: 22 / 17),
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.all(16),
                  hintText: 'Driving was strong, putting let me down…',
                  hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
                ),
              ),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  /// Finish early: what gets saved, and that it won't count for the handicap.
  Future<void> _showFinishEarlyDialog() async {
    final (strokes, toPar, played) = _running();
    final total = _holeScores.length;

    if (played == 0) {
      final leave = await _sheet<bool>(
        (ctx) => FoSheet(
          title: 'Finish early?',
          footer: _twoButtons(ctx, quiet: 'Keep playing', onQuiet: () => Navigator.pop(ctx, false), main: 'Leave round', onMain: () => Navigator.pop(ctx, true), destructive: true),
          children: [_body('You haven’t scored a hole yet, so there’s nothing to save.')],
        ),
      );
      if (leave == true && mounted) Navigator.pop(context);
      return;
    }

    // "Front nine" or "Back nine" when exactly those holes are scored.
    final scoredNumbers = [for (var i = 0; i < total; i++) if (_holeScores[i] > 0) _masterHoles[i].holeNumber];
    final front = scoredNumbers.length == 9 && scoredNumbers.every((n) => n <= 9);
    final back = scoredNumbers.length == 9 && scoredNumbers.every((n) => n >= 10);
    final what = front ? 'Front nine' : (back ? 'Back nine' : 'Strokes');

    final ok = await _sheet<bool>(
      (ctx) => FoSheet(
        title: 'Finish early?',
        footer: _twoButtons(ctx, quiet: 'Keep playing', onQuiet: () => Navigator.pop(ctx, false), main: 'Finish and save', onMain: () => Navigator.pop(ctx, true)),
        children: [
          _body('Your $played score${played == 1 ? ' is' : 's are'} saved, but a round with holes missing won’t count toward your handicap or stats.'),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(16)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _figure('$played of $total', 'Holes scored')),
              const SizedBox(width: 12),
              Expanded(child: _figure('$strokes', '$what, ${toParLabel(toPar)}')),
            ]),
          ),
        ],
      ),
    );
    if (ok == true) _finishRound(useForAnalytics: false);
  }

  Widget _figure(String value, String label) => Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: Fo.t(22, weight: FontWeight.w600, height: 28 / 22)),
          const SizedBox(height: 1),
          Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ]),
      );

  /// Finish round on the last hole. A handicap round needs every hole, so
  /// missing ones are named first instead of being saved as zeros.
  Future<void> _finishFullRound() async {
    final missing = [for (var i = 0; i < _holeScores.length; i++) if (_holeScores[i] == 0) i];
    if (missing.isEmpty) return _finishRound(useForAnalytics: true);

    final numbers = missing.map((i) => _masterHoles[i].holeNumber).toList();
    final list = numbers.length <= 4
        ? (numbers.length == 1 ? '${numbers.first}' : '${numbers.take(numbers.length - 1).join(', ')} and ${numbers.last}')
        : '${numbers.take(3).join(', ')} and ${numbers.length - 3} more';
    final choice = await _sheet<String>(
      (ctx) => FoSheet(
        title: numbers.length == 1 ? 'Hole ${numbers.first} has no score' : '${numbers.length} holes have no score',
        footer: _twoButtons(ctx, quiet: 'Go to hole ${numbers.first}', onQuiet: () => Navigator.pop(ctx, 'go'), main: 'Finish early', onMain: () => Navigator.pop(ctx, 'early')),
        children: [
          _body('${numbers.length == 1 ? 'Hole' : 'Holes'} $list ${numbers.length == 1 ? 'needs' : 'need'} a score before the round can count for your handicap. Finish early to save it without counting.'),
        ],
      ),
    );
    if (choice == 'go') {
      _goTo(missing.first);
    } else if (choice == 'early') {
      _showFinishEarlyDialog();
    }
  }

  Future<void> _showQuitDialog() async {
    final ok = await _sheet<bool>(
      (ctx) => FoSheet(
        title: 'Quit this round?',
        footer: _twoButtons(ctx, quiet: 'Keep playing', onQuiet: () => Navigator.pop(ctx, false), main: 'Quit', onMain: () => Navigator.pop(ctx, true), destructive: true),
        children: [_body('Nothing from this round will be saved.')],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context);
  }
}
