import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/cloud/api_service.dart';
import '../../core/config/app_config.dart';
import '../../core/database/database.dart' as db;
import '../../core/models/coaching_model.dart';
import '../../core/services/interaction_service.dart';
import '../../core/utils/url_helper.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_stat_card.dart' show FoH2;
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';
import '../provider/coach_dashboard_screen.dart' show nextOccurrence;
import '../social/components/club_chip.dart' show shortClubName;
import 'review_sheet.dart';
import 'session_row.dart';
import '../../core/utils/rating_summary.dart';

const _coachTop = Color(0xFF45C6DC);
const _coachBottom = Color(0xFF178EA4);
const _coachInk = Color(0xFF127F93);
const _caddieTop = Color(0xFF7FD14A);
const _caddieBottom = Color(0xFF2E7D1F);
const _coachText = ObColor(Color(0xFF127F93), Color(0xFF45C6DC));
const _coachTint = ObColor(Color(0x1A127F93), Color(0x2E45C6DC));
const _coachRing = ObColor(Color(0x66127F93), Color(0x8045C6DC));
const _orangeText = ObColor(Color(0xFFB25000), Color(0xFFFF9F0A));
const _blueText = ObColor(Color(0xFF0062CC), Color(0xFF409CFF));
const _star = ObColor(Color(0xFFF5B400), Color(0xFFFFD60A));
const _gain = ObColor(Color(0xFF15803D), Color(0xFF30D158));
const _avatarColors = [Color(0xFF178EA4), Color(0xFFEE7A00), Color(0xFF4D4AC8), Color(0xFFE5304F), Color(0xFFAF52DE), Color(0xFF2E7D1F)];

final _kes = NumberFormat('#,###');

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

Color _colorFor(String name) => _avatarColors[name.codeUnits.fold<int>(0, (a, c) => a + c) % _avatarColors.length];

List<String> _list(String? json) {
  try {
    final d = jsonDecode(json ?? '[]');
    if (d is List) return d.whereType<String>().where((s) => s.trim().isNotEmpty).toList();
  } catch (_) {}
  return const [];
}

/// A coach's or caddie's page: who they are, how to reach them, the next
/// session you can book, what they teach, and what golfers say.
class ProviderPreviewScreen extends ConsumerStatefulWidget {
  final String providerUserId;
  const ProviderPreviewScreen({super.key, required this.providerUserId});

  @override
  ConsumerState<ProviderPreviewScreen> createState() => _ProviderPreviewScreenState();
}

class _ProviderPreviewScreenState extends ConsumerState<ProviderPreviewScreen> {
  bool get _demo => AppConfig.demoMode && widget.providerUserId.startsWith('demo-');

  @override
  void initState() {
    super.initState();
    // Your own page, and demo browsing, aren't views.
    final me = ref.read(authStateProvider).valueOrNull?.id;
    if (!_demo && !AppConfig.demoMode && me != widget.providerUserId) _incrementViews();
  }

