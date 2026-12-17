import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../onboarding/ob_app.dart';
import '../onboarding/ob_forms.dart';
import '../onboarding/ob_style.dart';
import '../../providers/app_providers.dart';
import '../../core/database/database.dart' as db;
import '../../core/cloud/group_sync_service.dart';
import '../../widgets/top_notification.dart';
import '../../widgets/loading_spinner.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../providers/scorecard_scanner_provider.dart';
import 'package:intl/intl.dart';
import '../../core/utils/tee_rating.dart';

class CourseSelectScreen extends ConsumerStatefulWidget {
  const CourseSelectScreen({super.key, this.start});

  /// Opens straight into a mode from the Play tab: 'group' turns on Group
  /// round, 'join' opens Join a round.
  final String? start;
  @override
  ConsumerState<CourseSelectScreen> createState() => _CourseSelectScreenState();
}

class _CourseSelectScreenState extends ConsumerState<CourseSelectScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  String _search = '';
  bool isLoading = false;
  bool isGroupRound = false;

  @override
  void initState() {
    super.initState();
    isGroupRound = widget.start == 'group';
    if (widget.start == 'join') WidgetsBinding.instance.addPostFrameCallback((_) => _joinRound());
  }

  @override
  void dispose() {
    _searchController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _joinRound() async {
    final status = await Permission.camera.request();
    if (status.isGranted) {
      _showJoinRoundDialog();
    } else if (mounted) {
      TopNotification.showError(context, 'Camera permission is required to scan QR codes');
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Ob.bg,
      body: Stack(children: [
        GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          behavior: HitTestBehavior.translucent,
          child: ListView(
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(16, top + kFoTopBarSpace - 4, 16, 48),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Semantics(header: true, child: Text('Where are you playing?', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
              ),
              const SizedBox(height: 16),
              _searchField(),
              const SizedBox(height: 28),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: _quick(FoTone.pink, LucideIcons.scanLine, 'Scan a card', 'From a photo', false, _showScanScorecardWorkflow)),
                  const SizedBox(width: 10),
                  Expanded(child: _quick(FoTone.orange, LucideIcons.users, 'Group round', isGroupRound ? 'On · pick a course' : 'Score live', isGroupRound, () => setState(() => isGroupRound = !isGroupRound))),
                  const SizedBox(width: 10),
                  Expanded(child: _quick(FoTone.teal, LucideIcons.qrCode, 'Join a round', 'Scan or code', false, _joinRound)),
                ]),
              ),
              ..._buildCourseSections(ref),
            ],
          ),
        ),
        const FoTopBar(),
        if (isLoading) Container(color: Colors.black.withValues(alpha: 0.5), child: const LoadingSpinner(size: 80)),
      ]),
    );
  }

  /// iOS-style search field: a soft grey fill, no border.
  static const _fill = ObColor(Color(0x1F767680), Color(0x3D767680));

  Widget _searchField() {
    return Container(
      height: 36,
      decoration: BoxDecoration(color: _fill, borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        Icon(LucideIcons.search, size: 17, color: Fo.sec),
        const SizedBox(width: 6),
        Expanded(
          child: TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _search = v),
            cursorColor: Ob.lime,
            textInputAction: TextInputAction.search,
            style: Fo.t(17, height: 22 / 17),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              filled: false,
              hintText: 'Search Kenyan courses',
              hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
            ),
          ),
        ),
        if (_search.isNotEmpty)
          Semantics(
            button: true,
            label: 'Clear search',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _searchController.clear();
                _search = '';
              }),
              child: SizedBox(width: 32, height: 36, child: Icon(LucideIcons.circleX, size: 17, color: Fo.sec)),
            ),
          ),
      ]),
    );
  }

  Widget _quick(FoTone tone, IconData icon, String title, String sub, bool on, VoidCallback onTap) {
    return Semantics(
      selected: title == 'Group round' ? on : null,
      child: FoPress(
        onTap: onTap,
        label: '$title. $sub',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: on ? _tint : Ob.cardFill,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: on ? Ob.lime : Colors.transparent, width: 2),
          ),
          child: ExcludeSemantics(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                FoTile(tone, icon, size: 30, iconSize: 18),
                const Spacer(),
                if (on) Icon(LucideIcons.circleCheck, size: 18, color: Ob.lime),
              ]),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(title, maxLines: 1, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
              ),
              const SizedBox(height: 1),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: on ? Ob.lime : Fo.sec, height: 18 / 13)),
            ]),
          ),
        ),
      ),
    );
  }

  void _onCourseSelected(dynamic course) async {
    if (isGroupRound) {
      _CourseSetupModal.show(context, course, isGroup: true);
    } else {
      context.push('/scorecard/intel/${course.id}');
    }
  }

  void _showJoinRoundDialog() {
    showObSheet(
      context,
      (sheetContext) => ObSheet(
        title: 'Join a round',
        subtitle: 'Scan the QR on your friend\'s phone, or type the code.',
        height: MediaQuery.of(context).size.height * .8,
        child: DefaultTabController(
          length: 2,
          child: Column(children: [
            TabBar(
              tabs: const [Tab(text: 'Scan QR'), Tab(text: 'Type code')],
              labelColor: Ob.ink,
              unselectedLabelColor: Ob.creamA(.6),
              labelStyle: Ob.body(14, weight: FontWeight.w800),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              indicator: BoxDecoration(color: Ob.lime, borderRadius: BorderRadius.circular(999)),
            ),
            const SizedBox(height: 8),
            Expanded(child: TabBarView(children: [_buildQrScanner(), _buildCodeInput()])),
          ]),
        ),
      ),
    );
  }

  void _showScanScorecardWorkflow() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _ScanCoursePickerSheet(
        onCourseSelected: (course) {
          // Update scanning provider course
          ref.read(scorecardScannerProvider.notifier).reset();
          ref.read(scorecardScannerProvider.notifier).setCourse(course);
          Navigator.pop(sheetContext); // Close Course Picker sheet

          // Show Setup sheet
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (setupContext) => _ScanSetupSheet(
              course: course,
              onProceed: () {
                // Open camera screen
                context.push('/scanner/camera');
              },
            ),
          );
        },
      ),
    );
  }

  /// Brand green as a soft fill (light 11%, dark 18%).
  static const _tint = ObColor(Color(0x1C2E7D1F), Color(0x2E6BBF3A));

  List<Widget> _buildCourseSections(WidgetRef ref) {
    final coursesAsync = ref.watch(coursesProvider);
    final nearby = ref.watch(nearbyCoursesProvider).valueOrNull ?? const <CourseWithDistance>[];
    final recent = ref.watch(recentlyPlayedCoursesProvider).valueOrNull ?? const [];
    final rounds = ref.watch(roundsProvider).valueOrNull ?? const <db.Round>[];
    final homeId = ref.watch(userProfileProvider).valueOrNull?.homeCourseId;

    // When you last played each course.
    final lastPlayed = <int, DateTime>{};
    for (final r in rounds) {
      final seen = lastPlayed[r.courseId];
      if (seen == null || r.playedAt.isAfter(seen)) lastPlayed[r.courseId] = r.playedAt;
    }

    return coursesAsync.when(
      loading: () => [const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CupertinoActivityIndicator()))],
      error: (e, _) => [Padding(padding: const EdgeInsets.only(top: 40), child: Center(child: Text('Couldn’t load courses.', style: Fo.t(15, color: Fo.sec))))],
      data: (all) {
        String meta(db.Course c) => [if (c.location.trim().isNotEmpty) c.location.trim(), if (c.par18 != null) 'Par ${c.par18}', if (c.id == homeId) 'Home club'].join(' · ');

        if (_search.isNotEmpty) {
          final q = _search.toLowerCase();
          final hits = all.where((c) => c.name.toLowerCase().contains(q) || c.location.toLowerCase().contains(q)).toList();
          if (hits.isEmpty) return [const SizedBox(height: 28), _buildEmptyState()];
          return [
            _section('${hits.length} ${hits.length == 1 ? 'course' : 'courses'}', [for (final c in hits) _row(c, meta(c), null)]),
            _addCourseLink(),
          ];
        }

        final here = nearby.where((n) => n.distance < 500).firstOrNull;
        final km = {for (final n in nearby) n.course.id: n.distance};
        final recentIds = [for (final r in recent.take(3)) (r as dynamic).id as int].where((id) => id != here?.course.id).toList();
        final recents = [for (final id in recentIds) all.where((c) => c.id == id).firstOrNull].whereType<db.Course>().toList();
        final near = nearby.where((n) => n != here && !recentIds.contains(n.course.id)).take(5).map((n) => n.course).toList();
        final rest = all.where((c) => c.id != here?.course.id && !recentIds.contains(c.id) && !near.any((n) => n.id == c.id)).toList();

        return [
          if (here != null) ...[const SizedBox(height: 28), _hereCard(here.course, homeId == here.course.id)],
          if (recents.isNotEmpty)
            _section('Played lately', [
              for (final c in recents) _row(c, meta(c), lastPlayed[c.id] == null ? null : DateFormat('d MMM').format(lastPlayed[c.id]!)),
            ]),
          if (near.isNotEmpty) _section('Nearby', [for (final c in near) _row(c, meta(c), _distance(km[c.id]))]),
          _section(here == null && recents.isEmpty && near.isEmpty ? 'All courses' : 'Everywhere else', [for (final c in rest) _row(c, meta(c), _distance(km[c.id]))]),
          _addCourseLink(),
        ];
      },
    );
  }

  static String? _distance(double? d) {
    if (d == null) return null;
    return d < 1000 ? '${d.round()} m' : '${(d / 1000).toStringAsFixed(d < 10000 ? 1 : 0)} km';
  }

  FoRow _row(db.Course c, String meta, String? value) {
    // At a partner of the home club: the reciprocal fee and visits left.
    final partner = ref.watch(reciprocalCourseLineProvider((courseId: c.supabaseId, courseName: c.name)));
    final sub = [if (meta.isNotEmpty) meta, ?partner].join('\n');
    return FoRow(
        c.name,
        leading: FoCrest(c.name, size: 36, radius: 10),
        subtitle: sub.isEmpty ? null : sub,
        value: value,
        onTap: () => _onCourseSelected(c),
      );
  }

  Widget _section(String title, List<FoRow> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Semantics(header: true, child: Text(title, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
        ),
        FoList(rows),
      ]),
    );
  }

  Widget _addCourseLink() {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Center(
        child: Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => context.push('/courses/add'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Center(widthFactor: 1, child: Text('Can’t find your course? Add it', style: Fo.t(17, color: Ob.lime))),
            ),
          ),
        ),
      ),
    );
  }

  /// When GPS puts you on a course: play it in one tap.
  Widget _hereCard(db.Course c, bool home) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: Ob.lime, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text('You’re here', style: Fo.t(15, weight: FontWeight.w600, color: Ob.lime, height: 20 / 15)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          FoCrest(c.name, size: 56, radius: 14),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)),
              const SizedBox(height: 2),
              Text([if (c.par18 != null) 'Par ${c.par18}', if (home) 'Home club'].join(' · '), style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            flex: 13,
            child: FoPill(label: 'Play here', icon: LucideIcons.flag, background: Ob.lime, foreground: Ob.ink, onTap: () => _onCourseSelected(c)),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 10,
            child: FoPill(label: 'Course info', background: _tint, foreground: Ob.lime, onTap: () => context.push('/scorecard/intel/${c.id}')),
          ),
        ]),
      ]),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('No course called “$_search”', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
        const SizedBox(height: 4),
        Text('Check the spelling, or add it and it’s yours to score.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 16),
        FoPill(label: 'Add this course', icon: LucideIcons.plus, background: Ob.lime, foreground: Ob.ink, onTap: () => context.push('/courses/add')),
      ]),
    );
  }

  Widget _buildQrScanner() {
    return Column(children: [
      const SizedBox(height: 24),
      Container(
        width: 250,
        height: 250,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), border: Border.all(color: Ob.lime, width: 3)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(25),
          child: MobileScanner(
            onDetect: (capture) {
              for (final barcode in capture.barcodes) {
                final String? code = barcode.rawValue;
                if (code != null) {
                  _handleJoin(code.contains('/') ? code.split('/').last : code);
                  break;
                }
              }
            },
          ),
        ),
      ),
      const SizedBox(height: 20),
      Text('Line the QR up inside the frame', style: Ob.body(14, color: Ob.creamA(.6))),
    ]);
  }

  Widget _buildCodeInput() {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(children: [
        TextField(
          controller: _codeController,
          cursorColor: Ob.lime,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          style: Ob.display(34, color: Ob.cream).copyWith(letterSpacing: 6),
          decoration: obInput(null, hint: 'ABC123'),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ObButton(
            onPressed: () => _handleJoin(_codeController.text.trim()),
            child: Text('Join round', style: Ob.label(16, weight: FontWeight.w800)),
          ),
        ),
      ]),
    );
  }

  void _handleJoin(String code) async {
    setState(() => isLoading = true);
    
    try {
      final query = await Supabase.instance.client
          .from('GroupRound')
          .select('id, courseId')
          .eq('roundCode', code.toUpperCase())
          .eq('status', 'PENDING')
          .limit(1);

      if (query.isEmpty) {
        if (mounted) {
          TopNotification.showError(context, 'Invalid round code or round already started.');
        }
        setState(() => isLoading = false);
        return;
      }

      final roundId = query.first['id'];
      // Just a generic name since we don't store courseName right now

      if (mounted) {
        setState(() => isLoading = false);
        final confirmed = await showObSheet<bool>(
          context,
          (ctx) => ObSheet(
            title: 'Join this round?',
            subtitle: 'You\'ll wait in the lobby until the host starts.',
            child: Row(children: [
              Expanded(child: ObButton(tone: ObButtonTone.dark, onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: Ob.label(15, weight: FontWeight.w800)))),
              const SizedBox(width: 10),
              Expanded(child: ObButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Join', style: Ob.label(15, weight: FontWeight.w800)))),
            ]),
          ),
        );

        if (confirmed == true) {
          setState(() => isLoading = true);
          final groupSync = ref.read(groupSyncServiceProvider);
          final success = await groupSync.joinGroupRound(code);
          
          if (success && mounted) {
            context.pushReplacement('/round/lobby/$roundId');
          }
        }
      }
    } catch (e) {
      if (mounted) {
        TopNotification.showError(context, 'Error joining: $e');
      }
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }
}

