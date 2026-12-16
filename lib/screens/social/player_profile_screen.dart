import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/config/app_config.dart';
import '../../core/demo/demo_club.dart';
import '../../core/demo/demo_coaching.dart';
import '../../core/services/friend_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

/// Another golfer's page: their index and where it's heading, their numbers,
/// their recent rounds, and adding or removing them as a friend.
class PlayerProfileScreen extends ConsumerStatefulWidget {
  const PlayerProfileScreen({super.key, required this.userId, this.name});
  final String userId;
  final String? name;

  @override
  ConsumerState<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends ConsumerState<PlayerProfileScreen> {
  bool _allRounds = false;
  bool _asked = false;
  bool _sending = false;

  @override
  Widget build(BuildContext context) {
    final id = widget.userId;
    final profileAsync = ref.watch(publicProfileProvider(id));
    final profile = profileAsync.valueOrNull;
    final roundsAsync = ref.watch(playerRoundsProvider(id));
    final rounds = roundsAsync.valueOrNull ?? const <PlayerRound>[];
    final stats = ref.watch(publicProfileStatsProvider(id)).valueOrNull;
    final me = ref.watch(authStateProvider).valueOrNull?.id;
    final friend = ref.watch(friendsProvider).valueOrNull?.where((f) => f.friendId == id).firstOrNull;

    if (profile == null) {
      return FoPage(children: [
        if (profileAsync.isLoading)
          const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator.adaptive()))
        else
          _Note(
            profileAsync.hasError ? 'Couldn’t load this golfer. Check your connection and pull down to try again.' : 'This golfer isn’t on ScoreCaddie any more.',
          ),
      ]);
    }

    final name = (profile['name'] as String?)?.trim().isNotEmpty == true ? profile['name'] as String : (widget.name ?? 'Golfer');
    final first = name.split(' ').first;
    final hi = (profile['handicapIndex'] as num?)?.toDouble() ?? rounds.firstOrNull?.handicapAfter;
    final role = (profile['role'] as String?)?.toLowerCase();
    final private = profile['isPublic'] == false && friend == null;

    // Their index over their last rounds, oldest first.
    final trend = [for (final r in rounds.take(16).toList().reversed) ?r.handicapAfter];
    final change = rounds.length >= 2 && rounds[0].handicapAfter != null && rounds[1].handicapAfter != null ? rounds[0].handicapAfter! - rounds[1].handicapAfter! : null;
    final eighteens = rounds.where((r) => r.holes >= 18).toList();
    final best = eighteens.isEmpty ? null : eighteens.reduce((a, b) => b.score < a.score ? b : a);
    final recent20 = eighteens.take(20).toList();
    final avg = recent20.isEmpty ? (stats?['avgScore'] as num?)?.toDouble() : recent20.fold<int>(0, (s, r) => s + r.score) / recent20.length;
    final count = rounds.isNotEmpty ? rounds.length : (stats?['totalRounds'] as num?)?.toInt() ?? 0;
    // Where they play most, from their rounds; otherwise the club they belong to.
    final mostPlayed = private ? null : _mostPlayed(rounds);
    final home = mostPlayed ?? profile['homeClub'] as String?;

