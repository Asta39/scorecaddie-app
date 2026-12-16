import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/models/notification_model.dart';
import '../../core/services/notification_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// The inbox, opened from the bell: new first, then earlier ones.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t.toLocal());
    if (d.inMinutes < 1) return 'Just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    if (d.inDays == 1) return 'Yesterday';
    if (d.inDays < 7) return '${d.inDays} days ago';
    return '${t.toLocal().day}/${t.toLocal().month}';
  }

  static (FoTone, IconData) _look(AppNotification n) => switch (n.type) {
        NotificationType.personalBest => (FoTone.orange, LucideIcons.trophy),
        NotificationType.handicapImproved => (FoTone.green, LucideIcons.trendingDown),
        NotificationType.leaderboardRankUp => (FoTone.indigo, LucideIcons.arrowUp),
        NotificationType.leaderboardRankDown => (FoTone.grey, LucideIcons.arrowDown),
        NotificationType.enteredTopTen => (FoTone.violet, LucideIcons.medal),
        NotificationType.friendJoined => (FoTone.teal, LucideIcons.userPlus),
        NotificationType.friendCompletedRound => (FoTone.blue, LucideIcons.flag),
        NotificationType.friendOvertook => (FoTone.pink, LucideIcons.users),
      };

  /// Where a notification leads. Tabs are switched to; other pages pushed.
  static void _open(BuildContext context, AppNotification n) => switch (n.type) {
        NotificationType.friendJoined || NotificationType.friendCompletedRound || NotificationType.friendOvertook => context.push('/profile/friends'),
        NotificationType.leaderboardRankUp || NotificationType.leaderboardRankDown || NotificationType.enteredTopTen => context.push('/leaderboard'),
        NotificationType.handicapImproved => context.push('/profile/handicap'),
        NotificationType.personalBest => context.go('/analytics'),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(unreadNotificationsProvider);
    final notes = async.valueOrNull ?? const <AppNotification>[];
    final fresh = notes.where((n) => !n.read).toList();
    final earlier = notes.where((n) => n.read).toList();
    final role = ref.watch(userProfileProvider).valueOrNull?.role?.toLowerCase();
    final what = switch (role) {
      'coach' => 'Bookings, payments and session reminders show up here.',
      'caddie' => 'Bookings and calls show up here.',
      _ => 'Friends’ rounds, leaderboard moves and handicap changes show up here.',
    };

    FoList list(List<AppNotification> items) => FoList([
          for (final n in items)
            FoRow(
              n.title,
              tone: _look(n).$1,
              icon: _look(n).$2,
              subtitle: [if (n.body.isNotEmpty) n.body, _ago(n.createdAt)].join('\n'),
              semanticLabel: '${n.read ? '' : 'New. '}${n.title}. ${n.body} ${_ago(n.createdAt)}',
              trailing: n.read ? null : Container(width: 10, height: 10, decoration: BoxDecoration(color: Fo.blue, shape: BoxShape.circle)),
              onTap: () {
                if (!n.read) ref.read(notificationServiceProvider).markAsRead(n.id);
                _open(context, n);
              },
            ),
        ]);

    return FoPage(
      onRefresh: () async => ref.invalidate(unreadNotificationsProvider),
      actions: [
        if (fresh.isNotEmpty)
          Semantics(
            button: true,
            child: GestureDetector(
              onTap: () => ref.read(notificationServiceProvider).markAllAsRead(),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
                child: Text('Mark all read', style: Fo.t(15, weight: FontWeight.w600, color: Fo.blue)),
              ),
            ),
          ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('Notifications', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            const SizedBox(height: 4),
            Text(
              async.isLoading && notes.isEmpty
                  ? 'Checking…'
                  : fresh.isEmpty
                      ? 'You’re all caught up'
                      : '${fresh.length} new',
              style: Fo.t(15, color: Fo.sec, height: 20 / 15),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        if (async.isLoading && notes.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if (notes.isEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Column(children: [
              const FoTile(FoTone.blue, LucideIcons.bell, size: 52, radius: 15, iconSize: 26),
              const SizedBox(height: 14),
              Text('Nothing here yet', style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20)),
              const SizedBox(height: 4),
              Text(what, textAlign: TextAlign.center, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          )
        else ...[
          if (fresh.isNotEmpty) FoSection(title: 'New', tone: FoTone.blue, icon: LucideIcons.bellDot, child: list(fresh)),
          if (fresh.isNotEmpty && earlier.isNotEmpty) const SizedBox(height: 28),
          if (earlier.isNotEmpty) FoSection(title: 'Earlier', tone: FoTone.grey, icon: LucideIcons.history, child: list(earlier)),
        ],
      ],
    );
  }
}
