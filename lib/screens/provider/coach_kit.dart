import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models/coaching_model.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// Shared pieces for the coach's pages, in the Folio style.

final coachKes = NumberFormat('#,###');

/// "KES 2,000".
String kes(num v) => 'KES ${coachKes.format(v)}';

/// "13.5k", "800": for the big figures in a stats strip.
String kesShort(num v) {
  if (v.abs() < 1000) return coachKes.format(v);
  final k = v / 1000;
  return '${k == k.roundToDouble() ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}k';
}

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

/// The colour a session wears on every coach page, from its kind of session.
FoTone sessionTone(CoachingSession s) => switch (s.sessionType.toLowerCase()) {
      'clinic' => FoTone.blue,
      'camp' => FoTone.orange,
      '1-on-1' || 'private' => FoTone.teal,
      _ => s.locationArea.toLowerCase().contains('putt') ? FoTone.violet : FoTone.green,
    };

IconData sessionIcon(CoachingSession s) => switch (s.sessionType.toLowerCase()) {
      'clinic' => LucideIcons.graduationCap,
      'camp' => LucideIcons.tent,
      '1-on-1' || 'private' => LucideIcons.user,
      _ => LucideIcons.users,
    };

/// Group, Clinic, Camp, Private.
String sessionKind(CoachingSession s) {
  final t = s.sessionType.trim();
  if (t.isEmpty) return 'Group';
  return t[0].toUpperCase() + t.substring(1);
}

/// "Chipping green", from the stored area.
String sessionArea(CoachingSession s) {
  final a = s.locationArea.trim().replaceAll('_', ' ').replaceAll('-', ' ');
  if (a.isEmpty) return s.location;
  final low = a.toLowerCase().replaceAll(' area', '');
  return low[0].toUpperCase() + low.substring(1);
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Tue and Thu · 17:30".
String sessionDays(CoachingSession s) {
  final d = [for (final n in [...s.daysOfWeek]..sort()) if (n >= 1 && n <= 7) _days[n - 1]];
  final days = d.length <= 1 ? d.join() : '${d.sublist(0, d.length - 1).join(', ')} and ${d.last}';
  final t = s.startTime.length >= 5 ? s.startTime.substring(0, 5) : s.startTime;
  return [if (days.isNotEmpty) days, if (t.isNotEmpty) t].join(' · ');
}

/// "Week 3 of 6", "Starts 9 Jan", or "Finished".
String sessionProgress(CoachingSession s, [DateTime? now]) {
  final n = now ?? DateTime.now();
  if (n.isBefore(s.startDate)) return 'Starts ${DateFormat('d MMM').format(s.startDate)}';
  if (n.isAfter(DateTime(s.endDate.year, s.endDate.month, s.endDate.day, 23, 59))) return 'Finished';
  final total = s.weeks > 0 ? s.weeks : ((s.endDate.difference(s.startDate).inDays / 7).ceil()).clamp(1, 99);
  final week = (n.difference(s.startDate).inDays ~/ 7 + 1).clamp(1, total);
  return 'Week $week of $total';
}

/// A tinted colour for a pill on a card.
Color tintOf(Color c) => c.withValues(alpha: ObAppearance.isDark ? .2 : .11);

/// The text colour that goes with a [FoTone] on the page (not on the gradient).
Color toneText(FoTone t) => switch (t) {
      FoTone.green => Fo.green,
      FoTone.blue => Fo.blue,
      FoTone.orange => Fo.orange,
      FoTone.violet => Fo.violet,
      FoTone.teal => const ObColor(Color(0xFF127F93), Color(0xFF45C6DC)),
      FoTone.pink => const ObColor(Color(0xFFC2304C), Color(0xFFFF6B86)),
      FoTone.indigo => const ObColor(Color(0xFF4D4AC8), Color(0xFF8583F2)),
      _ => Fo.sec,
    };

/// A small rounded label: "Full", "Owes", "New".
class CoachBadge extends StatelessWidget {
  const CoachBadge(this.text, {super.key, required this.color, this.height = 24});
  final String text;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: tintOf(color), borderRadius: BorderRadius.circular(height / 2)),
        child: Center(widthFactor: 1, child: Text(text, maxLines: 1, style: Fo.t(13, weight: FontWeight.w600, color: color))),
      );
}

/// A see-through label on a gradient card.
class CoachGlassBadge extends StatelessWidget {
  const CoachGlassBadge(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .22), borderRadius: BorderRadius.circular(13)),
        child: Center(widthFactor: 1, child: Text(text, style: Fo.t(13, weight: FontWeight.w600, color: Colors.white))),
      );
}

/// A player's photo, or their initials on their colour.
class CoachAvatar extends StatelessWidget {
  const CoachAvatar(this.name, {super.key, this.url, this.size = 40, this.ring});
  final String name;
  final String? url;
  final double size;

