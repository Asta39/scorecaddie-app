import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/utils/course_logo_helper.dart';
import '../../screens/onboarding/ob_style.dart';

/// The Folio look from the approved design canvas: photo banners that fade
/// into the page, colour-coded gradient cards, and section headers with a
/// small coloured tile. Built on the [Ob] tokens, so light and dark follow
/// the phone like the rest of the app.
class Fo {
  Fo._();

  /// Coloured labels on plain cards (Average, Best, Rounds).
  static const green = ObColor(Color(0xFF2E7D1F), Color(0xFF6BBF3A));
  static const blue = ObColor(Color(0xFF0062CC), Color(0xFF409CFF));
  static const violet = ObColor(Color(0xFF7440D6), Color(0xFFB98BFF));
  static const orange = ObColor(Color(0xFFB25000), Color(0xFFFF9F0A));

  static const sec = ObColor(Color(0xFF6C6C70), Color(0xFFAEAEB2));
  static const sep = ObColor(Color(0x293C3C43), Color(0x8C545458));

  /// Frosted circle buttons over a photo.
  static const chev = ObColor(Color(0xFFC4C4C7), Color(0xFF5A5A5E));

  static const glass = ObColor(Color(0xC7FFFFFF), Color(0xB81C1C1E));

  /// Grey fills for search fields, segmented controls and small buttons.
  static const fill = ObColor(Color(0x1F767680), Color(0x3D767680));

  /// Empty radio rings and progress tracks.
  static const track = ObColor(Color(0xFFE5E5EA), Color(0xFF3A3A3C));

  /// A sheet over the page, and the cards inside it.
  static const sheet = ObColor(Color(0xFFF2F2F7), Color(0xFF1C1C1E));
  static const sheetCard = ObColor(Color(0xFFFFFFFF), Color(0xFF2C2C2E));

  /// Strike quality on the range: Great uses [green], then these three.
  static const good = ObColor(Color(0xFF8CC63F), Color(0xFFA4D97C));
  static const okay = ObColor(Color(0xFFF59E0B), Color(0xFFFF9F0A));
  static const destructive = ObColor(Color(0xFFDC2626), Color(0xFFFF453A));

  /// Text and icons on a [green] fill.
  static const onAccent = ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02));

  /// Brand green as a soft fill (light 11%, dark 18%), for secondary buttons.
  static const tint = ObColor(Color(0x1C2E7D1F), Color(0x2E6BBF3A));

  /// Text and its soft shadow over a photo.
  static const onPhoto = Color(0xFFFFFFFF);
  static Color onPhotoA(double a) => Colors.white.withValues(alpha: a);
  static const photoShadow = [Shadow(color: Color(0x59000000), blurRadius: 12, offset: Offset(0, 1))];

  /// The system font at an exact weight (Ob.body shifts weights a step).
  static TextStyle t(double size, {FontWeight weight = FontWeight.w400, Color? color, double? height, double? spacing, List<Shadow>? shadows}) => TextStyle(
    fontFamily: Ob.sys,
    fontSize: size,
    fontWeight: weight,
    color: color ?? Ob.cream,
    height: height,
    letterSpacing: spacing ?? (size >= 20 ? -0.01 * size : -0.1),
    fontFeatures: const [FontFeature.tabularFigures()],
    shadows: shadows,
    decoration: TextDecoration.none,
  );
}

/// The eight card colours, each a top-left light to bottom-right deep gradient.
enum FoTone {
  green(Color(0xFF7FD14A), Color(0xFF2E7D1F)),
  blue(Color(0xFF5AA9FF), Color(0xFF1F6FD1)),
  orange(Color(0xFFFFAA33), Color(0xFFE46F00)),
  violet(Color(0xFFB98BFF), Color(0xFF7440D6)),
  indigo(Color(0xFF8583F2), Color(0xFF4D4AC8)),
  pink(Color(0xFFFF6B86), Color(0xFFD42A48)),
  teal(Color(0xFF45C6DC), Color(0xFF178EA4)),
  grey(Color(0xFFA1A1A6), Color(0xFF6E6E73));

  const FoTone(this.light, this.deep);
  final Color light;
  final Color deep;

  /// CSS 160deg: from just left of top-centre to just right of bottom-centre.
  LinearGradient get gradient => LinearGradient(begin: const Alignment(-0.36, -1), end: const Alignment(0.36, 1), colors: [light, deep]);
}

