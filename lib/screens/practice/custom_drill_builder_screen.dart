import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/database/database.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

/// Black pill on light, white pill on dark: chosen chips and the save button.
const _sel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _selFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

class _Step {
  final text = TextEditingController();
  int balls = 10;
}

/// Build your own drill: what it trains, how long it takes, and the steps
/// with a ball count each. Saved on this phone and listed on the Range.
class CustomDrillBuilderScreen extends ConsumerStatefulWidget {
  const CustomDrillBuilderScreen({super.key});

  @override
  ConsumerState<CustomDrillBuilderScreen> createState() => _CustomDrillBuilderScreenState();
}

class _CustomDrillBuilderScreenState extends ConsumerState<CustomDrillBuilderScreen> {
  static const _areas = ['Swing', 'Short game', 'Putting', 'Fitness', 'Mental'];
  static const _levels = ['Beginner', 'Intermediate', 'Advanced', 'Expert'];

  final _name = TextEditingController();
  final _about = TextEditingController();
  String? _area;
  String _level = 'Intermediate';
  int _minutes = 20;
  final List<_Step> _steps = [_Step()];
  bool _saving = false;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(_changed);
    _about.addListener(_changed);
    _steps.first.text.addListener(_changed);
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

  bool get _dirty =>
      _name.text.trim().isNotEmpty || _about.text.trim().isNotEmpty || _area != null || _steps.length > 1 || _steps.any((s) => s.text.text.trim().isNotEmpty);

  bool get _ready => _name.text.trim().isNotEmpty && _steps.every((s) => s.text.text.trim().isNotEmpty);

  int get _balls => _steps.fold(0, (sum, s) => sum + s.balls);

  void _addStep() {
    HapticFeedback.selectionClick();
    final s = _Step()..text.addListener(_changed);
    setState(() => _steps.add(s));
  }

  void _removeStep(_Step s) {
    HapticFeedback.selectionClick();
    setState(() => _steps.remove(s));
    WidgetsBinding.instance.addPostFrameCallback((_) => s.text.dispose());
  }

  Future<void> _save() async {
    if (!_ready || _saving) return;
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    try {
      await db.transaction(() async {
        final id = await db.into(db.drills).insert(
              DrillsCompanion.insert(
                userId: drift.Value(user.uid),
                name: _name.text.trim(),
                description: _about.text.trim(),
                category: drift.Value(_area ?? 'Custom'),
                difficulty: _level,
                durationMinutes: _minutes,
                icon: const drift.Value('target'),
                isCustom: const drift.Value(true),
              ),
            );
        for (final (i, s) in _steps.indexed) {
          await db.into(db.drillSteps).insert(
                DrillStepsCompanion.insert(drillId: id, instruction: s.text.text.trim(), ballsRequired: s.balls, stepOrder: i),
              );
        }
      });
      if (!mounted) return;
      TopNotification.showSuccess(context, 'Drill saved to your Range');
      _left = true;
      context.pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      TopNotification.showError(context, 'Couldn’t save the drill. Try again.');
    }
  }

  Future<bool> _confirmDiscard() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Discard this drill?',
        subtitle: 'You haven’t saved it yet.',
        footer: Row(children: [
          Expanded(child: FoPill(label: 'Keep editing', background: Fo.fill, foreground: Ob.cream, onTap: () => Navigator.pop(ctx, false))),
          const SizedBox(width: 10),
          Expanded(child: FoPill(label: 'Discard', background: Fo.destructive, foreground: Colors.white, onTap: () => Navigator.pop(ctx, true))),
        ]),
        children: const [],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps.length;
    return PopScope(
      canPop: _left || !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && mounted) {
          setState(() => _left = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) context.pop();
          });
        }
      },
      child: FoPage(
        onBack: () => Navigator.of(context).maybePop(),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text('New drill', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
              const SizedBox(height: 2),
              Text('Your own practice, saved to your Range', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
          const SizedBox(height: 24),
          _card(gap: 14, [
            _field('Name', _name, hint: 'e.g. Ladder chipping', caps: TextCapitalization.sentences),
            _field('What it trains', _about, hint: 'e.g. Distance control around the green', caps: TextCapitalization.sentences, lines: 3),
          ]),
          const SizedBox(height: 16),
          _card(gap: 12, [
            _label('Area'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final a in _areas) _chip(a, a == _area, () => setState(() => _area = a == _area ? null : a)),
            ]),
            _label('Level'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final l in _levels) _chip(l, l == _level, () => setState(() => _level = l)),
            ]),
            Container(height: .5, color: Fo.sep),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Row(children: [
              const FoTile(FoTone.green, LucideIcons.listOrdered),
              const SizedBox(width: 8),
              Expanded(child: Semantics(header: true, child: Text('Steps', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
              Text('$steps ${steps == 1 ? 'step' : 'steps'} · $_balls balls', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
          for (final (i, s) in _steps.indexed) ...[
            _stepCard(i, s),
            const SizedBox(height: 10),
          ],
          _addButton(),
          const SizedBox(height: 28),
          FoPill(
            label: _saving ? 'Saving…' : 'Save drill',
            background: _ready ? _sel : Fo.fill,
            foreground: _ready ? _selFg : Fo.sec,
            height: 52,
            onTap: _ready && !_saving ? _save : null,
          ),
          if (!_ready) ...[
            const SizedBox(height: 10),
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

  Widget _stepCard(int i, _Step s) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(begin: Alignment(-.35, -1), end: Alignment(.35, 1), colors: [Color(0xFF7FD14A), Color(0xFF2E7D1F)]),
              ),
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
                  // Wraps, but return closes the keyboard: steps are one line of text.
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
                  child: SizedBox(
                    width: 40,
                    height: 30,
                    child: Align(alignment: Alignment.centerRight, child: Icon(LucideIcons.x, size: 18, color: Fo.sec)),
                  ),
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

  Widget _addButton() => Semantics(
        button: true,
        label: 'Add a step',
        excludeSemantics: true,
        child: FoPress(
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
      );

  Widget _card(List<Widget> children, {double gap = 12}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(height: gap), c],
        ]),
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(text, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)),
      );

  Widget _field(String label, TextEditingController c, {String? hint, TextCapitalization caps = TextCapitalization.none, int lines = 1}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _label(label),
        const SizedBox(height: 6),
        Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(14)),
          child: TextField(
            controller: c,
            textCapitalization: caps,
            minLines: 1,
            maxLines: lines,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: Fo.t(17, height: 22 / 17),
            decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17)),
          ),
        ),
      ]);

  Widget _chip(String label, bool on, VoidCallback onTap) => Semantics(
        button: true,
        selected: on,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: on ? _sel : Fo.fill, borderRadius: BorderRadius.circular(17)),
            child: Center(widthFactor: 1, child: Text(label, style: Fo.t(15, weight: on ? FontWeight.w600 : FontWeight.w500, color: on ? _selFg : null))),
          ),
        ),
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
            // 44-point target around a 34-point circle.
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