  /// A border, for avatars that overlap on a coloured card.
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final text = Center(
      child: Text(initialsOf(name), style: Fo.t(size * .35, weight: FontWeight.w700, color: Colors.white)),
    );
    final u = url;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: foAvatarTone(name).gradient,
          border: ring == null ? null : Border.all(color: ring!, width: 2),
        ),
        child: u == null || u.isEmpty ? text : Image.network(u, fit: BoxFit.cover, errorBuilder: (_, _, _) => text),
      ),
    );
  }
}

/// Up to six overlapping avatars.
class CoachAvatarStack extends StatelessWidget {
  const CoachAvatarStack(this.people, {super.key, this.size = 32, this.ring = const Color(0xE6FFFFFF), this.max = 6});
  final List<(String, String?)> people;
  final double size;
  final Color ring;
  final int max;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(max).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: size,
      width: size + (shown.length - 1) * (size - 8),
      child: Stack(children: [
        for (var i = 0; i < shown.length; i++)
          Positioned(left: i * (size - 8), child: CoachAvatar(shown[i].$1, url: shown[i].$2, size: size, ring: ring)),
      ]),
    );
  }
}

/// A section title, with a grey note or a green link on the right.
class CoachHeading extends StatelessWidget {
  const CoachHeading(this.title, {super.key, this.note, this.link, this.onLink, this.tone, this.icon});
  final String title;
  final String? note;
  final String? link;
  final VoidCallback? onLink;
  final FoTone? tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(children: [
        if (tone != null && icon != null) ...[FoTile(tone!, icon!), const SizedBox(width: 8)],
        Expanded(child: Semantics(header: true, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -.2)))),
        if (link != null)
          Semantics(
            link: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onLink,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Align(alignment: Alignment.centerRight, widthFactor: 1, child: Text(link!, style: Fo.t(17, color: Ob.lime))),
              ),
            ),
          )
        else if (note != null) ...[
          const SizedBox(width: 12),
          Text(note!, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ],
      ]),
    );
  }
}

/// A plain rounded card on the page.
class CoachCard extends StatelessWidget {
  const CoachCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.label, this.radius = 22});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final String? label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(radius)),
      child: child,
    );
    if (onTap == null) return card;
    return FoPress(onTap: onTap, label: label, child: card);
  }
}

/// A thin progress bar; the fill takes a tone's gradient.
class CoachBar extends StatelessWidget {
  const CoachBar(this.value, {super.key, required this.tone, this.height = 8, this.track});
  final double value;
  final FoTone tone;
  final double height;
  final Color? track;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: Container(
          height: height,
          color: track ?? Fo.track,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value.clamp(0, 1).toDouble(),
            child: Container(decoration: BoxDecoration(gradient: tone.gradient)),
          ),
        ),
      );
}

/// The two pill buttons at the foot of a gradient card: white, then see-through.
class CoachCardButtons extends StatelessWidget {
  const CoachCardButtons({super.key, required this.primary, required this.onPrimary, required this.tone, this.secondary, this.onSecondary});
  final String primary;
  final VoidCallback? onPrimary;
  final FoTone tone;
  final String? secondary;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    Widget pill(String label, VoidCallback? onTap, {required bool main}) => Expanded(
          child: FoPress(
            onTap: onTap,
            label: label,
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: main ? Colors.white : Colors.white.withValues(alpha: .2),
                borderRadius: BorderRadius.circular(22),
              ),
              alignment: Alignment.center,
              child: Text(label, style: Fo.t(15, weight: FontWeight.w600, color: main ? tone.deep : Colors.white)),
            ),
          ),
        );
    return Row(children: [
      pill(primary, onPrimary, main: true),
      if (secondary != null) ...[const SizedBox(width: 10), pill(secondary!, onSecondary, main: false)],
    ]);
  }
}

/// A list row with a player's avatar, two lines, and a badge or value at the end.
class CoachPersonRow extends StatelessWidget {
  const CoachPersonRow({
    super.key,
    required this.name,
    this.url,
    required this.subtitle,
    this.trailing,
    this.onTap,
    this.last = false,
    this.leading,
    this.chevron = true,
  });
  final String name;
  final String? url;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;
  final Widget? leading;

  /// The chevron after tappable rows; off when the trailing is itself the action.
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(children: [
            leading ?? CoachAvatar(name, url: url),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 62),
                padding: const EdgeInsets.only(right: 16),
                decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep))),
                child: Row(children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                        const SizedBox(height: 2),
                        Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                      ]),
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 10), trailing!],
                  if (onTap != null && chevron) ...[const SizedBox(width: 8), Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev)],
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Rows on one rounded card.
class CoachRows extends StatelessWidget {
  const CoachRows(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(color: Ob.cardFill, child: Column(children: children)),
      );
}

/// The big title at the top of a coach tab without a photo, with round
/// buttons on the right and a grey line under it.
class CoachTitle extends StatelessWidget {
  const CoachTitle(this.title, {super.key, this.line, this.actions = const []});
  final String title;
  final String? line;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -.4)))),
          for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 10), actions[i]],
        ]),
        if (line != null && line!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(line!, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ],
      ]),
    );
  }
}

