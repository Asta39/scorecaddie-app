import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/database/database.dart' as db;
import '../../core/models/achievement_model.dart';
import '../../core/services/achievement_progress.dart';
import '../../core/services/highlight_card_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/achievement_dialog.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/fo_share_card.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// Earned badge ids, in the order they were earned.
List<String> parseBadges(String? json) {
  if (json == null || json.isEmpty) return const [];
  try {
    final decoded = jsonDecode(json);
    if (decoded is List) return [for (final e in decoded) '$e'];
  } catch (_) {}
  return const [];
}

/// The filter at the top. Social and practice badges show under All.
enum _Show {
  all('All'),
  scoring('Scoring'),
  streaks('Streaks'),
  rounds('Rounds');

  const _Show(this.label);
  final String label;

  bool has(Achievement a) => switch (this) {
    _Show.all => true,
    _Show.scoring => a.category == AchievementCategory.scoring,
    _Show.streaks => a.category == AchievementCategory.consistency,
    _Show.rounds => a.category == AchievementCategory.activity || a.category == AchievementCategory.explorer,
  };
}

const _segSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _segSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));
const _greenTint = ObColor(Color(0x1C2E7D1F), Color(0x2E6BBF3A));
const _banner = 'assets/images/you-banner.webp';

/// Colours for the "Almost there" rows, in turn.
const _nearTones = [(FoTone.blue, Fo.blue), (FoTone.violet, Fo.violet), (FoTone.orange, Fo.orange)];

/// Every badge: the latest, how many and how many points, the ones nearly
/// earned with how close you are, then the shelf of earned and locked ones.
class AchievementsGalleryScreen extends ConsumerStatefulWidget {
  const AchievementsGalleryScreen({super.key});

  @override
  ConsumerState<AchievementsGalleryScreen> createState() => _AchievementsGalleryScreenState();
}

class _AchievementsGalleryScreenState extends ConsumerState<AchievementsGalleryScreen> {
  _Show _show = _Show.all;
  bool _allEarned = false;
  bool _allLocked = false;

