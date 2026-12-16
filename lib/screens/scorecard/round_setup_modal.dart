import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../onboarding/ob_style.dart';
import '../../widgets/folio/folio.dart';
import 'course_intel_screen.dart' show teeColor;
import '../../core/database/database.dart' as db;
import '../../core/utils/whs_engine.dart';
import '../../providers/app_providers.dart';
import '../../widgets/top_notification.dart';
import '../../core/utils/tee_rating.dart';

class RoundSetupModal extends ConsumerStatefulWidget {
  final int courseId;
  const RoundSetupModal({super.key, required this.courseId});

  static Future<void> show(BuildContext context, db.Course course, {bool isGroup = false}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => RoundSetupModal(courseId: course.id),
    );
  }

  @override
  ConsumerState<RoundSetupModal> createState() => _RoundSetupModalState();
}

class _RoundSetupModalState extends ConsumerState<RoundSetupModal> {
  String _format = '18 Holes';
  db.Tee? _selectedTee;
  List<db.Tee> _tees = [];
  bool _loading = true;
  int? _frontPar, _backPar;
  int? get _ninePar => _format == 'Front 9' ? _frontPar : _backPar;
  
  // Marker state
  db.Friend? _selectedMarker;
  String _manualMarkerName = '';
  final TextEditingController _markerNameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadTees();
  }

  Future<void> _loadTees() async {
    final database = ref.read(databaseProvider);
    // Shortest to longest, the same order as the Course page.
    final tees = [...await database.getTeesForCourse(widget.courseId)]..sort((a, b) => (a.yardage ?? 1 << 20).compareTo(b.yardage ?? 1 << 20));
    final holes = await database.getHolesForCourse(widget.courseId);
    int? sumPar(bool front) {
      final h = holes.where((h) => front ? h.holeNumber <= 9 : h.holeNumber > 9).toList();
      return h.length == 9 ? h.fold<int>(0, (a, x) => a + x.par) : null;
    }
    _frontPar = sumPar(true);
    _backPar = sumPar(false);
    setState(() {
      _tees = tees;
      if (tees.isNotEmpty) _selectedTee = _defaultTee(tees);
      _loading = false;
    });
  }

  /// The tees you played here last, else your preferred tees, else the shortest.
  db.Tee _defaultTee(List<db.Tee> tees) {
    final rounds = ref.read(roundsProvider).valueOrNull ?? const <db.Round>[];
    final here = rounds.where((r) => r.courseId == widget.courseId).toList()..sort((a, b) => b.playedAt.compareTo(a.playedAt));
    if (here.isNotEmpty) {
      final last = here.first;
      final byId = tees.where((t) => last.teeId != null && t.id == last.teeId).firstOrNull;
      final byName = tees.where((t) => last.tee.trim().isNotEmpty && t.name.toLowerCase() == last.tee.trim().toLowerCase()).firstOrNull;
      if (byId != null || byName != null) return byId ?? byName!;
    }
    final pref = ref.read(userProfileProvider).valueOrNull?.preferredTees?.toLowerCase().trim();
    return tees.where((t) => pref != null && pref.isNotEmpty && t.name.toLowerCase().contains(pref)).firstOrNull ?? tees.first;
  }

  @override
  void dispose() {
    _markerNameController.dispose();
    super.dispose();
  }

  int _calculateCH(double handicapIndex) {
    final t = _selectedTee;
    if (t == null) return 0;
    if (_format == '18 Holes') {
      return WHSEngine.calculateCourseHandicap(
        handicapIndex: handicapIndex,
        slopeRating: t.slopeRating,
        courseRating: t.courseRating,
        par: t.par ?? 72,
      );
    }
    final front = _format == 'Front 9';
    return WHSEngine.calculateNineHoleCourseHandicap(
      handicapIndex: handicapIndex,
      slopeRating: t.slopeRating,
      courseRating: t.courseRating,
      par: t.par ?? 72,
      nineSlopeRating: front ? t.slopeRatingFront : t.slopeRatingBack,
      nineCourseRating: front ? t.courseRatingFront : t.courseRatingBack,
      ninePar: _ninePar,
    );
  }

  void _play(double hIndex) {
    final markerName = _selectedMarker?.friendName ?? _manualMarkerName.trim();
    if (markerName.isEmpty) {
      TopNotification.showError(context, 'Add a marker so the round counts for your handicap.');
      return;
    }
    final ch = _calculateCH(hIndex);
    Navigator.pop(context);
    context.push('/scoring', extra: {
      'courseId': widget.courseId,
      'holesPlayed': _format == '18 Holes' ? 18 : (_format == 'Front 9' ? 9 : -9),
      'teeId': _selectedTee?.id,
      'courseHandicap': ch,
      'markerName': markerName,
      'markerId': _selectedMarker?.friendId,
    });
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final hIndex = profile?.handicap ?? 0.0;
    final courseName = ref.watch(coursesProvider).valueOrNull?.where((c) => c.id == widget.courseId).firstOrNull?.name ?? 'Your course';

    if (_loading) {
      return FoSheet(title: 'Round setup', subtitle: courseName, children: const [SizedBox(height: 200, child: Center(child: CupertinoActivityIndicator()))]);
    }
    final friends = ref.watch(friendsProvider).valueOrNull ?? const <db.Friend>[];
    final tee = _selectedTee;

    return FoSheet(
      title: 'Round setup',
      subtitle: courseName,
      footer: FoPill(
        label: 'Tee off',
        icon: LucideIcons.flag,
        background: Ob.lime,
        foreground: Ob.ink,
        onTap: _tees.isEmpty ? null : () => _play(hIndex),
      ),
      children: [
        FoSegmented<String>(
          options: const [('18 Holes', '18 holes'), ('Front 9', 'Front 9'), ('Back 9', 'Back 9')],
          selected: _format,
          onChanged: (v) => setState(() => _format = v),
        ),
        const SizedBox(height: 20),
        _label('Tees'),
        if (_tees.isEmpty)
          _card(child: Text('No tees set up for this course yet.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)))
        else
          for (final t in _tees) Padding(padding: const EdgeInsets.only(bottom: 8), child: _teeOption(t)),
        const SizedBox(height: 12),
        _card(
          child: Semantics(
            label: 'Course handicap ${_calculateCH(hIndex)}, from your ${hIndex.toStringAsFixed(1)} index${tee == null ? '' : ' on ${tee.name} tees'}',
            excludeSemantics: true,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Course handicap', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                  const SizedBox(height: 1),
                  Text(
                    'From your ${hIndex.toStringAsFixed(1)} index${tee == null ? '' : ' on ${tee.name} tees'}',
                    style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Text('${_calculateCH(hIndex)}', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34)),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        _label('Marker'),
        if (friends.isNotEmpty) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final f in friends)
              Semantics(
                button: true,
                selected: _selectedMarker?.friendId == f.friendId,
                child: GestureDetector(
                  onTap: () => setState(() {
                    _selectedMarker = _selectedMarker?.friendId == f.friendId ? null : f;
                    _manualMarkerName = '';
                    _markerNameController.clear();
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _selectedMarker?.friendId == f.friendId ? Ob.lime : Fo.sheetCard,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      f.friendName ?? 'Friend',
                      style: Fo.t(15, weight: FontWeight.w600, color: _selectedMarker?.friendId == f.friendId ? Ob.ink : Ob.cream),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 8),
        ],
        if (_selectedMarker == null)
          Container(
            decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(12)),
            child: TextField(
              controller: _markerNameController,
              cursorColor: Ob.lime,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              style: Fo.t(17, height: 22 / 17),
              decoration: InputDecoration(
                isCollapsed: true,
                // Fills the 48pt box, so a tap anywhere in it focuses the field.
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                border: InputBorder.none,
                filled: false,
                hintText: friends.isEmpty ? 'Marker’s name' : 'Or type their name',
                hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
              ),
              onChanged: (v) => _manualMarkerName = v,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text('Your marker signs off the card so it counts for WHS.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ),
      ],
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Semantics(header: true, child: Text(text, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17))),
      );

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(16)),
        child: child,
      );

  Widget _teeOption(db.Tee t) {
    final on = _selectedTee?.id == t.id;
    final yards = t.yardage == null ? null : '${NumberFormat.decimalPattern('en').format(t.yardage)} yd';
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      button: true,
      label: '${t.name} tees, rating ${t.courseRating.toStringAsFixed(1)}, slope ${t.slopeRating}${yards == null ? '' : ', $yards'}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _selectedTee = t);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.fromLTRB(10, 8, 16, 8),
          decoration: BoxDecoration(
            color: Fo.sheetCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? Ob.lime : Colors.transparent, width: 2),
          ),
          child: Row(children: [
            SizedBox(
              width: 30,
              height: 30,
              child: Center(
                child: Container(width: 14, height: 14, decoration: BoxDecoration(color: teeColor(t.name), shape: BoxShape.circle, border: Border.all(color: Fo.sep))),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.name, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                if (t.hasPublishedRating) ...[
                  const SizedBox(height: 1),
                  Text('Rating ${t.courseRating.toStringAsFixed(1)} · Slope ${t.slopeRating}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ],
              ]),
            ),
            if (yards != null) ...[const SizedBox(width: 10), Text(yards, style: Fo.t(17, height: 22 / 17))],
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? Ob.lime : Colors.transparent,
                border: on ? null : Border.all(color: Fo.track, width: 2),
              ),
              child: on ? Icon(LucideIcons.check, size: 15, color: Ob.ink) : null,
            ),
          ]),
        ),
      ),
    );
  }
}