  Future<void> _incrementViews() async {
    try {
      await ref.read(databaseProvider).incrementProviderViews(widget.providerUserId);
      await ref.read(apiServiceProvider).incrementViews(widget.providerUserId);
    } catch (e) {
      debugPrint('Error incrementing views: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(specificProviderProvider(widget.providerUserId));
    final p = async.valueOrNull;
    if (p != null) {
      final coach = p.role.toLowerCase() == 'coach';
      final top = MediaQuery.paddingOf(context).top;
      return Stack(fit: StackFit.expand, children: [
        FoPhotoPage(
          banner: coach ? 'assets/images/coach-profile-banner.webp' : 'assets/images/caddie-profile-banner.webp',
          fullScrim: false,
          tail: 0,
          fade: 150,
          gap: 14,
          stripLead: 120,
          hero: Column(children: [
            // The photo shows above the avatar; 44 of it is room for the pinned buttons.
            const SizedBox(height: 44 + 150),
            Center(child: _BigAvatar(p, coach: coach)),
          ]),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _content(p)),
            ),
          ],
        ),
        // Pinned, so back and share stay in reach while the page scrolls.
        Positioned(
          top: top + 12,
          left: 16,
          right: 16,
          child: Row(children: [
            if (context.canPop()) FoGlassButton(icon: LucideIcons.chevronLeft, label: 'Back', onTap: () => context.pop()),
            const Spacer(),
            FoGlassButton(icon: LucideIcons.share, label: 'Share profile', onTap: () => UrlHelper.shareProfile(userId: p.userId, name: p.name, role: p.role)),
          ]),
        ),
      ]);
    }
    return FoPage(
      children: async.isLoading && p == null
          ? const [Padding(padding: EdgeInsets.only(top: 120), child: Center(child: CupertinoActivityIndicator()))]
          : p == null
              ? _missing(async.hasError ? 'Couldn’t load this profile' : 'This profile isn’t available',
                  async.hasError ? 'Check your connection and try again.' : 'They may have left ScoreCaddie.')
              : _content(p),
    );
  }

  List<Widget> _missing(String title, String body) => [
        const SizedBox(height: 60),
        Icon(LucideIcons.userX, size: 32, color: Fo.sec),
        const SizedBox(height: 12),
        Text(title, textAlign: TextAlign.center, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22)),
        const SizedBox(height: 4),
        Text(body, textAlign: TextAlign.center, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
      ];

  /// Demo pros have made-up numbers: never dial them.
  bool _demoBlocked() {
    if (!_demo) return false;
    TopNotification.showSuccess(context, 'Calls and messages are off in the demo');
    return true;
  }

  Future<void> _call(db.Provider p) async {
    if (_demoBlocked()) return;
    ref.read(interactionServiceProvider).logInteraction(providerId: p.userId, type: 'call');
    await UrlHelper.launchCaller(p.phone);
  }

  List<Widget> _content(db.Provider p) {
    final coach = p.role.toLowerCase() == 'coach';
    final first = p.name.split(' ').first;
    final club = _list(p.coursesJson).firstOrNull;
    final place = (p.coachingLocation ?? '').trim().isNotEmpty ? p.coachingLocation!.trim() : club;
    final specs = coach ? _list(p.specializationsJson) : [if ((p.personalityType ?? '').trim().isNotEmpty) p.personalityType!.trim()];
    final reviews = ref.watch(providerReviewsProvider(p.userId)).valueOrNull ?? const <db.Review>[];
    final sessions = coach ? ref.watch(providerSessionsProvider(p.userId)).valueOrNull ?? const <CoachingSession>[] : const <CoachingSession>[];
    final mine = ref.watch(playerEnrollmentsProvider).valueOrNull ?? const [];
    final hasPhone = p.phone.trim().isNotEmpty;

    // Open to players: running or full, but not someone's own private lesson.
    final shown = [
      for (final s in sessions)
        if ((s.status == 'active' || s.status == 'full') && !(s.maxPlayers <= 1 && s.enrollmentCount >= 1))
          if (nextOccurrence(s) case final at?) (s, at),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final open = shown.where((e) => e.$1.status == 'active' && e.$1.enrollmentCount < e.$1.maxPlayers && !mine.any((m) => m['session_id'] == e.$1.id)).firstOrNull;

    final level = coach ? null : (p.experience >= 10 ? 'Expert' : p.experience >= 5 ? 'Experienced' : null);
    final subtitle = [
      coach ? 'Coach' : (level == null ? 'Caddie' : '$level caddie'),
      if (coach && p.hasCertification && (p.certificationName ?? '').isNotEmpty) p.certificationName!,
      if (coach && p.experience > 0) '${p.experience} ${p.experience == 1 ? 'year' : 'years'}',
      if (club != null) shortClubName(club),
    ].join(' · ');

    final price = p.price == null || p.price == 0 ? null : _kes.format(p.price);
    // Reviews on the page are the truth; the stored rating can lag or be a placeholder.
    final (rating: ratingValue, count: reviewCount) = ratingSummary(reviews, storedRating: p.rating, storedCount: p.totalReviews);
    // The book card already offers Call, except on a coach's Book card. A caddie's club is in the subtitle.
    final callTile = hasPhone && coach && open != null;
    final placeTile = coach ? place : null;
    final glance = <(String, String, String, Color)>[
      if (reviewCount > 0) ('Rating', ratingValue.toStringAsFixed(1), '$reviewCount ${reviewCount == 1 ? 'review' : 'reviews'}', _orangeText),
      if (price != null) ('KES', price, coach ? 'per hour' : 'per round', _coachText),
      if (p.totalBookings > 0) ('Booked', '${p.totalBookings}', 'times in the app', _blueText),
    ];

    return [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Flexible(
            child: Semantics(
              header: true,
              child: Text(p.name, textAlign: TextAlign.center, style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28, spacing: -0.3)),
            ),
          ),
          if (p.hasCertification) ...[
            const SizedBox(width: 6),
            Semantics(label: 'Verified', child: const Icon(CupertinoIcons.checkmark_seal_fill, size: 20, color: Color(0xFF2563EB))),
          ],
        ]),
        const SizedBox(height: 4),
        Text(subtitle, textAlign: TextAlign.center, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        if (!coach) ...[
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: p.isAvailable ? _gain : Fo.chev, shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(p.isAvailable ? 'At the club now' : 'Not signed in today',
                style: Fo.t(15, weight: FontWeight.w600, color: p.isAvailable ? _gain : Fo.sec, height: 20 / 15)),
          ]),
        ],
        const SizedBox(height: 24),
        if (callTile || placeTile != null) ...[
          Row(children: [
            if (callTile) Expanded(child: _Action(LucideIcons.phone, 'Call $first', () => _call(p))),
            if (callTile && placeTile != null) const SizedBox(width: 10),
            // The club's crest, never a map pin: the club is the last part of
            // "Driving range, Karen Country Club" when they name a spot there.
            if (placeTile != null)
              Expanded(
                child: _Action(
                  null,
                  placeTile.split(',').first.trim(),
                  null,
                  label: 'Coaches at $placeTile',
                  leading: FoCrest(club ?? placeTile.split(',').last.trim(), size: 22, radius: 6),
                ),
              ),
          ]),
          const SizedBox(height: 24),
        ],
        _BookCard(
          coach: coach,
          first: first,
          open: open,
          hasPhone: hasPhone,
          available: p.isAvailable,
          onBook: open == null ? null : () => context.push('/marketplace/coach/${p.userId}/session/${open.$1.id}/book'),
          onCall: () => _call(p),
        ),
        if (glance.isNotEmpty) ...[
          const SizedBox(height: 24),
          _Glance(glance),
        ],
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Expanded(child: Semantics(header: true, child: Text('Sessions', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
              if (shown.isNotEmpty)
                FoPress(
                  onTap: () => context.push('/marketplace/coach/${p.userId}/sessions'),
                  label: 'See all of $first’s sessions',
                  child: Text(shown.length > 3 ? 'See all ${shown.length}' : 'See all', style: Fo.t(17, color: Fo.green)),
                ),
            ]),
          ),
          FoRowsCard(children: [
            for (final (i, (s, at)) in shown.take(3).indexed)
              CoachSessionRow(s, at, color: sessionTileColors[i % sessionTileColors.length], booked: mine.any((m) => m['session_id'] == s.id), onTap: () => context.push('/marketplace/coach/${p.userId}/session/${s.id}/book')),
          ]),
        ],
        if ((p.bio ?? '').trim().isNotEmpty || specs.isNotEmpty) ...[
          const SizedBox(height: 28),
          const FoH2('About'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if ((p.bio ?? '').trim().isNotEmpty) Text(p.bio!.trim(), style: Fo.t(17, height: 23 / 17)),
              if ((p.bio ?? '').trim().isNotEmpty && specs.isNotEmpty) const SizedBox(height: 14),
              if (specs.isNotEmpty)
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final t in specs)
                    Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: coach ? _coachTint : Fo.tint, borderRadius: BorderRadius.circular(15)),
                      child: Center(widthFactor: 1, child: Text(t, style: Fo.t(15, weight: FontWeight.w600, color: coach ? _coachText : Fo.green))),
                    ),
                ]),
            ]),
          ),
        ],
        const SizedBox(height: 28),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Semantics(header: true, child: Text('Reviews', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
            FoPress(
              onTap: () => showReviewSheet(context, p),
              label: 'Write a review',
              child: Text('Write a review', style: Fo.t(17, color: Fo.green)),
            ),
          ]),
        ),
        if (reviews.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
            child: Text('No reviews yet. Had a ${coach ? 'lesson' : 'round'} with $first? Be the first.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          )
        else
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: reviews.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) => _ReviewCard(reviews[i], width: reviews.length == 1 ? MediaQuery.sizeOf(context).width - 32 : 264),
            ),
          ),
    ];
  }
}

