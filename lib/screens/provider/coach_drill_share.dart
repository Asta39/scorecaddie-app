import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/highlight_card_service.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_practice_share.dart';
import '../../widgets/folio/fo_share_card.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';
import 'coach_kit.dart';
import 'coach_share.dart';

/// One step of a drill as the card shows it.
typedef DrillShareStep = (String text, int balls);

/// The photo behind a drill's card, picked by its area.
String drillBanner(String area) {
  final c = area.toLowerCase();
  if (c.contains('putt')) return 'assets/images/club-news-greens.webp';
  if (c.contains('short') || c.contains('chip') || c.contains('bunker') || c.contains('pitch')) return 'assets/images/coach-session-banner.webp';
  if (c.contains('driv')) return 'assets/images/club-news-tee.webp';
  return rangeBanner;
}

String _areaLabel(String area) => area == 'Short Game' ? 'Short game' : area;

/// Shows a drill as a story card in a sheet, ready to share to socials.
/// [steps] are loaded from the drill when left out.
Future<void> shareDrill(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required String about,
  required String area,
  required String level,
  required int? minutes,
  String? drillId,
  List<DrillShareStep>? steps,
}) async {
  var list = steps;
  if (list == null && drillId != null) {
    try {
      final raw = [...await ref.read(coachingServiceProvider).getDrillSteps(drillId)]..sort((a, b) => ((a['step_order'] as num?) ?? 0).compareTo((b['step_order'] as num?) ?? 0));
      list = [for (final s in raw) ('${s['instruction'] ?? ''}'.trim(), (s['balls_required'] as num?)?.toInt() ?? 0)];
    } catch (_) {
      if (context.mounted) TopNotification.showError(context, 'Couldn’t load the drill’s steps. Try again.');
      return;
    }
  }
  list = [
    for (final s in list ?? const <DrillShareStep>[])
      if (s.$1.isNotEmpty) s,
  ];
  if (!context.mounted) return;

  final coach = await loadCoachShareInfo(ref);
  if (!context.mounted) return;
  final avatar = coach.avatarUrl;

  final banner = drillBanner(area);
  final label = _areaLabel(area);
  final card = DrillShareCard(
    name: name,
    about: about,
    area: label,
    level: level,
    minutes: minutes,
    steps: list,
    banner: banner,
    coachName: coach.name,
    coachFirstName: coach.firstName,
    coachRole: coach.role,
    avatarUrl: avatar,
  );

  final text = ['Try this ${label.toLowerCase()} drill: $name.', if (about.trim().isNotEmpty) about.trim(), 'Want a hand with it? Book a lesson with me on ScoreCaddie.'].join('\n\n');

  await showPracticeShare(
    context,
    card: card,
    service: ref.read(highlightCardServiceProvider),
    title: 'Share this drill',
    subtitle: 'A story-sized picture for Instagram, WhatsApp or TikTok',
    text: text,
    avatarUrl: avatar,
    banner: banner,
  );
}

/// A drill as a story image: the drill on its area's photo, then the steps,
/// then who it's from.
class DrillShareCard extends StatelessWidget {
  const DrillShareCard({
    super.key,
    required this.name,
    required this.about,
    required this.area,
    required this.level,
    required this.minutes,
    required this.steps,
    required this.banner,
    required this.coachName,
    required this.coachRole,
    this.coachFirstName,
    this.avatarUrl,
  });

  final String name, about, area, level, banner, coachName, coachRole;
  final String? coachFirstName;
  final int? minutes;
  final List<DrillShareStep> steps;
  final String? avatarUrl;

  static final _stepStyle = Fo.t(15, height: 20 / 15);
  static final _ballStyle = Fo.t(13, color: Fo.sec, height: 20 / 13);
  static final _moreStyle = Fo.t(13, color: Fo.sec, height: 18 / 13);

  static String _balls(int n) => '$n ${n == 1 ? 'ball' : 'balls'}';

  static double _textWidth(String text, TextStyle style) => (TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout()).width;

