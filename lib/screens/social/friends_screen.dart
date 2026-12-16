import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/config/app_config.dart';
import '../../core/database/database.dart';
import '../../core/providers/club_feed_provider.dart';
import '../../core/services/friend_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';
import 'friend_code.dart';

enum _Show { friends, requests, suggested }

const _segSel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _segSelFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

/// Your friends with their handicaps and last rounds, requests waiting for
/// you, club members you might know, and your own code.
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key, this.addCode});

  /// A friend code from a scanned QR link, to confirm and send on open.
  final String? addCode;
  static final _handledCodes = <String>{};

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  final _search = TextEditingController();
  String _query = '';
  _Show _show = _Show.friends;
  final _asked = <String>{};
  final _sending = <String>{};

  @override
  void initState() {
    super.initState();
    final code = widget.addCode;
    if (code != null && FriendsScreen._handledCodes.add(code)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) addFriendByCode(context, ref, code);
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final friendsAsync = ref.watch(friendsProvider);
    final requests = ref.watch(friendRequestsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    final ids = {...?friendsAsync.valueOrNull?.map((f) => f.friendId), ...requests.map((r) => '${r['from']}')}.toList()..sort();
    final info = ref.watch(friendInfoProvider(ids.join(','))).valueOrNull ?? const <String, FriendInfo>{};
    // Lowest handicap first, like the column says; then by name.
    final friends = [...?friendsAsync.valueOrNull]..sort((a, b) {
        final c = (info[a.friendId]?.handicap ?? 99).compareTo(info[b.friendId]?.handicap ?? 99);
        return c != 0 ? c : (a.friendName ?? '').toLowerCase().compareTo((b.friendName ?? '').toLowerCase());
      });

    final q = _query.trim().toLowerCase();
    final code = FriendService.normalizeFriendCode(_query.trim());
    final shown = q.isEmpty ? friends : friends.where((f) => (f.friendName ?? '').toLowerCase().contains(q)).toList();
    final reqLabel = requests.isEmpty ? 'Requests' : 'Requests · ${requests.length}';

    return FoPage(
      onRefresh: () async {
        ref.invalidate(friendsProvider);
        ref.invalidate(friendRequestsProvider);
        ref.invalidate(friendInfoProvider);
      },
      actions: [
        FoRoundButton(LucideIcons.scanLine, 'Scan a friend code', () => scanFriendCode(context, ref)),
        FoRoundButton(LucideIcons.userPlus, 'Add a friend by code', _addByCode),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('Friends', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            const SizedBox(height: 2),
            Text(
              [
                '${friends.length} ${friends.length == 1 ? 'friend' : 'friends'}',
                if (requests.isNotEmpty) '${requests.length} ${requests.length == 1 ? 'request' : 'requests'}',
              ].join(' · '),
              style: Fo.t(15, color: Fo.sec, height: 20 / 15),
            ),
          ]),
        ),
        const SizedBox(height: 24),
        _searchField(),
        const SizedBox(height: 12),
        _Segments(
          labels: ['Friends', reqLabel, 'Suggested'],
          selected: _show.index,
          onChanged: (i) => setState(() => _show = _Show.values[i]),
        ),
        const SizedBox(height: 24),
        if (code != null) ...[
          _AddCodeRow(code: code, onTap: () => addFriendByCode(context, ref, code)),
          const SizedBox(height: 24),
        ],
        ...switch (_show) {
          _Show.friends => [
              if (q.isEmpty && requests.isNotEmpty) ...[
                _RequestCard(requests.first, info[requests.first['from']], onAnswer: _answer),
                const SizedBox(height: 24),
              ],
              _Head(q.isEmpty ? 'Your friends' : (shown.isEmpty ? 'No matches' : '${shown.length} ${shown.length == 1 ? 'friend' : 'friends'}'), trailing: shown.isEmpty ? null : 'Handicap'),
              const SizedBox(height: 10),
              if (friendsAsync.isLoading && friends.isEmpty)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator.adaptive()))
              else if (friends.isEmpty)
                const _Note('No friends yet. Scan someone’s code on the 1st tee, or share yours below.')
              else if (shown.isEmpty)
                _Note(code != null ? 'Add them with their code above.' : 'Nobody called “${_query.trim()}”. Try a first name, or type their friend code.')
              else
                _FriendList(friends: shown, info: info, onRemove: _remove),
              if (q.isEmpty) ...[
                const SizedBox(height: 24),
                const _Head('Your code'),
                const SizedBox(height: 10),
                const _CodeCard(),
                if (friends.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Swipe a friend left to remove them.', textAlign: TextAlign.center, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ],
              ],
            ],
          _Show.requests => [
              if (requests.isEmpty)
                const _Note('No requests waiting. When someone adds you, it shows up here.')
              else
                for (final (i, r) in requests.indexed) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _RequestCard(r, info[r['from']], onAnswer: _answer),
                ],
            ],
          _Show.suggested => [_suggested(friends, requests, q)],
        },
      ],
    );
  }

  Widget _searchField() => Container(
        height: 40,
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(LucideIcons.search, size: 18, color: Fo.sec),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _search,
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              autocorrect: false,
              style: Fo.t(17, height: 22 / 17),
              cursorColor: Fo.green,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Name or friend code',
                hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
              ),
            ),
          ),
          if (_query.isNotEmpty)
            FoPress(
              label: 'Clear search',
              onTap: () => setState(() {
                _search.clear();
                _query = '';
              }),
              child: Padding(padding: const EdgeInsets.all(8), child: Icon(LucideIcons.circleX, size: 18, color: Fo.sec)),
            ),
        ]),
      );

  /// Members of your club you aren't friends with yet, closest handicap first.
  Widget _suggested(List<Friend> friends, List<Map<String, dynamic>> requests, String q) {
    final club = ref.watch(activeClubProvider);
    if (club == null || club.status == 'pending') {
      return const _Note('Join a club and its members show up here as people to add.');
    }
    final me = ref.watch(authStateProvider).valueOrNull?.id;
    final myHi = ref.watch(userProfileProvider).valueOrNull?.handicap;
    final taken = {...friends.map((f) => f.friendId), ...requests.map((r) => '${r['from']}')};
    return ref.watch(activeClubMembersListProvider).when(
          loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator.adaptive())),
          error: (_, _) => const _Note('Can’t load your club’s members. Pull down to try again.'),
          data: (all) {
            final list = all
                .where((m) => m.status == 'active' && m.playerId != me && !taken.contains(m.playerId) && m.privacyLevel != 'Private')
                .where((m) => q.isEmpty || m.name.toLowerCase().contains(q))
                .toList()
              ..sort((a, b) => ((a.handicap ?? 99) - (myHi ?? 18)).abs().compareTo(((b.handicap ?? 99) - (myHi ?? 18)).abs()));
            if (list.isEmpty) return _Note(q.isEmpty ? 'You know everyone at ${club.clubName} already.' : 'Nobody called “${_query.trim()}” at ${club.clubName}.');
            final shown = list.take(12).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Head('From your club', trailing: myHi == null ? null : 'Nearest handicap'),
              const SizedBox(height: 10),
              _Rows(children: [
                for (final m in shown)
                  _SuggestRow(
                    member: m,
                    club: club.clubName,
                    tone: foAvatarTone(m.name),
                    asked: _asked.contains(m.playerId),
                    sending: _sending.contains(m.playerId),
                    onAdd: () => _ask(m),
                  ),
              ]),
            ]);
          },
        );
  }

  Future<void> _addByCode() async {
    final code = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CodeSheet(),
    );
    if (code != null && mounted) await addFriendByCode(context, ref, code);
  }

  Future<void> _answer(Map<String, dynamic> r, bool accept) async {
    HapticFeedback.selectionClick();
    final first = '${r['fromName'] ?? 'Golfer'}'.split(' ').first;
    if (AppConfig.demoMode) {
      ref.read(demoFriendRequestsProvider.notifier).update((l) => [for (final x in l) if (x['id'] != r['id']) x]);
      if (accept) {
        ref.read(demoFriendsProvider.notifier).update((l) => [
              ...l,
              Friend(id: -100 - l.length, userId: 'demo', friendId: '${r['from']}', friendName: r['fromName'] as String?, isCoach: false, isStudent: false, addedAt: DateTime.now()),
            ]);
      }
    } else {
      await ref.read(friendServiceProvider).respondToRequest('${r['id']}', accept);
      ref.invalidate(friendsProvider);
      if (accept) {
        final user = ref.read(authStateProvider).valueOrNull;
        if (user != null) ref.read(achievementServiceProvider).checkAllAchievements(user.id);
      }
    }
    if (!mounted) return;
    if (accept) TopNotification.showSuccess(context, 'You and $first are friends now');
  }

  Future<void> _ask(ClubMember m) async {
    HapticFeedback.selectionClick();
    final first = m.name.split(' ').first;
    if (AppConfig.demoMode && m.playerId.startsWith('demo-')) {
      setState(() => _asked.add(m.playerId));
      TopNotification.showSuccess(context, 'Request sent to $first');
      return;
    }
    setState(() => _sending.add(m.playerId));
    final result = await ref.read(friendServiceProvider).sendFriendRequest(m.playerId);
    if (!mounted) return;
    setState(() {
      _sending.remove(m.playerId);
      if (result == FriendRequestResult.sent || result == FriendRequestResult.alreadySent) _asked.add(m.playerId);
    });
    switch (result) {
      case FriendRequestResult.sent:
        TopNotification.showSuccess(context, 'Request sent to $first');
      case FriendRequestResult.nowFriends:
        TopNotification.showSuccess(context, '$first had already asked. You’re friends now.');
      case FriendRequestResult.alreadySent:
        TopNotification.showSuccess(context, 'You already asked $first. Waiting for them to accept.');
      case FriendRequestResult.alreadyFriends:
        TopNotification.showSuccess(context, 'You and $first are already friends.');
      case FriendRequestResult.self:
        break;
      case FriendRequestResult.failed:
        TopNotification.showError(context, 'Couldn’t send the request. Check your connection and try again.');
    }
  }

  Future<bool> _remove(Friend f) async {
    final name = f.friendName ?? 'this friend';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Remove $name?',
        subtitle: 'You’ll stop seeing each other’s rounds. You can add them again with their code.',
        footer: Row(children: [
          Expanded(child: FoPill(label: 'Keep', background: Fo.fill, foreground: Ob.cream, onTap: () => Navigator.pop(ctx, false))),
          const SizedBox(width: 10),
          Expanded(child: FoPill(label: 'Remove', background: Fo.destructive, foreground: Colors.white, onTap: () => Navigator.pop(ctx, true))),
        ]),
        children: const [],
      ),
    );
    if (ok != true) return false;
    if (AppConfig.demoMode) {
      ref.read(demoFriendsProvider.notifier).update((l) => [for (final x in l) if (x.friendId != f.friendId) x]);
    } else {
      await ref.read(friendServiceProvider).removeFriend(f.friendId);
      ref.invalidate(friendsProvider);
    }
    return true;
  }
}

