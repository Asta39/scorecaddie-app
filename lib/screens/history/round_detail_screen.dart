import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart';
import '../../core/services/highlight_card_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/folio/fo_share_card.dart';
import '../onboarding/ob_style.dart';
import '../rounds/rounds_history_screen.dart' show toParText;

/// One finished round: the score on a photo, what happened, and the card.
class RoundDetailScreen extends ConsumerWidget {
  final int roundId;

  const RoundDetailScreen({super.key, required this.roundId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final round = ref.watch(singleRoundProvider(roundId));
    final scores = ref.watch(holeScoresProvider(roundId));
    final ready = round.hasValue && scores.hasValue;
    final failed = round.hasError || scores.hasError;
    final top = MediaQuery.paddingOf(context).top;

    return Stack(fit: StackFit.expand, children: [
      FoPhotoPage(
        banner: 'assets/images/round-banner.webp',
        fullScrim: false,
        tail: 24,
        fade: 290,
        gap: 28,
        stripLead: 230,
        hero: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 44 of it is room for the buttons pinned over the photo below.
          const SizedBox(height: 44 + 142),
          if (ready) _score(round.value!) else const SizedBox(height: 132),
        ]),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: failed
                ? Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text('Couldn’t load this round.', style: Fo.t(17, color: Fo.sec)))
                : !ready
                    ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _body(round.value!, scores.value!)),
          ),
        ],
      ),
      // Pinned, so back and share stay in reach while the page scrolls.
      Positioned(
        top: top + 12,
        left: 16,
        right: 16,
        child: Row(children: [
          FoGlassButton(icon: LucideIcons.chevronLeft, label: 'Back to your rounds', onTap: () => context.pop()),
          const Spacer(),
          if (ready)
            FoGlassButton(
              icon: LucideIcons.share,
              label: 'Share this round',
              onTap: () => _share(context, ref, round.value!, scores.value!),
            ),
        ]),
      ),
    ]);
  }

  Widget _score(Round round) {
    final toPar = round.totalScore - round.coursePar;
    final tee = round.tee.trim();
    final when = [
      DateFormat('EEE d MMM y · HH:mm').format(round.playedAt),
      if (tee.isNotEmpty) '${tee[0].toUpperCase()}${tee.substring(1)} tees',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(round.courseName, style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28, spacing: -0.4))),
        const SizedBox(height: 2),
        Text(when, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        const SizedBox(height: 10),
        Semantics(
          label: 'Score ${round.totalScore}, ${toParText(toPar)} to par, ${round.holesPlayed} holes, par ${round.coursePar}',
          excludeSemantics: true,
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text('${round.totalScore}', style: Fo.t(64, weight: FontWeight.w700, height: 66 / 64, spacing: -1.5)),
            const SizedBox(width: 10),
            Text(toParText(toPar), style: Fo.t(28, weight: FontWeight.w600, color: Fo.sec, height: 34 / 28)),
            const Spacer(),
            Text('${round.holesPlayed} holes · Par ${round.coursePar}', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ]),
        ),
        if (!round.useForAnalytics) ...[
          const SizedBox(height: 6),
          Text('Finished early, so it doesn’t count toward your handicap or stats.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ],
      ]),
    );
  }

  List<Widget> _body(Round round, List<HoleScore> all) {
    // Holes left without a score (an early finish) are saved as 0.
    final scores = all.where((s) => s.score > 0).toList();
    var putts = 0, puttHoles = 0, penalties = 0, fwHit = 0, fwTotal = 0, gir = 0, girHoles = 0;
    var birdies = 0, pars = 0, bogeys = 0, worse = 0;
    for (final s in scores) {
      if (s.putts != null) {
        putts += s.putts!;
        puttHoles++;
      }
      penalties += s.penalties ?? 0;
      if (s.fairwayHit != null) {
        fwTotal++;
        if (s.fairwayHit == 'Hit') fwHit++;
      }
      if (s.gir != null) girHoles++;
      if (s.gir == true) gir++;
      final d = s.score - s.par;
      if (d < 0) {
        birdies++;
      } else if (d == 0) {
        pars++;
      } else if (d == 1) {
        bogeys++;
      } else {
        worse++;
      }
    }
    final sorted = [...all]..sort((a, b) => a.holeNumber.compareTo(b.holeNumber));
    final front = sorted.where((s) => s.holeNumber <= 9).toList();
    final back = sorted.where((s) => s.holeNumber > 9).toList();

    return [
      _heading('Round stats'),
      _StatList([
        ('Birdies or better', '$birdies', birdies > 0 ? Fo.green : null),
        ('Pars', '$pars', null),
        ('Bogeys', '$bogeys', null),
        ('Double bogey or worse', '$worse', worse > 0 ? Ob.warn : null),
        if (puttHoles > 0) ('Putts', '$putts', null),
        if (fwTotal > 0) ('Fairways hit', '$fwHit of $fwTotal', null),
        if (girHoles > 0) ('Greens in regulation', '$gir', null),
        if (penalties > 0) ('Penalties', '$penalties', Ob.warn),
      ]),
      if (round.notes.isNotEmpty) ...[
        const SizedBox(height: 28),
        _heading('Your notes'),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Text(round.notes, style: Fo.t(17, height: 22 / 17)),
        ),
      ],
      const SizedBox(height: 28),
      _heading('Scorecard'),
      if (all.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('No hole scores were saved for this round.', style: Fo.t(17, color: Fo.sec)),
        )
      else ...[
        if (front.isNotEmpty) _nine('Out', front),
        if (front.isNotEmpty && back.isNotEmpty) const SizedBox(height: 12),
        if (back.isNotEmpty) _nine('In', back),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Wrap(spacing: 16, runSpacing: 6, children: [
            _legend(const _Mark(-1, size: 12), 'Under par'),
            _legend(const _Mark(1, size: 12), 'Bogey'),
            _legend(const Padding(padding: EdgeInsets.symmetric(horizontal: 3), child: _Mark(2, size: 12)), 'Double or worse'),
          ]),
        ),
      ],
    ];
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Semantics(header: true, child: Text(text, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
      );

  /// One nine as a paper-card grid: hole, par, your score, putts. [compact]
  /// is the share card's version: tighter, and without the putts row.
  static Widget _nine(String label, List<HoleScore> holes, {bool compact = false}) {
    final par = holes.fold(0, (a, s) => a + s.par);
    final played = holes.where((s) => s.score > 0);
    final total = played.fold(0, (a, s) => a + s.score);
    final hasPutts = !compact && holes.any((s) => s.putts != null);
    final gap = compact ? 6.0 : 8.0;
    final small = Fo.t(13, color: Fo.sec, height: 18 / 13);

    Widget row(String name, List<Widget> cells, Widget end, {TextStyle? nameStyle, double minHeight = 18}) => ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Row(children: [
            SizedBox(width: 44, child: Text(name, style: nameStyle ?? small)),
            for (final c in cells) Expanded(child: Center(child: c)),
            SizedBox(width: 38, child: Center(child: end)),
          ]),
        );

    return Semantics(
      label: '$label: ${holes.map((s) => 'hole ${s.holeNumber}, par ${s.par}, ${s.score > 0 ? '${s.score}' : 'no score'}').join('; ')}. Total ${played.isEmpty ? 'none' : total}.',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.fromLTRB(12, compact ? 10 : 14, 12, compact ? 10 : 14),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(children: [
          row('Hole', [for (final s in holes) Text('${s.holeNumber}', style: small)], Text(label, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13))),
          SizedBox(height: gap),
          Container(height: 1, color: Fo.sep),
          SizedBox(height: gap),
          row('Par', [for (final s in holes) Text('${s.par}', style: small)], Text('$par', style: small)),
          SizedBox(height: gap),
          row(
            'You',
            [for (final s in holes) s.score > 0 ? _Mark(s.score - s.par, score: s.score) : Text('–', style: small)],
            played.isEmpty ? Text('–', style: small) : Text('$total', style: Fo.t(17, weight: FontWeight.w700, height: 18 / 17)),
            nameStyle: Fo.t(13, weight: FontWeight.w600, height: 18 / 13),
            minHeight: compact ? 28 : 30,
          ),
          if (hasPutts) ...[
            const SizedBox(height: 8),
            row('Putts', [for (final s in holes) Text(s.putts?.toString() ?? '·', style: small)], Text('${holes.fold(0, (a, s) => a + (s.putts ?? 0))}', style: small)),
          ],
        ]),
      ),
    );
  }

  static Widget _legend(Widget mark, String label) => ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          mark,
          const SizedBox(width: 6),
          Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ]),
      );

  Future<void> _share(BuildContext context, WidgetRef ref, Round round, List<HoleScore> scores) async {
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(userProfileProvider).valueOrNull;
    final service = ref.read(highlightCardServiceProvider);
    final profileName = profile?.name.trim();
    final name = (profileName != null && profileName.isNotEmpty) ? profileName : (user?.displayName ?? 'Golfer');
    final avatar = profile?.avatarUrl ?? user?.photoUrl;
    final card = _RoundShareCard(round: round, holes: scores, name: name, avatarUrl: avatar);
    await FoShareCard.preload(context, banner: _banner, clubName: round.courseName, avatarUrl: avatar);
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Share the round',
        subtitle: 'A card with your score, ready for WhatsApp or Instagram.',
        footer: FoPill(
          label: 'Share',
          icon: LucideIcons.share,
          background: Ob.lime,
          foreground: Ob.ink,
          onTap: () {
            Navigator.pop(ctx);
            service.shareHighlight(cardWidget: card, context: context, text: 'My round at ${round.courseName} on ScoreCaddie');
          },
        ),
        children: [_sharePreview(card)],
      ),
    );
  }
}

