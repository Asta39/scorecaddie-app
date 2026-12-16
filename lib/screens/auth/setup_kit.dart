import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// The pieces shared by sign-in, setup and the other account screens, in the
/// app's folio style: plain page, big title, grouped cards, one black (white
/// in dark mode) button pinned to the bottom.

const setupSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const setupSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

/// A setup page: optional step progress in the top bar, a title and a
/// subtitle, the [children], and [button] pinned above the keyboard.
class SetupPage extends StatelessWidget {
  const SetupPage({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.button,
    this.onBack,
    this.step,
    this.total,
    this.header,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final Widget? button;

  /// Back in the top bar; hidden when null.
  final VoidCallback? onBack;

  /// Shown as a progress bar and "2 of 5" when both are set.
  final int? step, total;

  /// Above the title, e.g. the logo.
  final Widget? header;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final progress = step != null && total != null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(
          style: Fo.t(17),
          child: Column(children: [
            Expanded(
              child: Stack(children: [
                SafeArea(
                  bottom: false,
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, kFoTopBarSpace + 4, 16, 24),
                    children: [
                      if (header != null) ...[header!, const SizedBox(height: 18)],
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Semantics(
                          header: true,
                          child: Text(title, style: Fo.t(30, weight: FontWeight.w700, height: 36 / 30, spacing: -.4)),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 6),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(subtitle!, style: Fo.t(17, color: Fo.sec, height: 23 / 17)),
                        ),
                      ],
                      const SizedBox(height: 24),
                      ...children,
                    ],
                  ),
                ),
                FoTopBar(
                  onBack: onBack,
                  showBack: onBack != null,
                  middle: progress ? SetupProgress(step: step!, total: total!) : null,
                  actions: [
                    ...actions,
                    if (progress)
                      SizedBox(
                        width: 44,
                        child: Text('$step of $total', textAlign: TextAlign.right, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec)),
                      ),
                  ],
                ),
              ]),
            ),
            if (button != null)
              SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: 12),
                child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: button),
              ),
          ]),
        ),
      ),
    );
  }
}

/// How far through setup: a short green bar on a grey track.
class SetupProgress extends StatelessWidget {
  const SetupProgress({super.key, required this.step, required this.total});
  final int step, total;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Step $step of $total',
      excludeSemantics: true,
      child: Container(
        width: 120,
        height: 6,
        decoration: BoxDecoration(color: Fo.track, borderRadius: BorderRadius.circular(3)),
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          widthFactor: (step / total).clamp(0.0, 1.0),
          child: Container(decoration: BoxDecoration(color: Fo.green, borderRadius: BorderRadius.circular(3))),
        ),
      ),
    );
  }
}

/// The page's main action. Grey and inert until [onTap] is set.
class SetupButton extends StatelessWidget {
  const SetupButton(this.label, {super.key, required this.onTap, this.busy = false});
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    if (busy) {
      return Container(
        height: 54,
        decoration: BoxDecoration(color: setupSel, borderRadius: BorderRadius.circular(27)),
        alignment: Alignment.center,
        child: CupertinoActivityIndicator(color: setupSelFg),
      );
    }
    return FoPill(
      label: label,
      height: 54,
      background: on ? setupSel : Fo.fill,
      foreground: on ? setupSelFg : Fo.sec,
      onTap: onTap,
    );
  }
}

/// A rounded card on the page.
class SetupCard extends StatelessWidget {
  const SetupCard({super.key, required this.children, this.gap = 14, this.padding = const EdgeInsets.all(16)});
  final List<Widget> children;
  final double gap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(height: gap), c],
        ]),
      );
}

/// A small grey label over a field or a group.
class SetupLabel extends StatelessWidget {
  const SetupLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(text, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)),
      );
}

