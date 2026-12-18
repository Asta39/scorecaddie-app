import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/app_config.dart';
import '../../core/providers/club_feed_provider.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/reciprocal_pass.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

const _sel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _selFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

/// Member card: the card for one of your clubs (home club first), the
/// clubs you belong to or have asked to join, and a way to ask another.
class MembershipsScreen extends ConsumerStatefulWidget {
  const MembershipsScreen({super.key});

  @override
  ConsumerState<MembershipsScreen> createState() => _MembershipsScreenState();
}

class _MembershipsScreenState extends ConsumerState<MembershipsScreen> {
  final _card = GlobalKey();
  final _requesting = <String>{};
  String? _shownId;
  bool _sharing = false;

  static String _type(String? t) => switch (t) {
        'social' => 'Social member',
        'junior' => 'Junior member',
        'guest' => 'Guest member',
        'honorary' => 'Honorary member',
        _ => 'Full member',
      };

  static String _state(UserClubMembership m) => switch (m.status) {
        'active' => 'Active',
        'pending' => 'Pending',
        'suspended' => 'Suspended',
        'resigned' => 'Left',
        _ => m.status,
      };

  @override
  Widget build(BuildContext context) {
    final mine = ref.watch(userClubMembershipsProvider);
    final list = mine.valueOrNull ?? const <UserClubMembership>[];
    final active = list.where((m) => m.status == 'active').toList()..sort((a, b) => (b.isHomeClub ? 1 : 0) - (a.isHomeClub ? 1 : 0));
    final shown = active.where((m) => m.id == _shownId).firstOrNull ?? active.firstOrNull;
    final ordered = [...active, ...list.where((m) => m.status != 'active')];
    // Passes still to play (soonest first), then the last few played.
    final now = DateTime.now();
    final passes = ref.watch(myReciprocalPassesProvider).valueOrNull ?? const [];
    final live = passes.where((p) => p.isLive(now)).toList()..sort((a, b) => a.playDate.compareTo(b.playDate));
    final done = passes.where((p) => !p.isLive(now)).take(3).toList();

    return FoPage(
      onRefresh: () async {
        ref.invalidate(userClubMembershipsProvider);
        ref.invalidate(availableClubsProvider);
        ref.invalidate(myReciprocalPassesProvider);
      },
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('Member card', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            Text(shown == null ? 'Your clubs and their cards' : 'Show it at the gate or the pro shop', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ]),
        ),
        const SizedBox(height: 24),
        if (mine.isLoading && list.isEmpty)
          const Padding(padding: EdgeInsets.all(48), child: Center(child: CupertinoActivityIndicator()))
        else ...[
          if (shown == null) _noCard(list.isNotEmpty) else RepaintBoundary(key: _card, child: _memberCard(shown)),
          if (shown != null) ...[
            const SizedBox(height: 16),
            FoPill(
              label: _sharing ? 'Getting it ready…' : 'Share card',
              icon: LucideIcons.share,
              background: _sel,
              foreground: _selFg,
              onTap: _sharing ? null : () => _share(shown),
            ),
          ],
          if (live.isNotEmpty || done.isNotEmpty) ...[
            const SizedBox(height: 28),
            FoSection(
              title: 'Reciprocal passes',
              tone: FoTone.green,
              icon: LucideIcons.ticket,
              child: FoList([for (final p in [...live, ...done]) reciprocalPassRow(context, p, now: now)]),
            ),
          ],
          const SizedBox(height: 28),
          FoSection(
            title: 'Your clubs',
            tone: FoTone.teal,
            icon: LucideIcons.users,
            child: FoList([
              for (final m in ordered)
                FoRow(
                  m.clubName,
                  leading: FoCrest(m.clubName, size: 40, radius: 11),
                  subtitle: m.status == 'pending'
                      ? 'Waiting for the club'
                      : [if (m.isHomeClub) 'Home club', _type(m.membershipType)].join(' · '),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    _statusPill(m),
                    if (m.status == 'active' && active.length > 1) ...[
                      const SizedBox(width: 6),
                      Icon(m.id == shown?.id ? LucideIcons.check : LucideIcons.chevronRight, size: 18, color: m.id == shown?.id ? Fo.green : Fo.chev),
                    ],
                  ]),
                  semanticLabel: '${m.clubName}, ${_state(m)}',
                  onTap: m.status == 'active' && active.length > 1 ? () => setState(() => _shownId = m.id) : null,
                ),
              FoRow('Join another club', icon: LucideIcons.plus, tone: FoTone.green, onTap: _joinSheet),
            ]),
          ),
        ],
      ],
    );
  }

  Widget _statusPill(UserClubMembership m) {
    final c = switch (m.status) { 'active' => Fo.green, 'pending' => Fo.orange, _ => Fo.sec };
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withValues(alpha: .15), borderRadius: BorderRadius.circular(12)),
      child: Text(_state(m), style: Fo.t(13, weight: FontWeight.w600, color: c)),
    );
  }

  Widget _noCard(bool pending) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(26)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FoTile(FoTone.grey, LucideIcons.idCard, size: 44, radius: 12, iconSize: 22),
          const SizedBox(height: 12),
          Text('No member card yet', style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20)),
          const SizedBox(height: 4),
          Text(
            pending ? 'Your card shows up here once your club confirms you.' : 'Ask to join your club and your card shows up here once they confirm you.',
            style: Fo.t(15, color: Fo.sec, height: 20 / 15),
          ),
        ]),
      );

  Widget _memberCard(UserClubMembership m) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final name = (profile?.name.trim().isNotEmpty ?? false) ? profile!.name.trim() : 'Golfer';
    final hi = ref.watch(handicapProvider).valueOrNull?.currentIndex ?? profile?.handicap;
    final number = m.membershipNumber?.trim();
    const white = Colors.white;
    final dim = white.withValues(alpha: .85);

    Widget field(String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: Fo.t(11, weight: FontWeight.w700, spacing: .6, height: 14 / 11, color: white.withValues(alpha: .78))),
          const SizedBox(height: 1),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17, color: white)),
        ]);

    final fields = [
      field('Member no.', number == null || number.isEmpty ? 'Not added yet' : number),
      if (m.joinedAt != null) field('Member since', DateFormat('MMMM y').format(m.joinedAt!)),
      if (m.renewalDate != null) field('Valid until', DateFormat('d MMM y').format(m.renewalDate!)),
    ];

    return Semantics(
      container: true,
      label: '${m.clubName} member card',
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment(-.5, -1), end: Alignment(.5, 1), colors: [Color(0xFF3E9A2A), Color(0xFF1E5C14)]),
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [BoxShadow(color: Color(0x4D1E5C14), blurRadius: 34, offset: Offset(0, 12))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            FoCrest(m.clubName, size: 36, radius: 10),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.clubName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w700, height: 22 / 17, color: white)),
                Text(_type(m.membershipType), style: Fo.t(13, height: 18 / 13, color: dim)),
              ]),
            ),
            Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: white.withValues(alpha: .22), borderRadius: BorderRadius.circular(13)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFFB6F28F), shape: BoxShape.circle)),
                const SizedBox(width: 5),
                Text('Active', style: Fo.t(13, weight: FontWeight.w600, color: white)),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            Container(
              width: 64,
              height: 64,
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: white,
                boxShadow: [BoxShadow(color: white.withValues(alpha: .85), spreadRadius: 3)],
              ),
              child: (profile?.avatarUrl?.isNotEmpty ?? false)
                  ? ProfileImage(url: profile!.avatarUrl, name: name, size: 64, isCircle: true)
                  : Text(_initials(name), style: Fo.t(24, weight: FontWeight.w700, color: const Color(0xFF1E5C14))),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(26, weight: FontWeight.w700, height: 32 / 26, spacing: -.3, color: white)),
                if (hi != null) Text('Handicap Index ${hi.toStringAsFixed(1)}', style: Fo.t(15, height: 20 / 15, color: white.withValues(alpha: .9))),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          // Two columns, filled left to right.
          for (var i = 0; i < fields.length; i += 2)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: fields[i]),
                const SizedBox(width: 16),
                Expanded(child: i + 1 < fields.length ? fields[i + 1] : const SizedBox.shrink()),
              ]),
            ),
          if (number != null && number.isNotEmpty) ...[
            const SizedBox(height: 18),
            CustomPaint(painter: _DashedLine(white.withValues(alpha: .35)), child: const SizedBox(height: 1, width: double.infinity)),
            const SizedBox(height: 16),
            Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(16)),
                child: QrImageView(
                  // Plain text, so any phone camera at the club reads it.
                  data: '${m.clubName}\nMember no. $number\n$name${m.renewalDate == null ? '' : '\nValid until ${DateFormat('d MMM y').format(m.renewalDate!)}'}',
                  size: 150,
                  padding: EdgeInsets.zero,
                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF14300E)),
                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF14300E)),
                  semanticsLabel: 'QR code with your member number',
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(number.toUpperCase(), textAlign: TextAlign.center, style: Fo.t(13, weight: FontWeight.w600, spacing: 1, color: white.withValues(alpha: .9))),
          ],
        ]),
      ),
    );
  }

  static String _initials(String name) {
    final parts = name.split(RegExp(r'\s+'));
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  /// Shares a picture of the card.
  Future<void> _share(UserClubMembership m) async {
    setState(() => _sharing = true);
    try {
      final boundary = _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final dir = await getTemporaryDirectory();
      final file = await File('${dir.path}/member-card.png').writeAsBytes(png!.buffer.asUint8List());
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: '${m.clubName} member card',
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } catch (e) {
      debugPrint('Share member card: $e');
      if (mounted) TopNotification.showError(context, 'Couldn’t share the card. Try again.');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _joinSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final list = ref.watch(userClubMembershipsProvider).valueOrNull ?? const <UserClubMembership>[];
        final joined = {for (final m in list) m.clubId};
        final all = ref.watch(availableClubsProvider);
        final clubs = (all.valueOrNull ?? const []).where((c) => !joined.contains(c['id'])).toList();
        return StatefulBuilder(
          builder: (ctx, setSheet) => FoSheet(
            title: 'Join a club',
            subtitle: 'The club confirms you before your card shows up.',
            children: [
              if (all.isLoading && clubs.isEmpty)
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CupertinoActivityIndicator()))
              else if (clubs.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('You’ve joined or asked every club on ScoreCaddie.', style: Fo.t(15, color: Fo.sec)),
                )
              else
                FoList(color: Fo.sheetCard, [
                  for (final c in clubs)
                    FoRow(
                      '${c['name']}',
                      leading: FoCrest('${c['name']}', size: 36, radius: 10),
                      subtitle: c['location'] as String?,
                      trailing: CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(44, 44),
                        onPressed: _requesting.contains(c['id']) ? null : () => _request(c, list.isEmpty).then((_) => setSheet(() {})),
                        child: Text(_requesting.contains(c['id']) ? 'Sending…' : 'Ask to join', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
                      ),
                    ),
                ]),
            ],
          ),
        );
      }),
    );
  }

  Future<void> _request(Map<String, dynamic> club, bool first) async {
    if (AppConfig.demoMode) {
      TopNotification.showSuccess(context, 'Demo account: nothing was sent');
      return;
    }
    final id = club['id'] as String;
    setState(() => _requesting.add(id));
    try {
      final supabase = Supabase.instance.client;
      final me = supabase.auth.currentUser?.id;
      if (me == null) return;
      await supabase.from('player_club_memberships').insert({'player_id': me, 'club_id': id, 'status': 'pending', 'is_home_club': first});
      ref.invalidate(userClubMembershipsProvider);
      if (mounted) TopNotification.showSuccess(context, 'Request sent to ${club['name']}');
    } catch (e) {
      debugPrint('Join club: $e');
      if (mounted) TopNotification.showError(context, 'Couldn’t send the request. Try again.');
    } finally {
      if (mounted) setState(() => _requesting.remove(id));
    }
  }
}

class _DashedLine extends CustomPainter {
  _DashedLine(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4, 0), p);
    }
  }

  @override
  bool shouldRepaint(_DashedLine old) => old.color != color;
}