/// Type a friend's code. Pops with the code; it owns its text controller,
/// so the field can finish sliding away before the controller goes.
class _CodeSheet extends StatefulWidget {
  const _CodeSheet();

  @override
  State<_CodeSheet> createState() => _CodeSheetState();
}

class _CodeSheetState extends State<_CodeSheet> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go() {
    final code = _c.text.trim();
    if (code.isNotEmpty) Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => FoSheet(
        title: 'Add by code',
        subtitle: 'It’s under Your code on their Friends page.',
        footer: FoPill(label: 'Find them', background: Fo.green, foreground: Fo.onAccent, onTap: _go),
        children: [
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(14)),
            child: TextField(
              controller: _c,
              autofocus: true,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _go(),
              cursorColor: Fo.green,
              style: Fo.t(22, weight: FontWeight.w600, spacing: 1.5),
              decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: 'SC-XXXX-XXXX', hintStyle: Fo.t(22, weight: FontWeight.w600, color: Fo.sec, spacing: 1.5)),
            ),
          ),
        ],
      );
}

class _Segments extends StatelessWidget {
  const _Segments({required this.labels, required this.selected, required this.onChanged});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          for (final (i, l) in labels.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selected,
                label: l,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (i == selected) return;
                    HapticFeedback.selectionClick();
                    onChanged(i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: i == selected ? _segSel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                    child: Text(l, maxLines: 1, style: Fo.t(15, weight: i == selected ? FontWeight.w600 : FontWeight.w500, color: i == selected ? _segSelFg : null, height: 20 / 15)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class _Head extends StatelessWidget {
  const _Head(this.title, {this.trailing});
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
          if (trailing != null) Text(trailing!, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ]),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Text(text, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
      );
}

/// A photo if they have one, otherwise their initials on a colour.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, this.url, required this.size, required this.tone, this.onColor = false});
  final String name;
  final String? url;
  final double size;
  final FoTone tone;

  /// White disc with green initials, for the green request card.
  final bool onColor;

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final text = Center(child: Text(initials(name), style: Fo.t(size * .37, weight: FontWeight.w700, color: onColor ? FoTone.green.deep : Colors.white)));
    final u = url;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(shape: BoxShape.circle, color: onColor ? Colors.white : null, gradient: onColor ? null : tone.gradient),
        child: u == null || u.isEmpty ? text : Image.network(u, fit: BoxFit.cover, errorBuilder: (_, _, _) => text),
      ),
    );
  }
}

