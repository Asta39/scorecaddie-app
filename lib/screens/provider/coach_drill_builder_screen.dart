import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../auth/setup_kit.dart';
import '../onboarding/ob_style.dart';
import 'coach_drill_share.dart';
import 'coach_kit.dart';

class _Step {
  _Step([String text = '', this.balls = 10]) : text = TextEditingController(text: text);
  final TextEditingController text;
  int balls;
}

/// Coach · New drill and Edit drill, as on the design canvas: name and what
/// it trains, area, level and length, then the steps with a ball count each.
class CoachDrillBuilderScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? drill;
  const CoachDrillBuilderScreen({super.key, this.drill});

  @override
  ConsumerState<CoachDrillBuilderScreen> createState() => _CoachDrillBuilderScreenState();
}

class _CoachDrillBuilderScreenState extends ConsumerState<CoachDrillBuilderScreen> {
  static const _categories = ['Swing', 'Short Game', 'Putting', 'Fitness', 'Mental'];
  static const _levels = ['Beginner', 'Intermediate', 'Advanced', 'Expert'];

  late final _name = TextEditingController(text: '${widget.drill?['name'] ?? ''}');
  late final _about = TextEditingController(text: '${widget.drill?['description'] ?? ''}');
  /// The drill's saved area, matched to one of the usual ones regardless of case.
  late final String? _saved = () {
    final c = '${widget.drill?['category'] ?? ''}'.trim();
    if (c.isEmpty) return null;
    return _categories.firstWhere((d) => d.toLowerCase() == c.toLowerCase(), orElse: () => c);
  }();

  /// The usual areas, plus the drill's own if it was saved under another.
  late final List<String> _areas = [..._categories, if (_saved != null && !_categories.contains(_saved)) _saved];
  late String _category = _saved ?? 'Swing';
  late String _level = _levels.contains(widget.drill?['difficulty']) ? widget.drill!['difficulty'] as String : 'Intermediate';
  late int _minutes = (widget.drill?['duration_minutes'] as num?)?.toInt() ?? 15;
  List<_Step> _steps = [_Step()];
  bool _saving = false;
  bool _loadingSteps = false;

  /// Saving an edited drill replaces its steps with what's on screen, so if
  /// the real ones failed to load, saving stays off until they do.
  bool _stepsFailed = false;
  bool _left = false;
  String _start = '';

  bool get _editing => widget.drill != null;

  String get _snapshot => [_name.text, _about.text, _category, _level, _minutes, for (final s in _steps) '${s.text.text}|${s.balls}'].join('\n');
  bool get _dirty => _snapshot != _start;
  bool get _ready => _name.text.trim().isNotEmpty && _steps.every((s) => s.text.text.trim().isNotEmpty) && !_loadingSteps && !_stepsFailed;
  int get _balls => _steps.fold(0, (a, s) => a + s.balls);