/// The colour behind a golfer's initials: picked from their name, so the
/// same person has the same colour on every screen.
FoTone foAvatarTone(String name) => const [FoTone.blue, FoTone.orange, FoTone.violet, FoTone.teal][name.codeUnits.fold<int>(0, (s, c) => s + c) % 4];

/// A photo behind the top of a screen: a darkening scrim for white text, then
/// a fade into the page colour so the content below sits on the plain page.
///
/// Lay it out with [Positioned] inside a [Stack] whose main child is the
/// content that sits on the photo; [extend] is how far the photo and its fade
/// run past that content.
class FoBanner extends StatelessWidget {
  const FoBanner({super.key, required this.asset, this.fade = 128, this.fullScrim = true});

  final String asset;

  /// Height of the fade at the bottom, ending in solid page colour.
  final double fade;

  /// Darken the whole photo for white text on it (Today, You). Off, only the
  /// top is shaded, for the status bar and the title (Play).
  final bool fullScrim;

  @override
  Widget build(BuildContext context) {
    final bg = Ob.bg;
    const full = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x6B000000), Color(0x1F000000), Color(0x24000000), Color(0x6B000000), Color(0x80000000), Color(0x38000000), Color(0x1A000000)],
          stops: [0, .2, .34, .52, .74, .9, 1],
        ),
      ),
    );
    const top = Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: 120,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x4D000000), Color(0x00000000)]),
        ),
      ),
    );
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(asset, fit: BoxFit.cover, alignment: Alignment.topCenter),
          fullScrim ? full : top,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: fade,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [bg.withValues(alpha: 0), bg.withValues(alpha: .55), bg.withValues(alpha: .9), bg],
                  stops: const [0, .35, .7, .85],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Scales down a touch and gives a light tick on tap, like iOS buttons.
class FoPress extends StatefulWidget {
  const FoPress({super.key, required this.onTap, required this.child, this.label, this.button = true});
  final VoidCallback? onTap;
  final Widget child;
  final String? label;
  final bool button;

  @override
  State<FoPress> createState() => _FoPressState();
}

class _FoPressState extends State<FoPress> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return Semantics(
      button: widget.button,
      enabled: on,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: on ? (_) => _set(true) : null,
        onTapCancel: on ? () => _set(false) : null,
        onTapUp: on ? (_) => _set(false) : null,
        onTap: on
            ? () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              }
            : null,
        child: AnimatedScale(scale: _down ? 0.97 : 1, duration: const Duration(milliseconds: 140), curve: Curves.easeOut, child: widget.child),
      ),
    );
  }
}

/// A pill button. [blur] frosts what is behind it (for buttons on a photo).
class FoPill extends StatelessWidget {
  const FoPill({super.key, required this.label, required this.onTap, required this.background, required this.foreground, this.icon, this.height = 50, this.fontSize = 17, this.blur = false});

  final String label;
  final VoidCallback? onTap;
  final Color background;
  final Color foreground;
  final IconData? icon;
  final double height;
  final double fontSize;
  final bool blur;

  @override
  Widget build(BuildContext context) {
    Widget body = Container(
      height: height,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      color: background,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 18, color: foreground), const SizedBox(width: 8)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Fo.t(fontSize, weight: FontWeight.w600, color: foreground),
            ),
          ),
        ],
      ),
    );
    if (blur) body = BackdropFilter(filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20), child: body);
    return FoPress(
      onTap: onTap,
      child: ClipRRect(borderRadius: BorderRadius.circular(height / 2), child: body),
    );
  }
}

/// A small rounded square in a card colour holding a white icon.
class FoTile extends StatelessWidget {
  const FoTile(this.tone, this.icon, {super.key, this.size = 26, this.radius = 8, this.iconSize = 15});
  final FoTone tone;
  final IconData icon;
  final double size;
  final double radius;
  final double iconSize;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(gradient: tone.gradient, borderRadius: BorderRadius.circular(radius)),
    child: Icon(icon, size: iconSize, color: Colors.white),
  );
}

/// A section title with its coloured tile and an optional link on the right.
class FoSection extends StatelessWidget {
  const FoSection({super.key, required this.title, required this.tone, required this.icon, required this.child, this.link, this.onLink});
  final String title;
  final FoTone tone;
  final IconData icon;
  final Widget child;
  final String? link;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              FoTile(tone, icon),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22),
                  ),
                ),
              ),
              if (link != null)
                Semantics(
                  link: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onLink,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                      child: Align(
                        alignment: Alignment.centerRight,
                        widthFactor: 1,
                        child: Text(link!, style: Fo.t(17, color: Ob.lime)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        child,
      ],
    );
  }
}