/// Rows on one card, with insets hairlines between them.
class _Rows extends StatelessWidget {
  const _Rows({required this.children});
  final List<Widget> children;
  static const inset = 72.0;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(children: [
            for (final (i, c) in children.indexed)
              Stack(children: [
                c,
                if (i < children.length - 1) Positioned(left: inset, right: 0, bottom: 0, child: Container(height: .5, color: Fo.sep)),
              ]),
          ]),
        ),
      );
}

/// "Muthaiga Golf Club" → "Muthaiga", "Karen Country Club" → "Karen CC".
String _short(String course) => course
    .replaceAll(RegExp(r'\s+Golf\s*(&|and)\s*Country Club$', caseSensitive: false), ' G&CC')
    .replaceAll(RegExp(r'\s+Country Club$', caseSensitive: false), ' CC')
    .replaceAll(RegExp(r'\s+Golf Club$', caseSensitive: false), '')
    .trim();

/// "Sun", "Last week", "4 Dec": when a round was played.
String _when(DateTime at) {
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return DateFormat('EEE').format(at);
  if (days < 14) return 'Last week';
  return DateFormat('d MMM').format(at);
}

class _FriendList extends StatelessWidget {
  const _FriendList({required this.friends, required this.info, required this.onRemove});
  final List<Friend> friends;
  final Map<String, FriendInfo> info;
  final Future<bool> Function(Friend) onRemove;