  @override
  void initState() {
    super.initState();
    _name.addListener(_changed);
    _about.addListener(_changed);
    _steps.first.text.addListener(_changed);
    _start = _snapshot;
    if (_editing) _loadSteps();
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    for (final s in _steps) {
      s.text.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSteps() async {
    setState(() {
      _loadingSteps = true;
      _stepsFailed = false;
    });
    try {
      final steps = await ref.read(coachingServiceProvider).getDrillSteps('${widget.drill!['id']}');
      if (!mounted) return;
      if (steps.isNotEmpty) {
        for (final s in _steps) {
          s.text.dispose();
        }
        _steps = [for (final s in steps) _Step('${s['instruction'] ?? ''}', (s['balls_required'] as num?)?.toInt() ?? 10)];
        for (final s in _steps) {
          s.text.addListener(_changed);
        }
      }
      _start = _snapshot;
    } catch (e) {
      debugPrint('Coach drill: steps failed to load $e');
      if (mounted) setState(() => _stepsFailed = true);
    } finally {
      if (mounted) setState(() => _loadingSteps = false);
    }
  }

  void _addStep() {
    HapticFeedback.selectionClick();
    final s = _Step()..text.addListener(_changed);
    setState(() => _steps.add(s));
  }

  void _removeStep(_Step s) {
    setState(() => _steps.remove(s));
    Future.delayed(const Duration(milliseconds: 400), s.text.dispose);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final steps = [for (final s in _steps) {'instruction': s.text.text.trim(), 'balls': s.balls}];
    try {
      if (_editing) {
        await ref.read(coachingServiceProvider).updateDrillTemplate(
              drillId: widget.drill!['id'],
              name: _name.text.trim(),
              description: _about.text.trim(),
              category: _category,
              difficulty: _level,
              durationMinutes: _minutes,
              steps: steps,
            );
      } else {
        await ref.read(coachingServiceProvider).createDrillTemplate(
              name: _name.text.trim(),
              description: _about.text.trim(),
              category: _category,
              difficulty: _level,
              durationMinutes: _minutes,
              steps: steps,
            );
      }
      ref.invalidate(coachDrillTemplatesProvider);
      ref.invalidate(coachAssignmentsProvider);
      if (!mounted) return;
      TopNotification.showSuccess(context, _editing ? 'Drill updated' : 'Drill saved');
      setState(() => _left = true);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        TopNotification.showError(context, 'Couldn’t save the drill: $e');
      }
    }
  }

  Future<bool> _confirmDiscard() async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(_editing ? 'Discard your changes?' : 'Discard this drill?'),
        content: const Text('What you’ve written here won’t be kept.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
        ],
      ),
    );
    return ok == true;
  }

  /// Shares the drill as it reads on screen now, edits included.
  void _share() => shareDrill(
        context,
        ref,
        name: _name.text.trim(),
        about: _about.text.trim(),
        area: _category,
        level: _level,
        minutes: _minutes,
        steps: [for (final s in _steps) (s.text.text.trim(), s.balls)],
      );

  @override
  Widget build(BuildContext context) {
    final steps = _steps.length;
    final sent = (ref.watch(coachAssignmentsProvider).valueOrNull ?? const <Map<String, dynamic>>[])
        .where((a) => _editing && '${a['drill_id'] ?? (a['drill'] as Map?)?['id']}' == '${widget.drill!['id']}')
        .map((a) => '${a['player_id']}')
        .toSet()
        .length;
    return PopScope(
      canPop: _left || !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && mounted) {
          setState(() => _left = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).pop();
          });
        }
      },
      child: FoPage(
        onBack: () => Navigator.of(context).maybePop(),
        actions: [
          if (_editing) FoRoundButton(LucideIcons.share, 'Share drill', _ready ? _share : null),
        ],
        bottom: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SetupButton(_editing ? 'Save changes' : 'Save drill', onTap: _ready && !_saving ? _save : null, busy: _saving),
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text(_editing ? 'Edit drill' : 'New drill', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -.4))),
              const SizedBox(height: 2),
              Text(
                _editing
                    ? '${widget.drill!['name']}${sent > 0 ? ' · sent to $sent ${sent == 1 ? 'player' : 'players'}' : ''}'
                    : 'Build it once, send it to any student',
                style: Fo.t(15, color: Fo.sec, height: 20 / 15),
              ),
            ]),
          ),
          const SizedBox(height: 24),
          SetupCard(children: [
            SetupField(controller: _name, label: 'Name', hint: 'e.g. Ladder chipping', caps: TextCapitalization.sentences, action: TextInputAction.next),
            SetupField(controller: _about, label: 'What it trains', hint: 'e.g. Distance control around the green', caps: TextCapitalization.sentences, lines: 3),
          ]),
          const SizedBox(height: 16),
          SetupCard(gap: 12, children: [
            const SetupLabel('Area'),
            SetupChips([for (final c in _areas) SetupChip(c == 'Short Game' ? 'Short game' : c, on: _category == c, onTap: () => setState(() => _category = c))]),
            const SetupLabel('Level'),
            SetupChips([for (final l in _levels) SetupChip(l, on: _level == l, onTap: () => setState(() => _level = l))]),
            Divider(height: 1, thickness: 1, color: Fo.sep),
            Row(children: [
              Expanded(child: Text('Takes about', style: Fo.t(17, height: 22 / 17))),
              _stepper(
                '$_minutes min',
                what: 'Minutes',
                onLess: _minutes > 5 ? () => setState(() => _minutes -= 5) : null,
                onMore: _minutes < 90 ? () => setState(() => _minutes += 5) : null,
              ),
            ]),
          ]),
          const SizedBox(height: 28),
          CoachHeading('Steps', tone: FoTone.green, icon: LucideIcons.listOrdered, note: '$steps ${steps == 1 ? 'step' : 'steps'} · $_balls balls'),
          const SizedBox(height: 10),
          if (_loadingSteps)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CupertinoActivityIndicator()))
          else if (_stepsFailed)
            CoachEmpty('Couldn’t load the steps', body: 'Saving is off until they load, so nothing is lost.', action: 'Try again', onAction: _loadSteps)
          else ...[
            for (final (i, s) in _steps.indexed) ...[
              _stepCard(i, s),
              const SizedBox(height: 10),
            ],
            FoPress(
              onTap: _addStep,
              label: 'Add a step',
              child: Container(
                height: 52,
                decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(LucideIcons.plus, size: 18, color: Fo.green),
                  const SizedBox(width: 6),
                  Text('Add a step', style: Fo.t(17, weight: FontWeight.w600, color: Fo.green)),
                ]),
              ),
            ),
          ],
          if (!_ready && !_loadingSteps && !_stepsFailed) ...[
            const SizedBox(height: 14),
            Text(
              _name.text.trim().isEmpty ? 'Give the drill a name to save it.' : 'Write what to do in every step to save it.',
              textAlign: TextAlign.center,
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepCard(int i, _Step s) => CoachCard(
        radius: 18,
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: FoTone.green.gradient),
              child: Text('${i + 1}', style: Fo.t(15, weight: FontWeight.w700, color: Colors.white)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: TextField(
                  controller: s.text,
                  minLines: 1,
                  maxLines: 3,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.done,
                  onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                  textCapitalization: TextCapitalization.sentences,
                  style: Fo.t(17, height: 22 / 17),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: i == 0 ? 'e.g. Chip 10 balls to the 5 m tee' : 'What to do',
                    hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
                  ),
                ),
              ),
            ),
            if (_steps.length > 1)
              Semantics(
                button: true,
                label: 'Remove step ${i + 1}',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _removeStep(s),
                  child: SizedBox(width: 40, height: 30, child: Align(alignment: Alignment.centerRight, child: Icon(LucideIcons.x, size: 18, color: Fo.sec))),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 42),
            child: Row(children: [
              Expanded(child: Text('Balls', style: Fo.t(15, color: Fo.sec))),
              _stepper(
                '${s.balls}',
                what: 'Balls for step ${i + 1}',
                onLess: s.balls > 1 ? () => setState(() => s.balls--) : null,
                onMore: s.balls < 50 ? () => setState(() => s.balls++) : null,
              ),
            ]),
          ),
        ]),
      );

  Widget _stepper(String value, {required String what, VoidCallback? onLess, VoidCallback? onMore}) {
    Widget button(IconData icon, String label, VoidCallback? onTap) => Semantics(
          button: true,
          enabled: onTap != null,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap();
                  },
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: Fo.fill, shape: BoxShape.circle),
                  child: Icon(icon, size: 16, color: onTap == null ? Fo.chev : Ob.cream),
                ),
              ),
            ),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      button(LucideIcons.minus, 'Fewer: ${what.toLowerCase()}', onLess),
      Semantics(
        label: '$what: $value',
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 54),
          child: Text(value, textAlign: TextAlign.center, style: Fo.t(17, weight: FontWeight.w600).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ),
      button(LucideIcons.plus, 'More: ${what.toLowerCase()}', onMore),
    ]);
  }
}