/// A card filled with one of the [FoTone] gradients; text on it is white.
class FoGradCard extends StatelessWidget {
  const FoGradCard({super.key, required this.tone, required this.child, this.padding = const EdgeInsets.all(20), this.radius = 22, this.onTap, this.label});
  final FoTone tone;
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final VoidCallback? onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(gradient: tone.gradient, borderRadius: BorderRadius.circular(radius)),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white),
        child: child,
      ),
    );
    if (onTap == null) return Semantics(container: true, label: label, child: card);
    return FoPress(onTap: onTap, label: label, child: card);
  }
}

/// One figure in a [FoStats]: a coloured label, the number, a grey note.
class FoStat {
  const FoStat(this.label, this.value, this.note, this.color, {this.unit});
  final String label;
  final String value;

  /// A small grey unit after the value ("wk").
  final String? unit;
  final String note;
  final Color color;
}

/// Three figures side by side on a plain card, split by hairlines.
class FoStats extends StatelessWidget {
  const FoStats(this.items, {super.key});
  final List<FoStat> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Semantics(
                  container: true,
                  label: '${items[i].label}, ${items[i].value}${items[i].unit == null ? '' : ' ${items[i].unit}'}, ${items[i].note}',
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      border: i == 0 ? null : Border(left: BorderSide(color: Fo.sep)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[i].label,
                          style: Fo.t(13, weight: FontWeight.w600, color: items[i].color, height: 18 / 13),
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: items[i].value),
                              if (items[i].unit != null)
                                TextSpan(
                                  text: ' ${items[i].unit}',
                                  style: Fo.t(15, weight: FontWeight.w600, color: Fo.sec),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          style: Fo.t(26, weight: FontWeight.w700, height: 32 / 26),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Fo.t(12, color: Fo.sec, height: 16 / 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A frosted round button for use over a photo (the bell on Today).
class FoGlassCircle extends StatelessWidget {
  const FoGlassCircle({super.key, required this.child, this.size = 44});
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: Fo.glass, shape: BoxShape.circle),
          child: Center(child: child),
        ),
      ),
    );
  }
}

/// A tab screen with a photo behind its top: the banner runs under the status
/// bar, behind [hero] and [tail] points past it, then fades into the page.
/// Status bar icons are white over the photo; once it has scrolled away a
/// frosted strip keeps them readable over the content.
///
/// [children] sit below the photo and set their own side padding, so lists
/// that scroll sideways can run to the screen edge.
class FoPhotoPage extends StatefulWidget {
  const FoPhotoPage({super.key, required this.banner, required this.hero, required this.children, this.tail = 120, this.gap = 80, this.fade = 128, this.fullScrim = true, this.onRefresh, this.stripLead = 60});

  /// How far before the end of [hero] the frosted status-bar strip comes in.
  /// Raise it when the hero ends in text rather than photo, so that text never
  /// slides under the bare status bar.
  final double stripLead;

  /// See [FoBanner].
  final double fade;
  final bool fullScrim;

  final String banner;

  /// What sits on the photo, laid out from the top of the screen; it gets the
  /// status bar height plus 12 above it and 16 at the sides.
  final Widget hero;
  final List<Widget> children;

  /// How far the photo and its fade run past [hero].
  final double tail;

  /// Space between [hero] and the first child.
  final double gap;
  final Future<void> Function()? onRefresh;

  @override
  State<FoPhotoPage> createState() => _FoPhotoPageState();
}

class _FoPhotoPageState extends State<FoPhotoPage> {
  final _scroll = ScrollController();
  final _overPhoto = ValueNotifier(true);
  final _heroKey = GlobalKey();