  @override
  Widget build(BuildContext context) => _Rows(children: [
        for (final f in friends)
          Dismissible(
            key: ValueKey(f.friendId),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              color: Fo.destructive,
              child: const Icon(LucideIcons.trash2, color: Colors.white, size: 20),
            ),
            confirmDismiss: (_) => onRemove(f),
            child: _FriendRow(f, info[f.friendId], foAvatarTone(f.friendName ?? '')),
          ),
      ]);
}

class _FriendRow extends StatelessWidget {
  const _FriendRow(this.f, this.info, this.tone);
  final Friend f;
  final FriendInfo? info;
  final FoTone tone;

  @override
  Widget build(BuildContext context) {
    final name = f.friendName ?? 'Golfer';
    final i = info;
    final course = i?.lastCourse?.trim();
    final hasRound = i?.lastAt != null && course != null && course.isNotEmpty;
    final role = f.isCoach ? 'Your coach' : (f.isStudent ? 'Your student' : null);
    final change = i?.change;
    final (moveText, moveColor) = switch (change) {
      null => (null, Fo.sec),
      final c when c.abs() < .05 => ('No change', Fo.sec),
      final c when c < 0 => ('▼ ${c.abs().toStringAsFixed(1)}', Fo.green),
      final c => ('▲ ${c.toStringAsFixed(1)}', Fo.destructive),
    };
    final last = hasRound ? '${_when(i!.lastAt!)} at ${_short(course)}${i.lastScore == null ? '' : ' · ${i.lastScore}'}' : null;

    return Semantics(
      button: true,
      label: [
        name,
        ?role,
        if (last != null) 'Last played $last',
        if (i?.handicap != null) 'Handicap ${i!.handicap!.toStringAsFixed(1)}',
        if (moveText != null && change != null) change.abs() < .05 ? 'no change' : '${change < 0 ? 'down' : 'up'} ${change.abs().toStringAsFixed(1)}',
      ].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => context.push('/player/${f.friendId}?name=${Uri.encodeComponent(name)}'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            child: Row(children: [
              _Avatar(name: name, url: f.friendAvatar, size: 44, tone: tone),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                  const SizedBox(height: 1),
                  if (hasRound)
                    Row(children: [
                      FoCrest(course, size: 16, radius: 4),
                      const SizedBox(width: 5),
                      Expanded(child: Text(last!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13))),
                    ])
                  else
                    Text(role ?? 'No rounds yet', maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ]),
              ),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(i?.handicap?.toStringAsFixed(1) ?? '–', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                if (moveText != null) Text(moveText, style: Fo.t(12, weight: FontWeight.w600, color: moveColor, height: 16 / 12)),
              ]),
              const SizedBox(width: 6),
              Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A request waiting for you: who, their handicap, Accept or Decline.
class _RequestCard extends StatelessWidget {
  const _RequestCard(this.r, this.info, {required this.onAnswer});
  final Map<String, dynamic> r;
  final FriendInfo? info;
  final Future<void> Function(Map<String, dynamic>, bool) onAnswer;

  @override
  Widget build(BuildContext context) {
    final name = '${r['fromName'] ?? 'Golfer'}';
    final i = info;
    final course = i?.lastCourse?.trim();
    final hasRound = i?.lastAt != null && course != null && course.isNotEmpty;
    final white = Colors.white.withValues(alpha: .92);
    return Semantics(
      container: true,
      label: 'Friend request from $name',
      child: FoGradCard(
        tone: FoTone.green,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Wants to connect', style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15)),
          const SizedBox(height: 14),
          Row(children: [
            _Avatar(name: name, url: r['fromAvatar'] as String?, size: 60, tone: FoTone.green, onColor: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 28 / 22)),
                if (i?.handicap != null) ...[
                  const SizedBox(height: 2),
                  Text('Handicap ${i!.handicap!.toStringAsFixed(1)}', style: Fo.t(15, color: white, height: 20 / 15)),
                ],
                if (hasRound) ...[
                  const SizedBox(height: 2),
                  Row(children: [
                    FoCrest(course, size: 16, radius: 4),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text('${_when(i!.lastAt!)} at ${_short(course)}${i.lastScore == null ? '' : ' · ${i.lastScore}'}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Colors.white.withValues(alpha: .85), height: 18 / 13)),
                    ),
                  ]),
                ],
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: FoPill(label: 'Accept', height: 40, background: Colors.white, foreground: FoTone.green.deep, onTap: () => onAnswer(r, true))),
            const SizedBox(width: 10),
            Expanded(child: FoPill(label: 'Decline', height: 40, background: Colors.white.withValues(alpha: .2), foreground: Colors.white, onTap: () => onAnswer(r, false))),
          ]),
        ]),
      ),
    );
  }
}