/// A labelled text field on a grey fill.
class SetupField extends StatelessWidget {
  const SetupField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.keyboard,
    this.formatters,
    this.autofill,
    this.obscure = false,
    this.lines = 1,
    this.prefix,
    this.suffix,
    this.caps = TextCapitalization.none,
    this.action = TextInputAction.done,
    this.onChanged,
    this.onSubmitted,
    this.big = false,
  });

  final TextEditingController controller;
  final String? label, hint;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final Iterable<String>? autofill;
  final bool obscure;
  final int lines;

  /// Text before the input, such as "@" or "KES".
  final String? prefix;

  /// After the input, such as "per hour" or a show-password button.
  final Widget? suffix;
  final TextCapitalization caps;
  final TextInputAction action;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// A larger type size, for a username.
  final bool big;

  @override
  Widget build(BuildContext context) {
    final size = big ? 22.0 : 17.0;
    final field = Container(
      constraints: BoxConstraints(minHeight: big ? 56 : 50),
      padding: EdgeInsets.only(left: 14, right: suffix == null ? 14 : 4),
      decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(14)),
      child: Row(crossAxisAlignment: lines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
        if (prefix != null) ...[
          Padding(
            padding: EdgeInsets.only(top: lines > 1 ? 14 : 0),
            child: Text(prefix!, style: Fo.t(size, weight: big ? FontWeight.w600 : FontWeight.w400, color: Fo.sec)),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: TextField(
            controller: controller,
            obscureText: obscure,
            autocorrect: !obscure && keyboard != TextInputType.emailAddress,
            enableSuggestions: !obscure,
            keyboardType: lines > 1 ? TextInputType.multiline : keyboard,
            textInputAction: lines > 1 ? TextInputAction.newline : action,
            textCapitalization: caps,
            inputFormatters: formatters,
            autofillHints: autofill,
            minLines: lines,
            maxLines: lines,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            cursorColor: Fo.green,
            style: Fo.t(size, weight: big ? FontWeight.w600 : FontWeight.w400, height: 22 / 17),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              hintText: hint,
              hintStyle: Fo.t(size, weight: big ? FontWeight.w600 : FontWeight.w400, color: Fo.sec.withValues(alpha: .7)),
            ),
          ),
        ),
        ?suffix,
      ]),
    );
    if (label == null) return field;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SetupLabel(label!),
      const SizedBox(height: 6),
      field,
    ]);
  }
}

/// A pill to pick, alone or one of several.
class SetupChip extends StatelessWidget {
  const SetupChip(this.label, {super.key, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: on ? setupSel : Fo.fill, borderRadius: BorderRadius.circular(20)),
            child: Center(
              widthFactor: 1,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (on) ...[Icon(LucideIcons.check, size: 15, color: setupSelFg), const SizedBox(width: 6)],
                Text(label, style: Fo.t(15, weight: on ? FontWeight.w600 : FontWeight.w500, color: on ? setupSelFg : null)),
              ]),
            ),
          ),
        ),
      );
}

/// Chips in a wrap.
class SetupChips extends StatelessWidget {
  const SetupChips(this.chips, {super.key});
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: chips);
}

/// A big choice card: icon, title, a line about it, and a radio.
class SetupChoice extends StatelessWidget {
  const SetupChoice({super.key, required this.tone, required this.icon, required this.title, required this.body, required this.on, required this.onTap});
  final FoTone tone;
  final IconData icon;
  final String title, body;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: on,
      label: '$title. $body',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: BoxDecoration(
            color: Ob.cardFill,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: on ? Fo.green : Colors.transparent, width: 2),
          ),
          child: Row(children: [
            FoTile(tone, icon, size: 48, radius: 14, iconSize: 24),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Fo.t(19, weight: FontWeight.w700, height: 24 / 19)),
                const SizedBox(height: 3),
                Text(body, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
              ]),
            ),
            const SizedBox(width: 12),
            SetupRadio(on: on),
          ]),
        ),
      ),
    );
  }
}

/// A round tick: filled green when on, an empty ring when off.
class SetupRadio extends StatelessWidget {
  const SetupRadio({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? Fo.green : Colors.transparent,
          border: Border.all(color: on ? Fo.green : Fo.chev, width: 2),
        ),
        child: on ? Icon(LucideIcons.check, size: 14, color: Fo.onAccent) : null,
      );
}

/// A one-line status under a field: coloured dot and text.
class SetupHint extends StatelessWidget {
  const SetupHint(this.text, {super.key, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Flexible(child: Text(text, style: Fo.t(15, weight: FontWeight.w600, color: color, height: 20 / 15))),
          ]),
        ),
      );
}