// ── Pieces ─────────────────────────────────────────────────────────────────

class _BigAvatar extends StatelessWidget {
  const _BigAvatar(this.p, {required this.coach});
  final db.Provider p;
  final bool coach;

  @override
  Widget build(BuildContext context) {
    final url = p.avatarUrl ?? '';
    final ring = coach ? _coachRing : Fo.tint;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring, width: 2)),
      child: url.isNotEmpty
          ? ProfileImage(url: url, name: p.name, size: 104, isCircle: true)
          : ExcludeSemantics(
              child: Container(
                width: 104,
                height: 104,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: const Alignment(-.4, -1),
                    end: const Alignment(.4, 1),
                    colors: coach ? const [_coachTop, _coachBottom] : const [_caddieTop, _caddieBottom],
                  ),
                ),
                child: Text(_initials(p.name), style: Fo.t(38, weight: FontWeight.w700, color: Colors.white)),
              ),
            ),
    );
  }
}

/// A tile under the name: Call, or where they work (not a link).
class _Action extends StatelessWidget {
  const _Action(this.icon, this.text, this.onTap, {this.label, this.leading});
  final IconData? icon;
  final String text;
  final VoidCallback? onTap;
  final String? label;
  /// Shown instead of [icon], e.g. a club's crest.
  final Widget? leading;