class _CourseCard extends StatelessWidget {
  final db.Course course;
  final VoidCallback onTap;

  const _CourseCard({required this.course, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ObCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          ObCrest(course.name, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(course.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Ob.body(16, weight: FontWeight.w800)),
              Text(course.location, maxLines: 1, overflow: TextOverflow.ellipsis, style: Ob.body(12, color: Ob.creamA(.55))),
            ]),
          ),
          ObChip('Par ${course.par18 ?? '?'}'),
        ]),
      ),
    );
  }
}

class _CourseSetupModal extends ConsumerStatefulWidget {
  final dynamic course;
  final bool isGroup;
  const _CourseSetupModal({required this.course, this.isGroup = false});

  static Future<void> show(BuildContext context, dynamic course, {bool isGroup = false}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _CourseSetupModal(course: course, isGroup: isGroup),
    );
  }

  @override
  ConsumerState<_CourseSetupModal> createState() => _CourseSetupModalState();
}

class _CourseSetupModalState extends ConsumerState<_CourseSetupModal> {
  int _holesPlayed = 18;
  int? _selectedTeeId;
  bool _isCreating = false;

  void _startRound() async {
    if (_selectedTeeId == null) {
      TopNotification.showError(context, 'Please select a tee box');
      return;
    }

    final profile = ref.read(userProfileProvider).valueOrNull;
    final hIndex = profile?.handicap;

    if (widget.isGroup) {
      setState(() => _isCreating = true);
      try {
        final groupSync = ref.read(groupSyncServiceProvider);
        final roundCode = await groupSync.createGroupRound(
          courseId: widget.course.id,
          courseName: widget.course.name,
          coursePar: widget.course.par18 ?? 72,
          scoringMode: 'INDIVIDUAL_DEVICES',
          holesPlayed: _holesPlayed.abs(),
          teeId: _selectedTeeId!,
          handicapBefore: hIndex,
        );

        if (roundCode != null) {
          final query = await Supabase.instance.client
              .from('GroupRound')
              .select('id')
              .eq('roundCode', roundCode)
              .limit(1);
          
          if (query.isNotEmpty && mounted) {
            Navigator.pop(context);
            context.pushReplacement('/round/lobby/${query.first['id']}');
          }
        }
      } catch (e) {
        if (mounted) {
          TopNotification.showError(context, 'Error: $e');
        }
      } finally {
        if (mounted) setState(() => _isCreating = false);
      }
    } else {
      Navigator.pop(context);
      context.push('/scoring', extra: {
        'courseId': widget.course.id,
        'holesPlayed': _holesPlayed.abs(),
        'teeId': _selectedTeeId,
        'courseHandicap': 0, // Calculated in scoring screen
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final teesAsync = ref.watch(courseTeesProvider(widget.course.id));

    return ObSheet(
      title: widget.course.name,
      subtitle: widget.isGroup ? 'Group round · everyone joins from the lobby' : 'How are you playing today?',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const ObEyebrow('Holes'),
        const SizedBox(height: 10),
        ObGooSegmented<int>(
          options: const [(18, '18 holes'), (9, 'Front 9'), (-9, 'Back 9')],
          selected: _holesPlayed,
          onChanged: (v) => setState(() => _holesPlayed = v),
        ),
        const SizedBox(height: 20),
        const ObEyebrow('Tee'),
        const SizedBox(height: 10),
        SizedBox(
          height: 64,
          child: teesAsync.when(
            data: (tees) {
              if (tees.isEmpty) return Text('No tees set up for this course yet.', style: Ob.body(14, color: Ob.creamA(.6)));
              if (_selectedTeeId == null) Future.microtask(() => setState(() => _selectedTeeId = tees.first.id));
              return ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: tees.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final tee = tees[i];
                  return ObSelectTile(
                    selected: _selectedTeeId == tee.id,
                    onTap: () => setState(() => _selectedTeeId = tee.id),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tee.name, style: Ob.body(14, weight: FontWeight.w800)),
                      Text('${tee.courseRating} / ${tee.slopeRating}', style: Ob.body(11, color: Ob.creamA(.55))),
                    ]),
                  );
                },
              );
            },
            loading: () => const Center(child: CupertinoActivityIndicator(color: Ob.lime)),
            error: (e, _) => Text('Couldn\'t load tees: $e', style: Ob.body(13, color: Ob.warn)),
          ),
        ),
        const SizedBox(height: 24),
        ObButton(
          onPressed: _isCreating ? null : _startRound,
          child: Text(_isCreating ? 'Setting up…' : (widget.isGroup ? 'Open the lobby' : 'Tee off'), style: Ob.label(17, weight: FontWeight.w800)),
        ),
      ]),
    );
  }
}