  /// The hero's height, kept from the last time it was laid out: once it
  /// scrolls far enough the list unloads it and it can't be measured.
  double? _heroHeight;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final size = _heroKey.currentContext?.size;
      if (size != null) _heroHeight = size.height;
      _overPhoto.value = _scroll.offset < (_heroHeight ?? 500) - widget.stripLead;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _overPhoto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    Widget list = ListView(
      controller: _scroll,
      physics: const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.only(bottom: 140),
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              bottom: -widget.tail,
              child: FoBanner(asset: widget.banner, fade: widget.fade, fullScrim: widget.fullScrim),
            ),
            Padding(key: _heroKey, padding: EdgeInsets.fromLTRB(16, top + 12, 16, 0), child: widget.hero),
          ],
        ),
        SizedBox(height: widget.gap),
        ...widget.children,
      ],
    );
    if (widget.onRefresh != null) {
      list = RefreshIndicator(color: Ob.ink, backgroundColor: Ob.lime, edgeOffset: top, onRefresh: widget.onRefresh!, child: list);
    }

    return ValueListenableBuilder<bool>(
      valueListenable: _overPhoto,
      builder: (context, overPhoto, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: overPhoto ? Ob.overlay.copyWith(statusBarIconBrightness: Brightness.light, statusBarBrightness: Brightness.dark) : Ob.overlay,
        child: child!,
      ),
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(
          style: Ob.textBase,
          child: Stack(
            children: [
              list,
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: top,
                child: IgnorePointer(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _overPhoto,
                    builder: (context, overPhoto, _) => AnimatedOpacity(
                      opacity: overPhoto ? 0 : 1,
                      duration: const Duration(milliseconds: 200),
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                          child: ColoredBox(color: Ob.bg.withValues(alpha: .8)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A large title on a photo with frosted round buttons on the right.
class FoPhotoTitle extends StatelessWidget {
  const FoPhotoTitle(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, spacing: -0.4, shadows: Fo.photoShadow),
              ),
            ),
          ),
          for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 10), actions[i]],
        ],
      ),
    );
  }
}

/// A frosted round icon button for use over a photo.
class FoGlassButton extends StatelessWidget {
  const FoGlassButton({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FoPress(
    onTap: onTap,
    label: label,
    child: FoGlassCircle(child: Icon(icon, size: 20, color: Ob.cream)),
  );
}

/// A small frosted label on a photo ("HC 12.8").
class FoGlassTag extends StatelessWidget {
  const FoGlassTag(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        color: Colors.white.withValues(alpha: .22),
        child: Center(
          widthFactor: 1,
          child: Text(
            text,
            style: Fo.t(13, weight: FontWeight.w600, color: Colors.white),
          ),
        ),
      ),
    ),
  );
}