  /// "How it works", with as many steps as fit above the footer.
  Widget _steps(BoxConstraints c, FoTone tone) {
    const top = 16.0, bottom = 12.0, pad = 14.0 + 8.0, header = 22.0 + 4.0, more = 24.0;
    var room = c.maxHeight - top - bottom - pad - header;
    final shown = <(DrillShareStep, double)>[];
    for (final (i, s) in steps.indexed) {
      final ballsW = s.$2 > 0 ? _textWidth(_balls(s.$2), _ballStyle) + 10 : 0.0;
      final textW = c.maxWidth - 32 - 34 - ballsW;
      final lines = (TextPainter(
        text: TextSpan(text: s.$1, style: _stepStyle),
        textDirection: TextDirection.ltr,
        maxLines: 2,
      )..layout(maxWidth: textW)).computeLineMetrics().length;
      final h = (lines * 20.0 + 2).clamp(24.0, 42.0) + 12;
      final left = i < steps.length - 1;
      if (h + (left ? more : 0) > room) break;
      room -= h;
      shown.add((s, h));
    }
    final rest = steps.length - shown.length;
    if (shown.isEmpty) room = c.maxHeight - top - bottom;
    if (rest > 0) room -= more;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: top),
            child: _stepsCard(shown.map((e) => e.$1).toList(), rest, tone),
          ),
        const Spacer(),
        // The ask, when there's room for it under the steps.
        if (room >= CoachAskCard.height + 12) ...[
          CoachAskCard(tone: tone, title: 'Want a hand with this drill?', line: coachFirstName == null ? 'Book a lesson on ScoreCaddie' : 'Book a lesson with $coachFirstName on ScoreCaddie'),
          const SizedBox(height: bottom),
        ],
      ],
    );
  }

  Widget _stepsCard(List<DrillShareStep> shown, int rest, FoTone tone) {
    const more = 24.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'How it works',
            style: Fo.t(17, weight: FontWeight.w700, height: 22 / 17),
          ),
          const SizedBox(height: 4),
          for (final (i, s) in shown.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, gradient: tone.gradient),
                    child: Text(
                      '${i + 1}',
                      style: Fo.t(13, weight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(s.$1, maxLines: 2, overflow: TextOverflow.ellipsis, style: _stepStyle),
                    ),
                  ),
                  if (s.$2 > 0) ...[
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(_balls(s.$2), style: _ballStyle),
                    ),
                  ],
                ],
              ),
            ),
          if (rest > 0)
            SizedBox(
              height: more,
              child: Padding(
                padding: const EdgeInsets.only(left: 34),
                child: Text('And $rest more ${rest == 1 ? 'step' : 'steps'}', style: _moreStyle),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tone = drillTone(area);
    final balls = steps.fold<int>(0, (n, s) => n + s.$2);
    final facts = [if (minutes != null && minutes! > 0) '$minutes min', if (balls > 0) '$balls balls', if (level.isNotEmpty) level];
    final white = Fo.onPhotoA(.92);

    return FoShareCard(
      banner: banner,
      name: coachName,
      role: coachRole,
      avatarUrl: avatarUrl,
      photoHeight: 400,
      hero: Padding(
        padding: const EdgeInsets.fromLTRB(4, 96, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoachShareChip(tone: tone, icon: drillIcon(area), label: '${area.isEmpty ? 'Practice' : area} drill'),
            const SizedBox(height: 10),
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Fo.t(38, weight: FontWeight.w700, color: Fo.onPhoto, height: 42 / 38, spacing: -1, shadows: Fo.photoShadow),
            ),
            if (about.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                about.trim(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow),
              ),
            ],
            if (facts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                facts.join(' · '),
                style: Fo.t(15, weight: FontWeight.w600, color: Fo.onPhoto, height: 20 / 15, shadows: Fo.photoShadow),
              ),
            ],
          ],
        ),
      ),
      fillBody: true,
      scrim: true,
      body: LayoutBuilder(builder: (context, c) => _steps(c, tone)),
    );
  }
}