  @override
  Widget build(BuildContext context) => onTap == null
      ? Semantics(label: label ?? text, excludeSemantics: true, child: _tile(Fo.sec))
      : FoPress(onTap: onTap, label: label ?? text, child: _tile(_coachText));

  Widget _tile(Color ink) => Container(
        height: 62,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(16)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          leading ?? Icon(icon, size: 20, color: ink),
          const SizedBox(height: 4),
          Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(12, weight: FontWeight.w600, color: ink, height: 15 / 12)),
        ]),
      );
}

/// The way to book: the next session with places, or a call.
class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.coach,
    required this.first,
    required this.open,
    required this.hasPhone,
    required this.available,
    required this.onBook,
    required this.onCall,
  });
  final bool coach;
  final String first;
  final (CoachingSession, DateTime)? open;
  final bool hasPhone;
  final bool available;
  final VoidCallback? onBook;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final String eyebrow;
    final String title;
    final String? detail;
    final String? button;
    final VoidCallback? onTap;
    if (open case (final s, final at)) {
      final left = s.maxPlayers - s.enrollmentCount;
      final today = DateUtils.isSameDay(at, DateTime.now());
      eyebrow = '${today ? 'Today' : DateFormat('EEE d MMM').format(at)} · $left ${left == 1 ? 'place' : 'places'} left';
      title = s.name;
      detail = [
        DateFormat('HH:mm').format(at),
        if (s.weeks > 1) '${s.weeks} weeks',
        if (s.daysOfWeek.length > 1) '${s.daysOfWeek.length} days a week',
        if (s.locationArea.trim().isNotEmpty) s.locationArea.trim(),
      ].join(' · ');
      button = 'Book · ${s.durationMinutes} min · KES ${_kes.format(s.pricePerSession)}';
      onTap = onBook;
    } else if (coach) {
      eyebrow = 'No open sessions right now';
      title = 'Ask $first about a lesson';
      detail = null;
      button = hasPhone ? 'Call $first' : null;
      onTap = hasPhone ? onCall : null;
    } else {
      eyebrow = available ? 'At the club now' : 'Not signed in today';
      title = 'Book $first for your round';
      detail = null;
      button = hasPhone ? 'Call $first' : null;
      onTap = hasPhone ? onCall : null;
    }
    final ink = coach ? _coachInk : const Color(0xFF1F6B12);

    return Semantics(
      container: true,
      label: coach ? 'Book a lesson' : 'Book a caddie',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: const Alignment(-.6, -1),
            end: const Alignment(.6, 1),
            colors: coach ? const [_coachTop, _coachBottom] : const [_caddieTop, _caddieBottom],
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(eyebrow, style: Fo.t(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .9), height: 18 / 13)),
          const SizedBox(height: 1),
          Text(title, style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 27 / 22, spacing: -0.2)),
          if (detail != null && detail.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(detail, style: Fo.t(15, color: Colors.white.withValues(alpha: .9), height: 20 / 15)),
          ],
          if (button != null) ...[
            const SizedBox(height: 14),
            FoPress(
              onTap: onTap,
              label: button,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                child: Text(button, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, color: ink).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Glance extends StatelessWidget {
  const _Glance(this.items);
  final List<(String, String, String, Color)> items;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, (label, value, sub, color)) in items.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                label: '$label $value, $sub',
                excludeSemantics: true,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: Fo.t(13, weight: FontWeight.w600, color: color, height: 18 / 13)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
                  Text(sub, style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
                ]),
              ),
            ),
          ],
        ]),
      );
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard(this.r, {required this.width});
  final db.Review r;
  final double width;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${r.rating} stars from ${r.playerName}: ${r.comment}',
        excludeSemantics: true,
        child: Container(
          width: width,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              for (var i = 0; i < 5; i++) Icon(i < r.rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 16, color: i < r.rating ? _star : Fo.chev),
            ]),
            const SizedBox(height: 10),
            Expanded(child: Text(r.comment, maxLines: 3, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17))),
            const SizedBox(height: 10),
            Row(children: [
              if ((r.playerAvatar ?? '').isNotEmpty)
                ProfileImage(url: r.playerAvatar, name: r.playerName, size: 26, isCircle: true)
              else
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: _colorFor(r.playerName), shape: BoxShape.circle),
                  child: Text(_initials(r.playerName), style: Fo.t(11, weight: FontWeight.w700, color: Colors.white)),
                ),
              const SizedBox(width: 8),
              Expanded(child: Text(r.playerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, color: Fo.sec, height: 20 / 15))),
            ]),
          ]),
        ),
      );
}