class _SuggestRow extends StatelessWidget {
  const _SuggestRow({required this.member, required this.club, required this.tone, required this.asked, required this.sending, required this.onAdd});
  final ClubMember member;
  final String club;
  final FoTone tone;
  final bool asked;
  final bool sending;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final hi = member.handicap;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 68),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          _Avatar(name: member.name, url: member.avatarUrl, size: 44, tone: tone),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(member.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
              const SizedBox(height: 1),
              Row(children: [
                FoCrest(club, size: 16, radius: 4),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(hi == null ? club : 'Handicap ${hi.toStringAsFixed(1)} · ${_short(club)}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ),
              ]),
            ]),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 82,
            child: FoPill(
              label: asked ? 'Asked' : (sending ? '…' : 'Add'),
              height: 30,
              fontSize: 15,
              background: asked ? Fo.fill : _segSel,
              foreground: asked ? Fo.sec : _segSelFg,
              onTap: asked || sending ? null : onAdd,
            ),
          ),
        ]),
      ),
    );
  }
}

/// Shown when the search box holds a friend code.
class _AddCodeRow extends StatelessWidget {
  const _AddCodeRow({required this.code, required this.onTap});
  final String code;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FoPress(
        label: 'Add the golfer with code $code',
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Row(children: [
            const FoTile(FoTone.green, LucideIcons.userPlus, size: 36, radius: 10, iconSize: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Add $code', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                Text('Look up this friend code', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
              ]),
            ),
            Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
          ]),
        ),
      );
}

/// Your QR and code, with Share.
class _CodeCard extends ConsumerWidget {
  const _CodeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(userProfileProvider).valueOrNull?.friendCode;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Row(children: [
        FoPress(
          label: 'Show your code bigger',
          onTap: () => showMyFriendCode(context, ref),
          child: Container(
            width: 96,
            height: 96,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: Fo.sep, width: .5)),
            child: code == null
                ? const Center(child: Icon(LucideIcons.qrCode, color: Colors.black, size: 40))
                : QrImageView(
                    data: 'scorecaddie://friend/add/$code',
                    padding: EdgeInsets.zero,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                  ),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(code ?? 'Making your code…', style: Fo.t(20, weight: FontWeight.w700, height: 26 / 20, spacing: .2).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            const SizedBox(height: 6),
            Text('Friends scan this on the 1st tee to add you.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            const SizedBox(height: 10),
            SizedBox(
              width: 134,
              child: FoPill(
                label: 'Copy code',
                icon: LucideIcons.copy,
                height: 34,
                fontSize: 15,
                background: _segSel,
                foreground: _segSelFg,
                onTap: code == null
                    ? () => showMyFriendCode(context, ref)
                    : () {
                        HapticFeedback.selectionClick();
                        Clipboard.setData(ClipboardData(text: code));
                        TopNotification.showSuccess(context, 'Code copied. Paste it to a friend.');
                      },
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}