/// A coach tab without a photo: safe-area aware, pull to refresh, room for the dock.
class CoachTabPage extends StatelessWidget {
  const CoachTabPage({super.key, required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    Widget list = ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 140),
      children: children,
    );
    if (onRefresh != null) list = RefreshIndicator.adaptive(onRefresh: onRefresh!, child: list);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Ob.overlay,
      child: Scaffold(
        backgroundColor: Ob.bg,
        body: DefaultTextStyle(style: Ob.textBase, child: SafeArea(bottom: false, child: list)),
      ),
    );
  }
}

/// A grey message on a card, for empty and error states.
class CoachEmpty extends StatelessWidget {
  const CoachEmpty(this.title, {super.key, this.body, this.action, this.onAction});
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => CoachCard(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
          if (body != null) ...[const SizedBox(height: 4), Text(body!, style: Fo.t(15, color: Fo.sec, height: 20 / 15))],
          if (action != null) ...[
            const SizedBox(height: 12),
            FoPress(
              onTap: onAction,
              label: action,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(color: Fo.green, borderRadius: BorderRadius.circular(20)),
                child: Center(widthFactor: 1, child: Text(action!, style: Fo.t(15, weight: FontWeight.w600, color: Fo.onAccent))),
              ),
            ),
          ],
        ]),
      );
}

/// Opens the share sheet with a session's details, for players to book.
void shareSession(CoachingSession s) {
  final when = sessionDays(s);
  Share.share(
    'Join my golf session "${s.name}"${s.location.isEmpty ? '' : ' at ${s.location}'}.\n'
    '${when.isEmpty ? '' : '$when\n'}'
    '${kes(s.pricePerSession)} a session\n'
    'Book it on ScoreCaddie.',
  );
}

/// Pill tabs on a card: the picked one is solid black (white in dark mode).
class CoachTabs<T> extends StatelessWidget {
  const CoachTabs({super.key, required this.options, required this.selected, required this.onChanged});
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Ob.cardFill,
        borderRadius: BorderRadius.circular(20),
        boxShadow: ObAppearance.isDark ? null : const [BoxShadow(color: Color(0x0F000000), blurRadius: 4, offset: Offset(0, 1))],
      ),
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
                  decoration: BoxDecoration(color: value == selected ? Ob.cream : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                  alignment: Alignment.center,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: Fo.t(15, weight: value == selected ? FontWeight.w600 : FontWeight.w500, color: value == selected ? Ob.bg : Ob.cream),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A session on a card: its tile, kind and place, when it runs, and how full it is.
class CoachSessionCard extends StatelessWidget {
  const CoachSessionCard(this.s, {super.key, required this.onTap});
  final CoachingSession s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = s.status == 'cancelled' ? FoTone.grey : sessionTone(s);
    final text = toneText(tone);
    final left = s.maxPlayers - s.enrollmentCount;
    final seats = s.status == 'cancelled'
        ? 'Cancelled'
        : (left <= 0 ? 'Full' : '$left ${left == 1 ? 'seat' : 'seats'} left');
    final progress = sessionProgress(s);
    Widget chip(String t) => Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: tintOf(text), borderRadius: BorderRadius.circular(12)),
          child: Center(widthFactor: 1, child: Text(t, maxLines: 1, style: Fo.t(13, weight: FontWeight.w600, color: text))),
        );
    return CoachCard(
      onTap: onTap,
      label: '${s.name}, ${sessionKind(s)}, ${sessionDays(s)}, $progress, $seats',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          FoTile(tone, sessionIcon(s), size: 44, radius: 12, iconSize: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
              const SizedBox(height: 1),
              Text([sessionKind(s), sessionArea(s)].where((e) => e.isNotEmpty).join(' · '), style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ),
          Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 6, children: [if (sessionDays(s).isNotEmpty) chip(sessionDays(s)), chip(progress)]),
        const SizedBox(height: 12),
        Row(children: [
          Text(seats, style: Fo.t(13, weight: FontWeight.w600, height: 18 / 13)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${s.enrollmentCount} of ${s.maxPlayers} · ${kes(s.pricePerSession)} a session',
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        CoachBar(s.maxPlayers == 0 ? 0 : s.enrollmentCount / s.maxPlayers, tone: tone),
      ]),
    );
  }
}

/// The colour a drill wears, from what it trains.
FoTone drillTone(String category) {
  final c = category.toLowerCase();
  if (c.contains('putt')) return FoTone.violet;
  if (c.contains('short') || c.contains('chip') || c.contains('bunker') || c.contains('pitch')) return FoTone.green;
  if (c.contains('swing') || c.contains('driv') || c.contains('iron') || c.contains('full')) return FoTone.blue;
  if (c.contains('fit')) return FoTone.teal;
  if (c.contains('mental')) return FoTone.pink;
  return FoTone.orange;
}

IconData drillIcon(String category) {
  final c = category.toLowerCase();
  if (c.contains('putt')) return LucideIcons.circleDot;
  if (c.contains('short') || c.contains('chip') || c.contains('bunker')) return LucideIcons.flag;
  if (c.contains('fit')) return LucideIcons.dumbbell;
  if (c.contains('mental')) return LucideIcons.brain;
  return LucideIcons.target;
}