/// A square-ish gradient tile for a 2-up grid: icon, title, a big number and
/// a note, with a chevron because it opens something.
class FoTileCard extends StatelessWidget {
  const FoTileCard({super.key, required this.tone, required this.icon, required this.title, required this.value, required this.note, required this.onTap});
  final FoTone tone;
  final IconData icon;
  final String title;
  final String value;
  final String note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FoGradCard(
      tone: tone,
      radius: 20,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      label: '$title, $value $note',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, size: 18, color: Colors.white),
                ),
                const Spacer(),
                if (onTap != null) Icon(LucideIcons.chevronRight, size: 18, color: Colors.white.withValues(alpha: .75)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Fo.t(15, weight: FontWeight.w600, color: Colors.white, height: 20 / 15),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: Fo.t(30, weight: FontWeight.w700, color: Colors.white, height: 36 / 30),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Fo.t(13, weight: FontWeight.w600, color: Fo.onPhotoA(.88)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of a [FoList]: a coloured icon tile, a title, an optional grey
/// value and a chevron.
class FoRow {
  const FoRow(this.title, {this.tone = FoTone.grey, this.icon = LucideIcons.circle, this.leading, this.value, this.subtitle, this.onTap, this.semanticLabel, this.toggle, this.trailing});
  final String title;
  final FoTone tone;
  final IconData icon;

  /// Replaces the coloured icon tile, e.g. with a [FoCrest] club logo.
  final Widget? leading;

  /// What a screen reader says for the row, when the text alone isn't enough.
  final String? semanticLabel;
  final String? value;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Shows a switch in this state instead of the chevron; [onTap] flips it.
  final bool? toggle;

  /// Replaces the chevron, e.g. with a checkmark in a picker.
  final Widget? trailing;
}

/// An inset grouped list on a plain card, hairlines starting after the icons.
class FoList extends StatelessWidget {
  const FoList(this.rows, {super.key, this.color});
  final List<FoRow> rows;

  /// The card colour; defaults to the page card. Use [Fo.sheetCard] inside a [FoSheet].
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: color ?? Ob.cardFill,
        child: Column(children: [for (var i = 0; i < rows.length; i++) _row(rows[i], last: i == rows.length - 1)]),
      ),
    );
  }

  Widget _row(FoRow r, {required bool last}) {
    return Semantics(
      button: r.onTap != null && r.toggle == null,
      toggled: r.toggle,
      label: r.semanticLabel ?? [r.title, if (r.value != null) r.value!, if (r.subtitle != null) r.subtitle!].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: r.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                r.onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              r.leading ?? FoTile(r.tone, r.icon, size: 30, iconSize: 17),
              // A 30pt logo sits in an icon tile's slot, so it keeps the tile's gap and lines up with icon rows.
              SizedBox(width: r.leading == null || (r.leading is FoCrest && (r.leading as FoCrest).size <= 30) ? 12 : 14),
              Expanded(
                child: Container(
                  constraints: BoxConstraints(minHeight: r.subtitle == null ? 52 : 62),
                  padding: const EdgeInsets.only(right: 16),
                  decoration: BoxDecoration(
                    border: last ? null : Border(bottom: BorderSide(color: Fo.sep)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                              if (r.subtitle != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  r.subtitle!,
                                  style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (r.value != null) ...[
                        const SizedBox(width: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 170),
                          child: Text(
                            r.value!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Fo.t(17, color: Fo.sec),
                          ),
                        ),
                      ],
                      if (r.toggle != null) ...[
                        const SizedBox(width: 8),
                        CupertinoSwitch(value: r.toggle!, activeTrackColor: Fo.green, onChanged: r.onTap == null ? null : (_) => r.onTap!()),
                      ] else if (r.trailing != null) ...[
                        const SizedBox(width: 8),
                        r.trailing!,
                      ] else if (r.onTap != null) ...[const SizedBox(width: 8), Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev)],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A club's logo on a white rounded tile (the bundled logos are on white), or
/// [logoUrl] when the server has one. Clubs without a logo get their initial
/// in brand green as a fallback.
class FoCrest extends StatelessWidget {
  const FoCrest(this.clubName, {super.key, this.size = 40, this.radius = 10, this.logoUrl});
  final String clubName;
  final double size;
  final double radius;
  final String? logoUrl;

  static const _tint = ObColor(Color(0x1C2E7D1F), Color(0x2E6BBF3A));

  @override
  Widget build(BuildContext context) {
    final name = clubName.trim();
    final asset = CourseLogoHelper.getLogoAssetPath(name);
    final hasLogo = (logoUrl != null && logoUrl!.isNotEmpty) || asset != null;
    final initial = Center(child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: Fo.t(size * .42, weight: FontWeight.w700, color: Ob.lime)));
    Widget child = initial;
    if (logoUrl != null && logoUrl!.isNotEmpty) {
      child = Image.network(logoUrl!, fit: BoxFit.contain, errorBuilder: (_, _, _) => asset != null ? Image.asset(asset, fit: BoxFit.contain) : initial);
    } else if (asset != null) {
      child = Image.asset(asset, fit: BoxFit.contain, errorBuilder: (_, _, _) => initial);
    }
    return Semantics(
      label: '$name logo',
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        padding: hasLogo ? EdgeInsets.all(size * .06) : null,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: hasLogo ? Colors.white : _tint,
          borderRadius: BorderRadius.circular(radius),
          border: hasLogo ? Border.all(color: Fo.sep, width: .5) : null,
        ),
        child: child,
      ),
    );
  }
}

/// A frosted band behind the status bar, so content scrolling under it stays
/// clear of the clock. Put it last in a full-screen [Stack].
class FoStatusStrip extends StatelessWidget {
  const FoStatusStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: MediaQuery.paddingOf(context).top,
      child: IgnorePointer(
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: ColoredBox(color: Ob.bg.withValues(alpha: .8)),
          ),
        ),
      ),
    );
  }
}


/// A bottom sheet in the Folio style: grabber, a title with a grey close
/// button, then [children]. It scrolls when taller than the screen allows,
/// and lifts above the keyboard.

/// The status bar height in this layout's points. Read from the view, since a
/// bottom-sheet route hides it from MediaQuery, and converted through pixels
/// so it's right when the app is drawn scaled (see FitWidth).
double _statusBarTop(BuildContext context) {
  final view = View.of(context);
  return view.padding.top / MediaQuery.devicePixelRatioOf(context);
}

class FoSheet extends StatelessWidget {
  const FoSheet({super.key, required this.title, this.subtitle, required this.children, this.footer});
  final String title;
  final String? subtitle;
  final List<Widget> children;

