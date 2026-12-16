import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/config/app_config.dart';
import '../../../core/demo/demo_club.dart';
import '../../../core/providers/club_feed_provider.dart';
import '../../../core/services/friend_service.dart';
import '../../../providers/auth_providers.dart';
import '../../../providers/social_providers.dart';
import '../../../widgets/folio/fo_stat_card.dart';
import '../../../widgets/folio/folio.dart';
import '../../../widgets/top_notification.dart';
import '../../onboarding/ob_style.dart';
import 'feed_tab.dart' show ClubNote;

const _label = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));

/// Avatar colours for friends, in turn.
const _avatars = [
  ObColor(Color(0xFFE5304F), Color(0xFFFF375F)),
  ObColor(Color(0xFF1A97AD), Color(0xFF40C8E0)),
  ObColor(Color(0xFFEE7A00), Color(0xFFFF9F0A)),
  ObColor(Color(0xFF4D4AC8), Color(0xFF7D7AFF)),
];

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

/// "HC 10.2", or nothing when the member keeps it private.
String? _hc(ClubMember m) => m.privacyLevel == 'Public' && m.handicap != null ? 'HC ${m.handicap!.toStringAsFixed(1)}' : null;

/// Club → Members: your friends at the club, then everyone A to Z, with a
/// search and a letter index to jump through the list.
class ClubMembersTab extends ConsumerStatefulWidget {
  const ClubMembersTab({super.key});

  @override
  ConsumerState<ClubMembersTab> createState() => _ClubMembersTabState();
}

class _ClubMembersTabState extends ConsumerState<ClubMembersTab> {
  final _search = TextEditingController();
  String _query = '';