    return FoPage(
      onRefresh: () async {
        ref.invalidate(publicProfileProvider(id));
        ref.invalidate(playerRoundsProvider(id));
      },
      children: [
        _Header(
          name: name,
          avatarUrl: profile['avatarUrl'] as String?,
          line: [
            if (role == 'coach') 'Coach' else if (role == 'caddie') 'Caddie',
            if (friend != null) 'Friends since ${DateFormat('MMMM y').format(friend.addedAt)}' else if (id != me) 'Golfer',
          ].join(' · '),
          home: home,
          homeLabel: mostPlayed != null ? 'Plays most at' : 'Member at',
        ),
        const SizedBox(height: 24),
        if (private)
          _Note('$first keeps their rounds private. Add them as a friend to see how they’re playing.')
        else ...[
          _IndexCard(hi: hi, change: change, trend: trend, rounds: rounds.length),
          const SizedBox(height: 24),
          FoStats([
            FoStat('Rounds', '$count', rounds.isEmpty ? 'None logged yet' : 'Since ${DateFormat('MMM y').format(rounds.last.at)}', Fo.green),
            FoStat('Best', best == null ? '–' : '${best.score}', best == null ? '18 holes' : _short(best.course), Fo.blue),
            FoStat('Average', avg == null ? '–' : avg.toStringAsFixed(1), recent20.isEmpty ? '18 holes' : 'Last ${recent20.length}', Fo.orange),
          ]),
          const SizedBox(height: 24),
          FoSection(
            title: 'Recent rounds',
            tone: FoTone.orange,
            icon: LucideIcons.history,
            link: rounds.length > 5 && !_allRounds ? 'See all ${rounds.length}' : null,
            onLink: () => setState(() => _allRounds = true),
            child: roundsAsync.isLoading && rounds.isEmpty
                ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator.adaptive()))
                : rounds.isEmpty
                    ? _Note('$first hasn’t logged a round yet.')
                    : _Rows(children: [for (final r in _allRounds ? rounds : rounds.take(5)) _RoundRow(r)]),
          ),
        ],
        if (id != me) ...[
          const SizedBox(height: 28),
          if (friend == null)
            FoPill(
              label: _asked ? 'Request sent' : (_sending ? 'Sending…' : 'Add $first as a friend'),
              icon: _asked ? LucideIcons.check : LucideIcons.userPlus,
              background: _asked ? Fo.fill : Fo.green,
              foreground: _asked ? Fo.sec : Fo.onAccent,
              onTap: _asked || _sending ? null : () => _add(first),
            )
          else
            FoPill(label: 'Remove friend', background: Ob.cardFill, foreground: Fo.destructive, onTap: () => _remove(name)),
        ],
      ],
    );
  }

  /// Where they've played most, when it's at least two rounds.
  static String? _mostPlayed(List<PlayerRound> rounds) {
    final counts = <String, int>{};
    for (final r in rounds) {
      if (r.course != 'Unknown course') counts[r.course] = (counts[r.course] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final top = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
    return top.value >= 2 ? top.key : null;
  }

  Future<void> _add(String first) async {
    HapticFeedback.selectionClick();
    if (AppConfig.demoMode && DemoClub.isMember(widget.userId)) {
      setState(() => _asked = true);
      TopNotification.showSuccess(context, 'Request sent to $first');
      return;
    }
    setState(() => _sending = true);
    final result = await ref.read(friendServiceProvider).sendFriendRequest(widget.userId);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _asked = result == FriendRequestResult.sent || result == FriendRequestResult.alreadySent;
    });
    switch (result) {
      case FriendRequestResult.sent:
        TopNotification.showSuccess(context, 'Request sent to $first');
      case FriendRequestResult.nowFriends:
        ref.invalidate(friendsProvider);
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

  Future<void> _remove(String name) async {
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
    if (ok != true || !mounted) return;
    if (AppConfig.demoMode) {
      ref.read(demoFriendsProvider.notifier).update((l) => [for (final x in l) if (x.friendId != widget.userId) x]);
    } else {
      await ref.read(friendServiceProvider).removeFriend(widget.userId);
      ref.invalidate(friendsProvider);
    }
    if (!mounted) return;
    TopNotification.showSuccess(context, 'Removed ${name.split(' ').first}');
    if (context.canPop()) context.pop();
  }
}

/// "Muthaiga Golf Club" → "Muthaiga", "Karen Country Club" → "Karen CC".
String _short(String course) => course
    .replaceAll(RegExp(r'\s+Golf\s*(Hotel\s*)?(&|and)\s*Country Club$', caseSensitive: false), '')
    .replaceAll(RegExp(r'\s+Country Club$', caseSensitive: false), ' CC')
    .replaceAll(RegExp(r'\s+Golf Club$', caseSensitive: false), '')
    .trim();

class _Header extends StatelessWidget {
  const _Header({required this.name, this.avatarUrl, required this.line, this.home, this.homeLabel = 'Plays most at'});
  final String name;
  final String? avatarUrl;
  final String line;
  final String? home;
  final String homeLabel;

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final u = avatarUrl;
    final text = Center(child: Text(initials(name), style: Fo.t(30, weight: FontWeight.w700, color: Colors.white)));
    final tone = foAvatarTone(name);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(children: [
        ExcludeSemantics(
          child: Container(
            width: 84,
            height: 84,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: tone.gradient),
            child: u == null || u.isEmpty ? text : Image.network(u, fit: BoxFit.cover, errorBuilder: (_, _, _) => text),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28, spacing: -0.3))),
            if (line.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(line, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ],
            if (home != null) ...[
              const SizedBox(height: 6),
              Row(children: [
                FoCrest(home!, size: 20, radius: 5),
                const SizedBox(width: 6),
                Flexible(child: Text('$homeLabel ${_short(home!)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, height: 20 / 15))),
              ]),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Their index, its last move, and a line of where it's been.
class _IndexCard extends StatelessWidget {
  const _IndexCard({required this.hi, required this.change, required this.trend, required this.rounds});
  final double? hi;
  final double? change;
  final List<double> trend;
  final int rounds;

  @override
  Widget build(BuildContext context) {
    final c = change;
    final white = Colors.white.withValues(alpha: .88);
    final move = c == null
        ? null
        : c.abs() < .05
            ? 'No change after their last round'
            : '${c < 0 ? 'Down' : 'Up'} ${c.abs().toStringAsFixed(1)} after their last round';
    return FoGradCard(
      tone: FoTone.green,
      label: hi == null ? 'No handicap index yet' : 'Handicap index ${hi!.toStringAsFixed(1)}. ${move ?? ''}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Handicap Index', style: Fo.t(15, weight: FontWeight.w600, color: white, height: 20 / 15)),
        Text(hi == null ? '–' : hi!.toStringAsFixed(1), style: Fo.t(64, weight: FontWeight.w700, color: Colors.white, height: 1.1, spacing: -1.5)),
        Text(move ?? (hi == null ? 'Shows once they’ve logged a few rounds.' : 'From their latest rounds'), style: Fo.t(15, color: white, height: 20 / 15)),
        if (trend.length >= 3) ...[
          const SizedBox(height: 16),
          SizedBox(height: 56, width: double.infinity, child: CustomPaint(painter: _Spark(trend))),
          const SizedBox(height: 6),
          Text('Last ${trend.length} rounds', style: Fo.t(13, color: Colors.white.withValues(alpha: .75), height: 18 / 13)),
        ],
      ]),
    );
  }
}

class _Spark extends CustomPainter {
  _Spark(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    final span = (hi - lo).abs() < .1 ? 1.0 : hi - lo;
    // Higher index sits higher, like the index chart on Today.
    Offset at(int i) => Offset(size.width * i / (values.length - 1), 4 + (size.height - 8) * (hi - values[i]) / span);
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: .22), Colors.white.withValues(alpha: 0)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(at(values.length - 1), 4.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_Spark old) => old.values != values;
}

class _RoundRow extends StatelessWidget {
  const _RoundRow(this.r);
  final PlayerRound r;

  @override
  Widget build(BuildContext context) {
    final vs = r.par == null ? null : r.score - r.par!;
    final vsText = vs == null ? null : (vs == 0 ? 'Level' : (vs > 0 ? '+$vs' : '$vs'));
    final date = DateFormat(r.at.year == DateTime.now().year ? 'EEE d MMM' : 'd MMM y').format(r.at);
    return Semantics(
      container: true,
      label: '${r.course}, $date, ${r.holes} holes, scored ${r.score}${vsText == null ? '' : ', $vsText'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(children: [
          FoCrest(r.course, size: 40, radius: 10),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.course, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
              Text('$date · ${r.holes} holes', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${r.score}', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
            if (vsText != null) Text(vsText, style: Fo.t(12, weight: FontWeight.w600, color: vs! < 0 ? Fo.green : Fo.sec, height: 16 / 12)),
          ]),
        ]),
      ),
    );
  }
}