  @override
  Widget build(BuildContext context) {
    final order = parseBadges(ref.watch(userProfileProvider).valueOrNull?.badgesJson);
    const all = Achievement.allAchievements;
    final byId = {for (final a in all) a.id: a};
    // Newest first.
    final earned = [for (final id in order.reversed) ?byId[id]];
    final earnedIds = earned.map((a) => a.id).toSet();
    final points = earned.fold<int>(0, (s, a) => s + a.points);
    final latest = earned.firstOrNull;
    final streak = ref.watch(streakProvider).valueOrNull;

    final progress = achievementProgress(
      rounds: ref.watch(roundsProvider).valueOrNull ?? const <db.Round>[],
      holes: ref.watch(statsHoleScoresProvider).valueOrNull ?? const {},
      clubs: ref.watch(clubsProvider).valueOrNull?.length ?? 0,
      weeklyStreak: streak?.count ?? 0,
    );
    final locked = all.where((a) => !earnedIds.contains(a.id)).toList();
    // Closest first; then badges with nothing to measure, to fill three rows.
    final measured = locked.where((a) => _show.has(a) && progress.containsKey(a.id)).toList()..sort((a, b) => progress[b.id]!.fraction.compareTo(progress[a.id]!.fraction));
    final near = [
      ...measured.take(3),
      if (measured.length < 3) ...locked.where((a) => _show.has(a) && !progress.containsKey(a.id) && a.category == AchievementCategory.scoring).take(3 - measured.length),
    ];

    final shownEarned = earned.where(_show.has).toList();
    final shownLocked = locked.where((a) => _show.has(a) && !near.contains(a)).toList();
    final streakNote = switch (streak?.status) {
      StreakStatus.safe => 'Played this week',
      StreakStatus.active || StreakStatus.atRisk => 'Play by Sunday',
      _ => 'Play once a week',
    };

    return FoPage(
      actions: [if (earned.isNotEmpty) FoRoundButton(LucideIcons.share, 'Share achievements', () => _share(earned, points, null))],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Achievements',
                  style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${earned.length} of ${all.length} unlocked · $points points',
                style: Fo.t(15, color: Fo.sec, height: 20 / 15),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _Segments(selected: _show, onChanged: (s) => setState(() => _show = s)),
        const SizedBox(height: 24),
        _Latest(latest: latest, onShare: latest == null ? null : () => _share(earned, points, latest)),
        const SizedBox(height: 24),
        FoStats([
          FoStat('Unlocked', '${earned.length}', '${(earned.length / all.length * 100).round()}% of all', Fo.green, unit: '/ ${all.length}'),
          FoStat('Points', '$points', latest == null ? 'None yet' : 'Latest +${latest.points}', Fo.blue),
          FoStat('Streak', '${streak?.count ?? 0}', streakNote, Fo.orange, unit: 'wk'),
        ]),
        if (near.isNotEmpty) ...[
          const SizedBox(height: 24),
          FoSection(
            title: 'Almost there',
            tone: FoTone.orange,
            icon: LucideIcons.target,
            child: _Card(children: [for (final (i, a) in near.indexed) _NearRow(a, progress[a.id], _nearTones[i % _nearTones.length])]),
          ),
        ],
        const SizedBox(height: 24),
        FoSection(
          title: 'Unlocked',
          tone: FoTone.green,
          icon: LucideIcons.award,
          link: shownEarned.length > 9 && !_allEarned ? 'See all ${shownEarned.length}' : null,
          onLink: () => setState(() => _allEarned = true),
          child: shownEarned.isEmpty
              ? _Empty(_show == _Show.all ? 'Play a round and the first ones start waking up.' : 'None of these yet. Keep playing.')
              : _Grid([for (final a in _allEarned ? shownEarned : shownEarned.take(9)) (a, true)]),
        ),
        if (shownLocked.isNotEmpty) ...[
          const SizedBox(height: 24),
          FoSection(
            title: 'Still to unlock',
            tone: FoTone.grey,
            icon: LucideIcons.lock,
            link: shownLocked.length > 9 && !_allLocked ? 'See all ${shownLocked.length}' : null,
            onLink: () => setState(() => _allLocked = true),
            child: _Grid([for (final a in _allLocked ? shownLocked : shownLocked.take(9)) (a, false)]),
          ),
        ],
      ],
    );
  }

  Future<void> _share(List<Achievement> earned, int points, Achievement? focus) async {
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(userProfileProvider).valueOrNull;
    final service = ref.read(highlightCardServiceProvider);
    final profileName = profile?.name.trim();
    final name = (profileName != null && profileName.isNotEmpty) ? profileName : (user?.displayName ?? 'Golfer');
    final avatar = profile?.avatarUrl ?? user?.photoUrl;
    final card = _ShareCard(earned: earned, points: points, focus: focus, name: name, avatarUrl: avatar);
    await FoShareCard.preload(context, banner: _banner, avatarUrl: avatar);
    if (!mounted) return;
    for (final a in [?focus, ...earned.take(6)]) {
      await precacheImage(AssetImage(a.avatarAsset), context, onError: (_, _) {});
      if (!mounted) return;
    }
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: focus == null ? 'Share your achievements' : 'Share ${focus.title}',
        subtitle: 'A card ready for WhatsApp or Instagram.',
        footer: FoPill(
          label: 'Share',
          icon: LucideIcons.share,
          background: Fo.green,
          foreground: Fo.onAccent,
          onTap: () {
            Navigator.pop(ctx);
            service.shareHighlight(cardWidget: card, context: context, text: focus == null ? '${earned.length} achievements unlocked on ScoreCaddie' : 'I just unlocked ${focus.title} on ScoreCaddie');
          },
        ),
        children: [
          Center(
            child: Container(
              width: 207,
              height: 368,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Fo.sep, width: .5),
                boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 24, offset: Offset(0, 8))],
              ),
              child: FittedBox(child: card),
            ),
          ),
        ],
      ),
    );
  }
}