  /// Members you've asked this session (the server keeps the real requests).
  final _asked = <String>{};
  final _sending = <String>{};
  final _keys = <String, GlobalKey>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add(ClubMember m) async {
    HapticFeedback.selectionClick();
    if (AppConfig.demoMode && m.playerId.startsWith('demo-')) {
      setState(() => _asked.add(m.playerId));
      TopNotification.showSuccess(context, 'Request sent to ${m.name.split(' ').first}');
      return;
    }
    setState(() => _sending.add(m.playerId));
    final result = await ref.read(friendServiceProvider).sendFriendRequest(m.playerId);
    if (!mounted) return;
    setState(() {
      _sending.remove(m.playerId);
      if (result == FriendRequestResult.sent || result == FriendRequestResult.alreadySent) _asked.add(m.playerId);
    });
    final first = m.name.split(' ').first;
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

  void _jump(String letter, List<String> letters) {
    final target = letters.firstWhere((l) => l.compareTo(letter) >= 0, orElse: () => letters.last);
    final ctx = _keys[target]?.currentContext;
    if (ctx == null) return;
    HapticFeedback.selectionClick();
    Scrollable.ensureVisible(ctx, alignment: .12, duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final club = ref.watch(activeClubProvider);
    final memberships = ref.watch(userClubMembershipsProvider);
    if (memberships.hasValue && club == null) {
      return const ClubNote(icon: LucideIcons.users, title: 'No club members yet', body: 'Join your club to see who else plays there.');
    }
    if (club?.status == 'pending') {
      return const ClubNote(icon: LucideIcons.hourglass, title: 'Waiting for the club', body: 'You’ll see the members once the club confirms you.');
    }
    final me = ref.watch(authStateProvider).valueOrNull?.id;
    final friendIds = {
      for (final f in ref.watch(friendsProvider).valueOrNull ?? const []) f.friendId,
      if (AppConfig.demoMode) ...DemoClub.friendIds,
    };

    return ref.watch(activeClubMembersListProvider).when(
          loading: () => const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator.adaptive())),
          error: (_, _) => const ClubNote(icon: LucideIcons.wifiOff, title: 'Can’t load members', body: 'Check your connection and pull down to try again.'),
          data: (all) {
            final members = all.where((m) => m.status == 'active' && m.playerId != me).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            final q = _query.trim().toLowerCase();
            final shown = q.isEmpty ? members : members.where((m) => m.name.toLowerCase().contains(q)).toList();
            final friends = members.where((m) => friendIds.contains(m.playerId)).toList();

            final groups = <String, List<ClubMember>>{};
            for (final m in shown) {
              final l = m.name.trim().isEmpty ? '#' : m.name.trim()[0].toUpperCase();
              groups.putIfAbsent(RegExp(r'[A-Z]').hasMatch(l) ? l : '#', () => []).add(m);
            }
            final letters = groups.keys.toList()..sort();
            for (final l in letters) {
              _keys.putIfAbsent(l, GlobalKey.new);
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _searchField(members.length),
                if (q.isEmpty && friends.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _FriendsRow(friends.take(4).toList(), club: club?.clubName ?? ''),
                ],
                const SizedBox(height: 24),
                if (q.isEmpty) const FoH2('All members') else FoH2(shown.isEmpty ? 'No matches' : '${shown.length} ${shown.length == 1 ? 'member' : 'members'}'),
                if (members.isEmpty)
                  const ClubNote(icon: LucideIcons.users, title: 'No members to show yet', body: 'Members appear here once the club confirms them.')
                else if (shown.isEmpty)
                  ClubNote(icon: LucideIcons.search, title: 'Nobody called “${_query.trim()}”', body: 'Check the spelling, or try a first name.')
                else
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(right: letters.length > 3 ? 18 : 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (gi, l) in letters.indexed) ...[
                              if (gi > 0) const SizedBox(height: 8),
                              Padding(
                                key: _keys[l],
                                padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                                child: Semantics(header: true, child: Text(l, style: Fo.t(15, weight: FontWeight.w700, color: Fo.sec, height: 20 / 15))),
                              ),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: ColoredBox(
                                  color: Ob.cardFill,
                                  child: Column(children: [
                                    for (final (i, m) in groups[l]!.indexed)
                                      _MemberRow(
                                        m,
                                        last: i == groups[l]!.length - 1,
                                        friend: friendIds.contains(m.playerId),
                                        asked: _asked.contains(m.playerId),
                                        sending: _sending.contains(m.playerId),
                                        onAdd: () => _add(m),
                                      ),
                                  ]),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (letters.length > 3)
                        Positioned(right: -6, top: 6, child: _LetterIndex(onLetter: (l) => _jump(l, letters))),
                    ],
                  ),
              ],
            );
          },
        );
  }

  Widget _searchField(int count) => Container(
        height: 40,
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Icon(LucideIcons.search, size: 18, color: Fo.sec),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                textInputAction: TextInputAction.search,
                style: Fo.t(17, height: 22 / 17),
                cursorColor: Fo.green,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: 'Search $count ${count == 1 ? 'member' : 'members'}',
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
          ],
        ),
      );
}

// ── Friends at the club ────────────────────────────────────────────────────

class _FriendsRow extends StatelessWidget {
  const _FriendsRow(this.friends, {required this.club});
  final List<ClubMember> friends;
  final String club;

  @override
  Widget build(BuildContext context) {
    final short = club.split(' ').first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Semantics(header: true, child: Text(short.isEmpty ? 'Friends here' : 'Friends at $short', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
              FoPress(
                label: 'See all friends',
                onTap: () => context.push('/profile/friends'),
                child: Text('See all', style: Fo.t(17, color: Fo.green, height: 22 / 17)),
              ),
            ],
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: i < friends.length ? _FriendTile(friends[i], color: _avatars[i % _avatars.length]) : const SizedBox.shrink()),
            ],
          ],
        ),
      ],
    );
  }
}

