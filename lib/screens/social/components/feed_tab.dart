import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/providers/club_feed_provider.dart';
import '../../../core/providers/club_reactions_provider.dart';
import '../../../widgets/folio/fo_reaction_bar.dart';
import '../../../widgets/folio/folio.dart';
import '../../../widgets/top_notification.dart';
import '../../onboarding/ob_style.dart';
import 'overview_tab.dart' show clubAgo;

const _strip = ObColor(Color(0x14767680), Color(0x0FFFFFFF));

/// "2H", "YESTERDAY", "3D", "12 NOV": the time in a post's eyebrow.
String _agoShort(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'NOW';
  if (diff.inMinutes < 60) return '${diff.inMinutes}M';
  if (diff.inHours < 24) return '${diff.inHours}H';
  if (diff.inDays == 1) return 'YESTERDAY';
  if (diff.inDays < 7) return '${diff.inDays}D';
  if (diff.inDays < 28) return '${diff.inDays ~/ 7}W';
  return DateFormat(d.year == DateTime.now().year ? 'd MMM' : 'd MMM y').format(d).toUpperCase();
}

/// A post's photo: bundled with the app (demo builds) or from the server.
Widget clubPostImage(String url, {double? width, double? height, BoxFit fit = BoxFit.cover}) {
  Widget fallback(BuildContext _, Object _, StackTrace? _) => SizedBox(width: width, height: height);
  return url.startsWith('assets/')
      ? Image.asset(url, width: width, height: height, fit: fit, errorBuilder: fallback)
      : Image.network(url, width: width, height: height, fit: fit, errorBuilder: fallback);
}

/// Club → Feed: the club's posts, newest first, each with reactions.
class ClubFeedTab extends ConsumerWidget {
  const ClubFeedTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final club = ref.watch(activeClubProvider);
    final memberships = ref.watch(userClubMembershipsProvider);
    if (memberships.hasValue && club == null) {
      return const ClubNote(icon: LucideIcons.newspaper, title: 'No club feed yet', body: 'Join your club to see its news and react to posts.');
    }
    if (club?.status == 'pending') {
      return const ClubNote(icon: LucideIcons.hourglass, title: 'Waiting for the club', body: 'You’ll see the feed once the club confirms you.');
    }
    return ref.watch(activeClubFeedProvider).when(
          loading: () => const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator.adaptive())),
          error: (_, _) => const ClubNote(icon: LucideIcons.wifiOff, title: 'Can’t load the feed', body: 'Check your connection and pull down to try again.'),
          data: (posts) {
            final feed = posts.where((p) => p.postType != 'competition').toList();
            if (feed.isEmpty) {
              return ClubNote(icon: LucideIcons.newspaper, title: 'Nothing posted yet', body: 'News from ${club?.clubName ?? 'your club'} shows up here.');
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < feed.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  ClubPostCard(feed[i], club: club?.clubName ?? ''),
                ],
              ],
            );
          },
        );
  }
}

class ClubNote extends StatelessWidget {
  const ClubNote({super.key, required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        children: [
          Icon(icon, size: 28, color: Fo.sec),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
          const SizedBox(height: 4),
          Text(body, textAlign: TextAlign.center, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ],
      ),
    );
  }
}

/// A club post in the feed: who posted it, the headline, the start of the
/// text, its photo and the reactions. Tap to read it all.
class ClubPostCard extends StatelessWidget {
  const ClubPostCard(this.p, {super.key, required this.club});
  final ClubPost p;
  final String club;