class _Segments extends StatelessWidget {
  const _Segments({required this.selected, required this.onChanged});
  final _Show selected;
  final ValueChanged<_Show> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
    child: Row(
      children: [
        for (final s in _Show.values)
          Expanded(
            child: Semantics(
              button: true,
              selected: s == selected,
              label: s.label,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (s == selected) return;
                  HapticFeedback.selectionClick();
                  onChanged(s);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: s == selected ? _segSel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                  child: Text(
                    s.label,
                    maxLines: 1,
                    style: Fo.t(15, weight: s == selected ? FontWeight.w600 : FontWeight.w500, color: s == selected ? _segSelFg : null, height: 20 / 15),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The newest badge, big, with Share.
class _Latest extends StatelessWidget {
  const _Latest({required this.latest, required this.onShare});
  final Achievement? latest;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final a = latest;
    final white = Colors.white.withValues(alpha: .85);
    return FoGradCard(
      tone: FoTone.violet,
      label: a == null ? 'No achievements yet' : 'Latest: ${a.title}, ${a.description} ${a.points} points',
      onTap: a == null ? null : () => AchievementDialog.show(context, a),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), shape: BoxShape.circle),
                child: OverflowBox(
                  maxWidth: 104,
                  maxHeight: 104,
                  child: a == null ? AchievementAvatar(Achievement.allAchievements.first, earned: false, size: 104) : AchievementAvatar(a, earned: true, size: 104),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a == null ? 'Your first badge' : 'Latest',
                      style: Fo.t(13, weight: FontWeight.w600, color: white, height: 18 / 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      a?.title ?? 'Still asleep',
                      style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 28 / 22),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      a?.description ?? 'Finish a round and the first ones start waking up.',
                      style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (a != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FoPill(label: 'Share', onTap: onShare, background: Colors.white, foreground: const Color(0xFF7440D6), height: 40),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ExcludeSemantics(
                    child: Container(
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(20)),
                      child: Text(
                        '+${a.points} pts',
                        style: Fo.t(15, weight: FontWeight.w600, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: ColoredBox(
      color: Ob.cardFill,
      child: Column(
        children: [
          for (final (i, c) in children.indexed)
            Stack(
              children: [
                c,
                if (i < children.length - 1) Positioned(left: 84, right: 0, bottom: 0, child: Container(height: .5, color: Fo.sep)),
              ],
            ),
        ],
      ),
    ),
  );
}

/// A locked badge and how close you are to it.
class _NearRow extends StatelessWidget {
  const _NearRow(this.a, this.progress, this.tone);
  final Achievement a;
  final AchievementProgress? progress;
  final (FoTone, Color) tone;

  @override
  Widget build(BuildContext context) {
    final f = progress?.fraction ?? 0;
    return Semantics(
      button: true,
      label: '${a.title}, ${a.points} points. ${progress?.how ?? a.description} ${(f * 100).round()} percent there.',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => AchievementDialog.show(context, a, isEarned: false),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 84),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
            child: Row(
              children: [
                AchievementAvatar(a, earned: false, size: 60),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Expanded(
                            child: Text(
                              a.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${a.points} pts',
                            style: Fo.t(13, weight: FontWeight.w600, color: tone.$2, height: 18 / 13),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        progress?.how ?? a.description,
                        style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 6,
                        decoration: BoxDecoration(color: Fo.track, borderRadius: BorderRadius.circular(3)),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: f,
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(colors: [tone.$1.light, tone.$1.deep]),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Badges three to a row: the avatar, its name and its points.
class _Grid extends StatelessWidget {
  const _Grid(this.items);
  final List<(Achievement, bool)> items;

  @override
  Widget build(BuildContext context) {
    final rows = <List<(Achievement, bool)>>[for (var i = 0; i < items.length; i += 3) items.sublist(i, i + 3 > items.length ? items.length : i + 3)];
    return Column(
      children: [
        for (final (r, row) in rows.indexed) ...[
          if (r > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < 3; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: i < row.length ? _Badge(row[i].$1, earned: row[i].$2) : const SizedBox())],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.a, {required this.earned});
  final Achievement a;
  final bool earned;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${a.title}, ${earned ? 'unlocked' : 'locked'}, ${a.points} points',
    excludeSemantics: true,
    child: GestureDetector(
      onTap: () => AchievementDialog.show(context, a, isEarned: earned),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
        child: Column(
          children: [
            AchievementAvatar(a, earned: earned, size: 84),
            const SizedBox(height: 2),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Center(
                child: Text(
                  a.title,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: Fo.t(13, weight: FontWeight.w600, color: earned ? null : Fo.sec, height: 18 / 13),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: earned ? _greenTint : Fo.fill, borderRadius: BorderRadius.circular(11)),
              alignment: Alignment.center,
              child: Text(
                earned ? '+${a.points} pts' : '${a.points} pts',
                style: Fo.t(12, weight: FontWeight.w600, color: earned ? Fo.green : Fo.sec, height: 16 / 12),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
    child: Text(
      text,
      style: Fo.t(15, color: Fo.sec, height: 20 / 15),
    ),
  );
}

/// The card people share: one badge big, or the shelf.
class _ShareCard extends StatelessWidget {
  const _ShareCard({required this.earned, required this.points, required this.focus, required this.name, this.avatarUrl});
  final List<Achievement> earned;
  final int points;
  final Achievement? focus;
  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final f = focus;
    final total = Achievement.allAchievements.length;
    final white = Fo.onPhotoA(.9);
    return FoShareCard(
      banner: _banner,
      name: name,
      avatarUrl: avatarUrl,
      photoHeight: 340,
      hero: Padding(
        padding: const EdgeInsets.fromLTRB(4, 36, 4, 20),
        child: f != null
            ? Column(
                children: [
                  AchievementAvatar(f, earned: true, size: 170),
                  const SizedBox(height: 6),
                  Text(
                    'Unlocked',
                    style: Fo.t(15, weight: FontWeight.w600, color: white, shadows: Fo.photoShadow),
                  ),
                  Text(
                    f.title,
                    textAlign: TextAlign.center,
                    style: Fo.t(34, weight: FontWeight.w700, color: Fo.onPhoto, height: 41 / 34, shadows: Fo.photoShadow),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 40),
                  Text(
                    'Achievements',
                    style: Fo.t(15, weight: FontWeight.w600, color: white, shadows: Fo.photoShadow),
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${earned.length}'),
                        TextSpan(
                          text: ' of $total',
                          style: Fo.t(22, weight: FontWeight.w600, color: white),
                        ),
                      ],
                    ),
                    style: Fo.t(72, weight: FontWeight.w700, color: Fo.onPhoto, height: 1.1, spacing: -2, shadows: Fo.photoShadow),
                  ),
                  Text(
                    '$points points',
                    style: Fo.t(17, color: white, shadows: Fo.photoShadow),
                  ),
                ],
              ),
      ),
      body: f != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _shelfNote(f),
                // A few more from the shelf.
                if (earned.where((a) => a != f).isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _Grid([for (final a in earned.where((a) => a != f).take(3)) (a, true)]),
                ],
              ],
            )
          : _Grid([for (final a in earned.take(6)) (a, true)]),
    );
  }

  Widget _shelfNote(Achievement f) {
    final total = Achievement.allAchievements.length;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(f.description, style: Fo.t(17, height: 22 / 17)),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                '+${f.points} pts',
                style: Fo.t(15, weight: FontWeight.w600, color: Fo.green),
              ),
              const Spacer(),
              Text('${earned.length} of $total unlocked', style: Fo.t(15, color: Fo.sec)),
            ],
          ),
        ],
      ),
    );
  }
}
