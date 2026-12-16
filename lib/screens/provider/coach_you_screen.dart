import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/models/coaching_model.dart';
import '../../core/utils/url_helper.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import 'coach_kit.dart';
import 'coach_students_screen.dart' show coachBookingsProvider, groupStudents;
import '../../core/utils/rating_summary.dart';

/// Coach · You, as on the design canvas: who you are, your numbers, what
/// you charge, your bio and reviews, then account rows.
class CoachYouScreen extends ConsumerWidget {
  const CoachYouScreen({super.key, required this.profile, this.photo, required this.onPickPhoto});

  final db.UserProfile? profile;

  /// A photo just picked on this phone, shown until the profile reloads.
  final String? photo;
  final VoidCallback onPickPhoto;

  static List<String> _list(String? json) {
    if (json == null || json.isEmpty) return const [];
    try {
      final v = jsonDecode(json);
      if (v is List) return [for (final e in v) if ('$e'.trim().isNotEmpty) '$e'.trim()];
    } catch (_) {}
    return const [];
  }

  /// "Karen Country Club" → "Karen", for the short line under the name.
  static String _shortClub(String club) => club.replaceAll(RegExp(r'\s+(Golf\s+)?(Country\s+)?Club$|\s+Golf\s+(Course|Resort)$', caseSensitive: false), '').trim();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.watch(currentProviderProvider).valueOrNull;
    final stats = ref.watch(coachProfileStatsProvider).valueOrNull;
    final reviews = profile?.uid == null ? const <db.Review>[] : (ref.watch(providerReviewsProvider(profile!.uid!)).valueOrNull ?? const <db.Review>[]);
    final students = groupStudents(ref.watch(coachBookingsProvider).valueOrNull ?? const []);
    final sessions = (ref.watch(coachSessionsProvider).valueOrNull ?? const <CoachingSession>[]).where((s) => s.status == 'active' || s.status == 'full').toList();

    final name = (profile?.name.trim().isNotEmpty ?? false) ? profile!.name.trim() : (provider?.name ?? 'Coach');
    final clubs = _list(provider?.coursesJson);
    final specs = _list(provider?.specializationsJson);
    final summary = ratingSummary(reviews, storedRating: ((stats?['rating'] ?? provider?.rating ?? 0) as num).toDouble(), storedCount: provider?.totalReviews);
    final rating = summary.rating;
    final reviewCount = summary.count;
    final years = provider?.experience ?? 0;
    final bio = provider?.bio?.trim() ?? '';
    final paidUp = students.where((s) => !s.owes).length;