  @override
  Widget build(BuildContext context) {
    final img = p.imageUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: Ob.cardFill,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              label: '${p.authorName}: ${p.title}. ${clubAgo(p.createdAt)}',
              hint: 'Opens the post',
              excludeSemantics: true,
              child: FoPress(
                onTap: () => showClubPost(context, p, club: club),
                child: ColoredBox(
                  color: Ob.cardFill,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 34,
                        color: _strip,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            FoCrest(club, size: 20, radius: 5),
                            const SizedBox(width: 8),
                            Expanded(child: Text(p.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15))),
                            if (p.postType == 'result' || p.postType == 'fixture')
                              Text(p.postType == 'result' ? 'Result' : 'Fixture', style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${club.toUpperCase()} · ${_agoShort(p.createdAt)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(12, weight: FontWeight.w700, color: Fo.sec, height: 16 / 12, spacing: 1.6)),
                            const SizedBox(height: 4),
                            Text(p.title, style: Fo.t(22, weight: FontWeight.w700, height: 27 / 22, spacing: -0.3)),
                            if (p.content.trim().isNotEmpty && p.content.trim() != p.title.trim()) ...[
                              const SizedBox(height: 4),
                              Text(p.content.trim(), maxLines: 3, overflow: TextOverflow.ellipsis, style: Fo.t(17, color: Fo.sec, height: 22 / 17)),
                            ],
                          ],
                        ),
                      ),
                      if (img != null && img.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                          child: ClipRRect(borderRadius: BorderRadius.circular(14), child: clubPostImage(img, height: 196)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: ClubPostReactions(
                p,
                trailing: Semantics(
                  button: true,
                  label: 'Share post',
                  excludeSemantics: true,
                  child: FoPress(
                    onTap: () => shareClubPost(p, club: club),
                    child: Padding(padding: const EdgeInsets.all(5), child: Icon(LucideIcons.share, size: 20, color: Fo.sec)),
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

void shareClubPost(ClubPost p, {required String club}) {
  Share.share([p.title, if (p.content.trim().isNotEmpty && p.content.trim() != p.title.trim()) p.content.trim(), if (club.isNotEmpty) '$club, on ScoreCaddie'].join('\n\n'), subject: p.title);
}

/// The reaction bar for one post, wired to the club's shared reactions.
class ClubPostReactions extends ConsumerWidget {
  const ClubPostReactions(this.p, {super.key, this.trailing});
  final ClubPost p;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(clubReactionsProvider).valueOrNull ?? const <String, PostReactions>{};
    final notifier = ref.read(clubReactionsProvider.notifier);
    final me = notifier.me;
    final post = all[p.id] ?? const <String, Set<String>>{};
    return FoReactionBar(
      emojis: clubReactionEmojis,
      reactions: [for (final e in post.entries) FoReaction(e.key, e.value.length, mine: me != null && e.value.contains(me))],
      onToggle: (emoji) async {
        final ok = await ref.read(clubReactionsProvider.notifier).toggle(p.id, emoji);
        if (!ok && context.mounted) TopNotification.showError(context, 'Couldn’t save your reaction. Try again.');
      },
      onShowWho: (emoji) => _showWho(context, ref, p, first: emoji),
      trailing: trailing,
    );
  }
}

/// Who reacted to a post, emoji by emoji, starting with the one held.
void _showWho(BuildContext context, WidgetRef ref, ClubPost p, {required String first}) {
  final post = ref.read(clubReactionsProvider).valueOrNull?[p.id] ?? const <String, Set<String>>{};
  final me = ref.read(clubReactionsProvider.notifier).me;
  final order = [first, for (final e in clubReactionEmojis) if (e != first && post.containsKey(e)) e, for (final e in post.keys) if (e != first && !clubReactionEmojis.contains(e)) e];
  final total = post.values.fold<int>(0, (a, s) => a + s.length);
  final names = clubReactorNames({for (final s in post.values) ...s}, me: me);
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FoSheet(
      title: 'Reactions',
      subtitle: '$total ${total == 1 ? 'reaction' : 'reactions'} on “${p.title}”',
      children: [
        FutureBuilder<Map<String, String>>(
          future: names,
          builder: (context, snap) {
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator.adaptive()));
            final n = snap.data!;
            return Container(
              decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(16)),
              child: Column(
                children: [
                  for (final (i, e) in order.where((e) => (post[e] ?? const {}).isNotEmpty).indexed) ...[
                    if (i > 0) Padding(padding: const EdgeInsets.only(left: 60), child: Container(height: 0.5, color: Fo.sep)),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 32, child: Text(e, style: foEmoji(22))),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${post[e]!.length}', style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
                                const SizedBox(height: 2),
                                Text(
                                  ([for (final id in post[e]!) n[id] ?? 'A member']..sort((a, b) => a == 'You' ? -1 : (b == 'You' ? 1 : a.compareTo(b)))).join(', '),
                                  style: Fo.t(15, color: Fo.sec, height: 20 / 15),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    ),
  );
}

/// The whole post, in a sheet, with its reactions.
void showClubPost(BuildContext context, ClubPost p, {required String club}) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FoSheet(
      title: p.title,
      subtitle: '${p.authorName} · ${clubAgo(p.createdAt)}',
      children: [
        if (p.imageUrl case final img? when img.isNotEmpty) ...[
          ClipRRect(borderRadius: BorderRadius.circular(14), child: clubPostImage(img)),
          const SizedBox(height: 14),
        ],
        if (p.content.trim().isNotEmpty && p.content.trim() != p.title.trim())
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(p.content, style: Fo.t(17, height: 24 / 17)),
          ),
        if (p.postType != 'competition') ...[
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ClubPostReactions(
              p,
              trailing: Semantics(
                button: true,
                label: 'Share post',
                excludeSemantics: true,
                child: FoPress(
                  onTap: () => shareClubPost(p, club: club),
                  child: Padding(padding: const EdgeInsets.all(5), child: Icon(LucideIcons.share, size: 20, color: Fo.sec)),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}