class _Rows extends StatelessWidget {
  const _Rows({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: ColoredBox(
          color: Ob.cardFill,
          child: Column(children: [
            for (final (i, c) in children.indexed)
              Stack(children: [
                c,
                if (i < children.length - 1) Positioned(left: 68, right: 0, bottom: 0, child: Container(height: .5, color: Fo.sep)),
              ]),
          ]),
        ),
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

final publicProfileProvider = StreamProvider.family<Map<String, dynamic>?, String>((ref, uid) {
  // Demo coach's made-up students exist only on the phone.
  if (AppConfig.demoCoach && DemoCoachingService.students.containsKey(uid)) {
    return Stream.value(DemoCoachingService.students[uid]);
  }
  // So do the demo club's members.
  if (AppConfig.demoMode && DemoClub.isMember(uid)) return Stream.value(DemoClub.profile(uid));
  return ref.read(friendServiceProvider).streamProfile(uid);
});

final publicProfileStatsProvider = StreamProvider.family<Map<String, dynamic>?, String>((ref, uid) {
  if (AppConfig.demoCoach && DemoCoachingService.students.containsKey(uid)) {
    return Stream.value(DemoCoachingService.statsFor(uid));
  }
  if (AppConfig.demoMode && DemoClub.isMember(uid)) return Stream.value(null);
  return ref.read(friendServiceProvider).streamPlayerStats(uid);
});