    return FoPage(
      onBack: context.canPop() ? () => context.pop() : null,
      showBack: context.canPop(),
      onRefresh: () async {
        ref.invalidate(currentProviderProvider);
        ref.invalidate(coachProfileStatsProvider);
        ref.invalidate(coachSessionsProvider);
        if (profile?.uid != null) ref.invalidate(providerReviewsProvider(profile!.uid!));
      },
      actions: [
        if (provider != null)
          FoRoundButton(LucideIcons.share, 'Share your page', () => UrlHelper.shareProfile(userId: provider.userId, name: provider.name, role: provider.role)),
        FoRoundButton(LucideIcons.settings, 'Settings', () => context.push('/profile/settings')),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('You', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -.4))),
            const SizedBox(height: 2),
            Text('Coach account', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ]),
        ),
        const SizedBox(height: 24),
        _identity(context, provider, name, clubs, years, rating, reviewCount),
        const SizedBox(height: 16),
        FoStats([
          FoStat('Students', '${stats?['students'] ?? students.length}', students.isEmpty ? 'None yet' : '$paidUp paid up', Fo.green),
          FoStat('Views', '${stats?['views'] ?? provider?.views ?? 0}', 'Of your page', Fo.blue),
          FoStat('Rating', rating > 0 ? rating.toStringAsFixed(1) : '–', reviewCount == 0 ? 'No reviews yet' : '$reviewCount ${reviewCount == 1 ? 'review' : 'reviews'}', Fo.orange),
        ]),
        const SizedBox(height: 28),
        CoachHeading('Your rates', tone: FoTone.teal, icon: LucideIcons.banknote, link: 'Edit', onLink: () => context.push('/profile/settings')),
        const SizedBox(height: 10),
        CoachRows([
          _rate(
            tile: _numberTile('60'),
            title: '1-hour lesson',
            subtitle: 'Your hourly rate',
            price: provider?.price ?? 0,
            unit: 'KES',
            onTap: () => context.push('/profile/settings'),
            last: sessions.isEmpty,
          ),
          for (final (i, s) in sessions.take(4).indexed)
            _rate(
              tile: FoTile(sessionTone(s), sessionIcon(s), size: 40, radius: 12, iconSize: 20),
              title: s.name,
              subtitle: sessionDays(s),
              price: s.pricePerSession,
              unit: 'a session',
              onTap: () => context.push('/coach/session/${s.id}'),
              last: i == (sessions.length > 4 ? 3 : sessions.length - 1),
            ),
        ]),
        const SizedBox(height: 28),
        CoachHeading('About you', link: 'Edit', onLink: () => context.push('/profile/settings')),
        const SizedBox(height: 10),
        CoachCard(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          onTap: bio.isEmpty ? () => context.push('/profile/settings') : null,
          label: bio.isEmpty ? 'Add a short bio' : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (bio.isEmpty) ...[
              Text('Add a short bio', style: Fo.t(17, weight: FontWeight.w600, color: Fo.green)),
              const SizedBox(height: 2),
              Text('So players know what you teach and who for.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ] else
              Text(bio, style: Fo.t(17, height: 24 / 17)),
            if (specs.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final s in specs) CoachBadge(s, color: toneText(FoTone.teal), height: 24)]),
            ],
          ]),
        ),
        const SizedBox(height: 28),
        const CoachHeading('Reviews'),
        const SizedBox(height: 10),
        if (reviews.isEmpty)
          const CoachEmpty('No reviews yet', body: 'Reviews from your players show up here.')
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, r) in reviews.take(10).indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                _review(r),
              ],
            ]),
          ),
        const SizedBox(height: 28),
        const CoachHeading('Account'),
        const SizedBox(height: 10),
        FoList([
          FoRow('Change photo', tone: FoTone.teal, icon: LucideIcons.camera, onTap: onPickPhoto),
          FoRow('My bag', tone: FoTone.green, icon: LucideIcons.briefcase, subtitle: 'Clubs you teach with', onTap: () => context.push('/profile/bag')),
          FoRow('Notifications', tone: FoTone.pink, icon: LucideIcons.bell, subtitle: 'Bookings, payments and reviews', onTap: () => context.push('/profile/settings')),
          FoRow('Help and support', tone: FoTone.blue, icon: LucideIcons.circleHelp, onTap: () => context.push('/help', extra: profile?.role)),
        ]),
        const SizedBox(height: 16),
        FoPress(
          onTap: () => _signOut(context, ref),
          label: 'Sign out',
          child: Container(
            height: 52,
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
            alignment: Alignment.center,
            child: Text('Sign out', style: Fo.t(17, weight: FontWeight.w600, color: Fo.destructive)),
          ),
        ),
      ],
    );
  }

  Widget _identity(BuildContext context, db.Provider? provider, String name, List<String> clubs, int years, double rating, int reviews) {
    final line = [
      'Coach',
      if (years > 0) '$years ${years == 1 ? 'year' : 'years'}${clubs.isEmpty ? '' : ' at ${_shortClub(clubs.first)}'}' else if (clubs.isNotEmpty) clubs.first,
    ].join(' · ');
    final url = photo ?? profile?.avatarUrl ?? provider?.avatarUrl;
    return FoGradCard(
      tone: FoTone.teal,
      label: '$name, coach',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Semantics(
            button: true,
            label: 'Change profile photo',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: onPickPhoto,
              child: (url == null || url.isEmpty)
                  ? Container(
                      width: 64,
                      height: 64,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: Text(initialsOf(name), style: Fo.t(24, weight: FontWeight.w700, color: FoTone.teal.deep)),
                    )
                  : Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                      child: CoachAvatar(name, url: url, size: 60),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 27 / 22, spacing: -.2)),
              Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15)),
              if (rating > 0) ...[
                const SizedBox(height: 2),
                Row(children: [
                  const Icon(Icons.star_rounded, size: 15, color: Colors.white),
                  const SizedBox(width: 4),
                  Text('${rating.toStringAsFixed(1)} · $reviews ${reviews == 1 ? 'review' : 'reviews'}',
                      style: Fo.t(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .92))),
                ]),
              ],
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        CoachCardButtons(
          tone: FoTone.teal,
          primary: 'See your page',
          onPrimary: provider == null ? null : () => context.push('/marketplace/provider/${provider.userId}'),
          secondary: 'Edit profile',
          onSecondary: () => context.push('/profile/settings'),
        ),
      ]),
    );
  }

  Widget _numberTile(String n) => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: tintOf(toneText(FoTone.teal)), borderRadius: BorderRadius.circular(12)),
        child: Text(n, style: Fo.t(15, weight: FontWeight.w700, color: toneText(FoTone.teal))),
      );

  Widget _rate({required Widget tile, required String title, required String subtitle, required double price, required String unit, required VoidCallback onTap, required bool last}) {
    return CoachPersonRow(
      leading: tile,
      name: title,
      subtitle: subtitle,
      trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(price > 0 ? coachKes.format(price) : 'Not set',
            style: Fo.t(17, weight: FontWeight.w600, color: price > 0 ? null : Fo.sec).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        if (price > 0) Text(unit == 'KES' ? 'KES' : 'KES $unit', style: Fo.t(12, weight: FontWeight.w600, color: Fo.sec)),
      ]),
      onTap: onTap,
      last: last,
    );
  }

  Widget _review(db.Review r) {
    final parts = r.playerName.trim().split(RegExp(r'\s+'));
    final who = parts.length > 1 && parts.last.isNotEmpty ? '${parts.first} ${parts.last[0]}.' : parts.first;
    return Container(
      width: 260,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          label: '${r.rating} out of 5 stars',
          excludeSemantics: true,
          child: Row(children: [
            for (var i = 0; i < 5; i++) Icon(Icons.star_rounded, size: 16, color: i < r.rating ? const Color(0xFFFF9F0A) : Fo.track),
          ]),
        ),
        const SizedBox(height: 10),
        Text(r.comment.trim().isEmpty ? 'No comment' : '“${r.comment.trim()}”', maxLines: 4, overflow: TextOverflow.ellipsis, style: Fo.t(15, height: 21 / 15)),
        const SizedBox(height: 10),
        Text('$who · ${DateFormat('MMM').format(r.createdAt.toLocal())}', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      ]),
    );
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Sign out?'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(supabaseAuthServiceProvider).signOut();
    if (context.mounted) context.go('/auth');
  }
}