/// The card, small, as it will look when shared.
Widget _sharePreview(Widget card) => Center(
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
    );

const _banner = 'assets/images/round-banner.webp';

/// The round as a story image: course and score on the photo, then the
/// counts and the scorecard, the same as the Round screen.
class _RoundShareCard extends StatelessWidget {
  const _RoundShareCard({required this.round, required this.holes, required this.name, this.avatarUrl});
  final Round round;
  final List<HoleScore> holes;
  final String name;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final white = Fo.onPhotoA(.88);
    final toPar = round.totalScore - round.coursePar;
    final tee = round.tee.trim();
    final when = [
      DateFormat('EEE d MMM y').format(round.playedAt),
      if (tee.isNotEmpty) '${tee[0].toUpperCase()}${tee.substring(1)} tees',
      '${round.holesPlayed} holes · Par ${round.coursePar}',
    ].join(' · ');

    final played = holes.where((s) => s.score > 0).toList();
    var under = 0, pars = 0, bogeys = 0, worse = 0, putts = 0, puttHoles = 0;
    for (final s in played) {
      final d = s.score - s.par;
      if (d < 0) {
        under++;
      } else if (d == 0) {
        pars++;
      } else if (d == 1) {
        bogeys++;
      } else {
        worse++;
      }
      if (s.putts != null) {
        putts += s.putts!;
        puttHoles++;
      }
    }
    final sorted = [...holes]..sort((a, b) => a.holeNumber.compareTo(b.holeNumber));
    final front = sorted.where((s) => s.holeNumber <= 9).toList();
    final back = sorted.where((s) => s.holeNumber > 9).toList();
    final allPutts = played.isNotEmpty && puttHoles == played.length;