class _FriendTile extends StatelessWidget {
  const _FriendTile(this.m, {required this.color});
  final ClubMember m;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final first = m.name.trim().split(' ').first;
    final hc = _hc(m);
    final tile = Container(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
      child: Column(
        children: [
          _Avatar(m, size: 52, bg: color, fg: Fo.onPhoto),
          const SizedBox(height: 6),
          Text(first, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
          Text(hc ?? 'Friend', maxLines: 1, style: Fo.t(12, color: Fo.sec, height: 16 / 12).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
    // Demo golfers open a profile only when they have a demo history.
    final demo = m.playerId.startsWith('demo-') && !DemoClub.isMember(m.playerId);
    return Semantics(
      button: !demo,
      label: '${m.name}${hc == null ? '' : ', handicap ${m.handicap!.toStringAsFixed(1)}'}',
      excludeSemantics: true,
      child: demo ? tile : FoPress(onTap: () => context.push(Uri(path: '/player/${m.playerId}', queryParameters: {'name': m.name}).toString()), child: tile),
    );
  }
}

// ── Everyone ───────────────────────────────────────────────────────────────

class _Avatar extends StatelessWidget {
  const _Avatar(this.m, {required this.size, required this.bg, required this.fg});
  final ClubMember m;
  final double size;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final url = m.avatarUrl;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url != null && url.isNotEmpty
            ? Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => _letters())
            : _letters(),
      ),
    );
  }

  Widget _letters() => ColoredBox(
        color: bg,
        child: Center(child: Text(_initials(m.name), style: Fo.t(size * .35, weight: FontWeight.w700, color: fg, height: 1))),
      );
}

class _MemberRow extends StatelessWidget {
  const _MemberRow(this.m, {required this.last, required this.friend, required this.asked, required this.sending, required this.onAdd});
  final ClubMember m;
  final bool last;
  final bool friend;
  final bool asked;
  final bool sending;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final hc = _hc(m);
    final sub = hc ?? 'Handicap private';
    // Demo golfers open a profile only when they have a demo history.
    final demo = m.playerId.startsWith('demo-') && !DemoClub.isMember(m.playerId);
    final row = ColoredBox(
      color: Ob.cardFill,
      child: Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Row(
          children: [
            _Avatar(m, size: 38, bg: friend ? Fo.green : Fo.fill, fg: friend ? Fo.onAccent : _label),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                constraints: const BoxConstraints(minHeight: 60),
                padding: const EdgeInsets.only(right: 14),
                decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep, width: 0.5))),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.name, style: Fo.t(17, height: 22 / 17)),
                            const SizedBox(height: 1),
                            Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (friend)
                      Semantics(
                        label: 'Friend',
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(color: Fo.green, shape: BoxShape.circle),
                          child: Icon(LucideIcons.userCheck, size: 16, color: Fo.onAccent),
                        ),
                      )
                    else if (asked)
                      _pill('Asked', icon: LucideIcons.check)
                    else
                      FoPress(
                        label: 'Add ${m.name} as a friend',
                        onTap: sending ? null : onAdd,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: sending ? const SizedBox(width: 56, height: 30, child: Center(child: CircularProgressIndicator.adaptive())) : _pill('Add'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      label: '${m.name}, $sub${friend ? ', friend' : ''}',
      child: demo ? row : FoPress(button: false, onTap: () => context.push(Uri(path: '/player/${m.playerId}', queryParameters: {'name': m.name}).toString()), child: row),
    );
  }

  Widget _pill(String label, {IconData? icon}) => Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(15)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: Fo.green), const SizedBox(width: 4)],
          Text(label, style: Fo.t(15, weight: FontWeight.w600, color: Fo.green, height: 20 / 15)),
        ]),
      );
}

/// A to Z down the right edge: tap or drag to jump to a letter.
class _LetterIndex extends StatelessWidget {
  const _LetterIndex({required this.onLetter});
  final ValueChanged<String> onLetter;

  static const _h = 13.0;
  static final _letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('');

  void _at(double dy) => onLetter(_letters[(dy / _h).floor().clamp(0, _letters.length - 1)]);

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _at(d.localPosition.dy),
        onVerticalDragUpdate: (d) => _at(d.localPosition.dy),
        child: SizedBox(
          width: 22,
          child: Column(
            children: [
              for (final l in _letters)
                SizedBox(height: _h, child: Center(child: Text(l, style: Fo.t(10, weight: FontWeight.w600, color: Fo.green, height: 1.2)))),
            ],
          ),
        ),
      ),
    );
  }
}