class _ScanCoursePickerSheet extends ConsumerStatefulWidget {
  final Function(db.Course) onCourseSelected;
  const _ScanCoursePickerSheet({required this.onCourseSelected});

  @override
  ConsumerState<_ScanCoursePickerSheet> createState() => _ScanCoursePickerSheetState();
}

class _ScanCoursePickerSheetState extends ConsumerState<_ScanCoursePickerSheet> {
  String _sheetSearch = '';
  final _sheetSearchController = TextEditingController();

  @override
  void dispose() {
    _sheetSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coursesAsync = ref.watch(coursesProvider);
    return ObSheet(
      title: 'Which course?',
      subtitle: 'The one printed on the card.',
      height: MediaQuery.of(context).size.height * .85,
      child: Column(children: [
        TextField(
          controller: _sheetSearchController,
          onChanged: (v) => setState(() => _sheetSearch = v),
          cursorColor: Ob.lime,
          style: Ob.body(15, weight: FontWeight.w600),
          decoration: obInput(null, hint: 'Search courses', prefix: Icon(LucideIcons.search, size: 18, color: Ob.creamA(.5))),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: coursesAsync.when(
            data: (list) {
              final q = _sheetSearch.toLowerCase();
              final filtered = list.where((c) => c.name.toLowerCase().contains(q) || c.location.toLowerCase().contains(q)).toList();
              if (filtered.isEmpty) return Center(child: Text('No courses found.', style: Ob.body(14, color: Ob.creamA(.6))));
              return ListView.builder(
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                itemCount: filtered.length,
                itemBuilder: (_, i) => _CourseCard(course: filtered[i], onTap: () => widget.onCourseSelected(filtered[i])),
              );
            },
            loading: () => const Center(child: CupertinoActivityIndicator(color: Ob.lime)),
            error: (e, _) => Center(child: Text('Couldn\'t load courses: $e', style: Ob.body(13, color: Ob.warn))),
          ),
        ),
      ]),
    );
  }
}