    Widget cell(String label, String value, [Color? color]) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: Fo.t(22, weight: FontWeight.w700, color: color, height: 26 / 22)),
            Text(label, maxLines: 1, style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
          ]),
        );

    return FoShareCard(
      banner: _banner,
      name: name,
      avatarUrl: avatarUrl,
      photoHeight: 400,
      hero: Padding(
        padding: const EdgeInsets.fromLTRB(4, 108, 4, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            FoCrest(round.courseName, size: 44, radius: 11),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(round.courseName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(20, weight: FontWeight.w700, color: Fo.onPhoto, height: 24 / 20, spacing: -0.3, shadows: Fo.photoShadow)),
                Text(when, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: white, height: 18 / 13, shadows: Fo.photoShadow)),
              ]),
            ),
          ]),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text('${round.totalScore}', style: Fo.t(72, weight: FontWeight.w700, color: Fo.onPhoto, height: 76 / 72, spacing: -2, shadows: Fo.photoShadow)),
            const SizedBox(width: 10),
            Text(toParText(toPar), style: Fo.t(28, weight: FontWeight.w600, color: white, shadows: Fo.photoShadow)),
          ]),
        ]),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Row(children: [
            cell('Under par', '$under', under > 0 ? Fo.green : null),
            cell('Pars', '$pars'),
            cell('Bogeys', '$bogeys'),
            allPutts ? cell('Putts', '$putts') : cell('Double+', '$worse', worse > 0 ? Ob.warn : null),
          ]),
        ),
        if (front.isNotEmpty) ...[const SizedBox(height: 8), RoundDetailScreen._nine('Out', front, compact: true)],
        if (back.isNotEmpty) ...[const SizedBox(height: 8), RoundDetailScreen._nine('In', back, compact: true)],
        if (played.isNotEmpty) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Wrap(spacing: 16, runSpacing: 6, children: [
              RoundDetailScreen._legend(const _Mark(-1, size: 12), 'Under par'),
              RoundDetailScreen._legend(const _Mark(1, size: 12), 'Bogey'),
              RoundDetailScreen._legend(const Padding(padding: EdgeInsets.symmetric(horizontal: 3), child: _Mark(2, size: 12)), 'Double or worse'),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// Grouped rows of a label and a value, no icons (the mock's Round stats).
class _StatList extends StatelessWidget {
  const _StatList(this.rows);
  final List<(String, String, Color?)> rows;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: Ob.cardFill,
        child: Column(children: [
          for (var i = 0; i < rows.length; i++)
            Semantics(
              label: '${rows[i].$1}, ${rows[i].$2}',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.only(right: 16),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: i == rows.length - 1 ? Colors.transparent : Fo.sep))),
                  child: Row(children: [
                    Expanded(child: Text(rows[i].$1, style: Fo.t(17, height: 22 / 17))),
                    Text(
                      rows[i].$2,
                      style: Fo.t(17, height: 22 / 17, color: rows[i].$3 ?? Fo.sec, weight: rows[i].$3 == null ? FontWeight.w400 : FontWeight.w600),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Paper-scorecard marks: a circle under par (two for an eagle), a square for
/// a bogey, a double square for worse; par is left plain.
class _Mark extends StatelessWidget {
  const _Mark(this.diff, {this.score, this.size = 24});
  final int diff;
  final int? score;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = diff < 0 ? Fo.green : (diff >= 2 ? Ob.warn : Ob.cream);
    final text = score == null ? null : Text('$score', style: Fo.t(15, weight: FontWeight.w600, color: diff == 0 || diff == 1 ? Ob.cream : color, height: 1));
    if (diff == 0) return SizedBox(width: size, height: size, child: Center(child: text));

    final circle = diff < 0;
    final radius = size <= 12 ? 2.0 : 3.0;
    BoxDecoration ring(double s) => BoxDecoration(
          shape: circle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: circle ? null : BorderRadius.circular(radius + (s > size ? 1.5 : 0)),
          border: Border.all(color: color, width: 1.5),
        );
    final twice = diff <= -2 || diff >= 2;
    // The second ring sits outside the cell, like the mock's outline, so a
    // double bogey takes no more room in the grid than a par.
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        if (twice) Positioned(left: -3, top: -3, width: size + 6, height: size + 6, child: DecoratedBox(decoration: ring(size + 6))),
        Container(width: size, height: size, decoration: ring(size), alignment: Alignment.center, child: text),
      ]),
    );
  }
}