  /// Pinned under the scrolling part, e.g. the main button.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        // Stays below the status bar, also when the keyboard is up.
        // (A bottom-sheet route hides the top inset from MediaQuery, so read it from the view.)
        constraints: BoxConstraints(maxHeight: mq.size.height - mq.viewInsets.bottom - _statusBarTop(context) - 12),
        decoration: BoxDecoration(color: Fo.sheet, borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 8),
          Center(child: Container(width: 36, height: 5, decoration: BoxDecoration(color: Fo.sec.withValues(alpha: .4), borderRadius: BorderRadius.circular(3)))),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 16, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Semantics(header: true, child: Text(title, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
                  ],
                ]),
              ),
              const SizedBox(width: 12),
              Semantics(
                button: true,
                label: 'Close',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  // 30pt circle in a 44pt target.
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(color: Fo.fill, shape: BoxShape.circle),
                        child: Icon(LucideIcons.x, size: 16, color: Fo.sec),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
          if (footer != null)
            Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, (mq.viewInsets.bottom > 0 ? 0 : mq.padding.bottom) + 12), child: footer!)
          else
            SizedBox(height: (mq.viewInsets.bottom > 0 ? 0 : mq.padding.bottom) + 12),
        ]),
      ),
    );
  }
}

/// An iOS-style segmented control: a grey track with the chosen segment
/// raised on a white (dark: grey) pill.
class FoSegmented<T> extends StatelessWidget {
  const FoSegmented({super.key, required this.options, required this.selected, required this.onChanged});
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  static const _sel = ObColor(Color(0xFFFFFFFF), Color(0xFF636366));

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(9)),
      child: Row(children: [
        for (final (value, label) in options)
          Expanded(
            child: Semantics(
              button: true,
              selected: value == selected,
              label: label,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (value == selected) return;
                  HapticFeedback.selectionClick();
                  onChanged(value);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == selected ? _sel : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: value == selected && !ObAppearance.isDark ? const [BoxShadow(color: Color(0x1F000000), blurRadius: 3, offset: Offset(0, 1))] : null,
                  ),
                  child: Text(label, maxLines: 1, style: Fo.t(13, weight: FontWeight.w600)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A change, Stocks style: a filled triangle pointing the way it moved, with
/// the amount under it. Green when it moved the good way, red when it moved
/// the bad way, grey with a dash when it didn't move. For a handicap or a
/// score, lower is better: pass [higherIsBetter] false and a fall shows green.
class FoTrend extends StatelessWidget {
  const FoTrend({super.key, required this.change, required this.value, this.higherIsBetter = true, this.fontSize = 15, this.onPhoto = false, this.semanticLabel});

  /// Signed: above zero went up, below went down, zero didn't move.
  final num change;

  /// What to show under the triangle, already formatted ("25%", "0.4").
  final String value;
  final bool higherIsBetter;
  final double fontSize;

  /// Over a photo: brighter colours and a soft shadow, like the other text there.
  final bool onPhoto;

  /// Read by VoiceOver in place of "Up 25%".
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final up = change > 0, down = change < 0;
    final good = higherIsBetter ? up : down;
    final Color color = onPhoto
        ? (!(up || down) ? Fo.onPhotoA(.8) : (good ? const Color(0xFF9BE26B) : const Color(0xFFFF6B60)))
        : (!(up || down) ? Fo.sec : (good ? Fo.green : Fo.destructive));
    final w = fontSize * .93, h = fontSize * .67;
    return Semantics(
      label: semanticLabel ?? (up ? 'Up $value' : (down ? 'Down $value' : 'No change')),
      excludeSemantics: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (up || down)
          CustomPaint(size: Size(w, h), painter: _FoTrianglePainter(color: color, up: up, shadow: onPhoto))
        else
          Container(width: w * .85, height: 3, margin: EdgeInsets.symmetric(vertical: (h - 3) / 2), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5))),
        SizedBox(height: fontSize * .27),
        Text(value, style: Fo.t(fontSize, weight: FontWeight.w700, color: color, height: 1.2, shadows: onPhoto ? Fo.photoShadow : null)),
      ]),
    );
  }
}

class _FoTrianglePainter extends CustomPainter {
  _FoTrianglePainter({required this.color, required this.up, this.shadow = false});
  final Color color;
  final bool up, shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final path = up
        ? (Path()
          ..moveTo(size.width / 2, 0)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height))
        : (Path()
          ..moveTo(0, 0)
          ..lineTo(size.width, 0)
          ..lineTo(size.width / 2, size.height));
    path.close();
    if (shadow) canvas.drawShadow(path, const Color(0x99000000), 3, false);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FoTrianglePainter old) => old.color != color || old.up != up || old.shadow != shadow;
}