class _ScanSetupSheet extends ConsumerStatefulWidget {
  final db.Course course;
  final VoidCallback onProceed;
  const _ScanSetupSheet({required this.course, required this.onProceed});

  @override
  ConsumerState<_ScanSetupSheet> createState() => _ScanSetupSheetState();
}

class _ScanSetupSheetState extends ConsumerState<_ScanSetupSheet> {
  final _nameController = TextEditingController();
  List<db.Tee> _tees = [];
  db.Tee? _selectedTee;
  DateTime _selectedDate = DateTime.now();
  bool _loadingTees = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initData();
    });
  }

  Future<void> _initData() async {
    final profile = ref.read(userProfileProvider).valueOrNull;
    if (profile != null) {
      _nameController.text = profile.name;
      ref.read(scorecardScannerProvider.notifier).setPlayerName(profile.name);
    }
    
    ref.read(scorecardScannerProvider.notifier).setDate(_selectedDate);

    try {
      final dbInstance = ref.read(databaseProvider);
      final tees = await dbInstance.getTeesForCourse(widget.course.id);
      setState(() {
        _tees = tees;
        if (tees.isNotEmpty) {
          _selectedTee = tees.first;
          ref.read(scorecardScannerProvider.notifier).setTee(tees.first);
        }
        _loadingTees = false;
      });
    } catch (e) {
      debugPrint('Error fetching tees: $e');
      setState(() => _loadingTees = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: obPickerTheme,
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
      ref.read(scorecardScannerProvider.notifier).setDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingTees) {
      return const ObSheet(child: SizedBox(height: 240, child: Center(child: CupertinoActivityIndicator(color: Ob.lime))));
    }
    return ObSheet(
      title: 'Before we scan',
      subtitle: widget.course.name,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextFormField(
          controller: _nameController,
          onChanged: (v) => ref.read(scorecardScannerProvider.notifier).setPlayerName(v),
          cursorColor: Ob.lime,
          style: Ob.body(15, weight: FontWeight.w700),
          decoration: obInput('Your name as written on the card'),
        ),
        const SizedBox(height: 12),
        ObSelectTile(
          selected: false,
          onTap: _selectDate,
          child: Row(children: [
            const Icon(LucideIcons.calendar, color: Ob.lime, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Played on', style: Ob.body(11, color: Ob.creamA(.55))),
                Text(DateFormat('EEE d MMMM yyyy').format(_selectedDate), style: Ob.body(15, weight: FontWeight.w800)),
              ]),
            ),
            Icon(LucideIcons.chevronDown, size: 18, color: Ob.creamA(.5)),
          ]),
        ),
        const SizedBox(height: 18),
        const ObEyebrow('Tee you played'),
        const SizedBox(height: 10),
        if (_tees.isEmpty)
          Text('This course has no tees yet, so we can\'t work out a handicap from it.', style: Ob.body(13, color: Ob.creamA(.6)))
        else
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _tees.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final t = _tees[i];
                return ObSelectTile(
                  selected: _selectedTee?.id == t.id,
                  onTap: () {
                    setState(() => _selectedTee = t);
                    ref.read(scorecardScannerProvider.notifier).setTee(t);
                  },
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.name, style: Ob.body(14, weight: FontWeight.w800)),
                    if (t.hasPublishedRating) Text('Slope ${t.slopeRating}', style: Ob.body(11, color: Ob.creamA(.55))),
                  ]),
                );
              },
            ),
          ),
        const SizedBox(height: 22),
        ObButton(
          onPressed: _selectedTee == null
              ? null
              : () {
                  Navigator.pop(context);
                  widget.onProceed();
                },
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(LucideIcons.camera, size: 18, color: Ob.ink),
            const SizedBox(width: 8),
            Text('Open the camera', style: Ob.label(16, weight: FontWeight.w800)),
          ]),
        ),
        const SizedBox(height: 10),
        ObButton(
          tone: ObButtonTone.dark,
          onPressed: _selectedTee == null ? null : () async {
                        final ImagePicker picker = ImagePicker();
                        try {
                          final XFile? image = await picker.pickImage(
                            source: ImageSource.gallery,
                            imageQuality: 85,
                            maxWidth: 1600,
                            maxHeight: 1600,
                          );
                          if (image != null) {
                            final file = File(image.path);
                            final bytes = await file.readAsBytes();
                            ref.read(scorecardScannerProvider.notifier).setImage(bytes, image.path);
                            if (context.mounted) {
                              Navigator.pop(context); // Close setup bottom sheet
                              context.push('/scanner/camera'); // Go directly to camera screen (shows preview & confirm button)
                            }
                          }
                        } catch (e) {
                          debugPrint('Error picking image: $e');
                        }
                      },
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(LucideIcons.image, size: 18, color: Ob.cream),
            const SizedBox(width: 8),
            Text('Pick a photo instead', style: Ob.label(16, weight: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }
}
