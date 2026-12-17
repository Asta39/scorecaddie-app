import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/database/database.dart' as db;
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

const _star = ObColor(Color(0xFFF5B400), Color(0xFFFFD60A));
const _words = ['', 'Poor', 'Not great', 'Good', 'Very good', 'Excellent'];

/// Rate a coach or caddie and say why. Saved on the phone, then synced.
Future<void> showReviewSheet(BuildContext context, db.Provider provider) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReviewSheet(provider),
    );

class _ReviewSheet extends ConsumerStatefulWidget {
  const _ReviewSheet(this.provider);
  final db.Provider provider;

  @override
  ConsumerState<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends ConsumerState<_ReviewSheet> {
  final _comment = TextEditingController();
  int _rating = 0;
  bool _busy = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  bool get _ready => _rating > 0 && _comment.text.trim().isNotEmpty && !_busy;

  Future<void> _post() async {
    final p = widget.provider;
    final me = ref.read(userProfileProvider).valueOrNull;
    if (me == null) {
      TopNotification.showError(context, 'Sign in to write a review');
      return;
    }
    setState(() => _busy = true);
    final review = db.Review(
      id: 0,
      providerId: p.userId,
      playerId: me.uid ?? 'unknown',
      playerName: me.name,
      playerAvatar: me.avatarUrl,
      rating: _rating,
      comment: _comment.text.trim(),
      createdAt: DateTime.now(),
    );
    try {
      if (AppConfig.demoMode && p.userId.startsWith('demo-')) {
        // Demo pros: keep it on the phone.
        final all = ref.read(demoReviewsProvider);
        ref.read(demoReviewsProvider.notifier).state = {...all, p.userId: [review, ...?all[p.userId]]};
      } else {
        final local = ref.read(databaseProvider);
        await local.into(local.reviews).insert(db.ReviewsCompanion.insert(
          providerId: review.providerId,
          playerId: review.playerId,
          playerName: review.playerName,
          playerAvatar: drift.Value(review.playerAvatar),
          rating: review.rating,
          comment: review.comment,
        ));
        await ref.read(syncServiceProvider).syncReview(review);
        await local.updateProviderRating(p.userId);
        ref.invalidate(listedProReviewsProvider);
      }
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pop(context);
      TopNotification.showSuccess(context, 'Thanks. Your review is up.');
    } catch (e) {
      debugPrint('Error posting review: $e');
      if (!mounted) return;
      setState(() => _busy = false);
      TopNotification.showError(context, 'Couldn’t post your review. Check your connection and try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final first = p.name.split(' ').first;
    final coach = p.role.toLowerCase() == 'coach';
    return FoSheet(
      title: 'Review $first',
      subtitle: 'Other golfers read these before they book.',
      footer: FoPill(
        label: _busy ? 'Posting…' : 'Post review',
        background: _ready ? Fo.green : Fo.fill,
        foreground: _ready ? Fo.onAccent : Fo.sec,
        onTap: _ready ? _post : null,
      ),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Semantics(
              label: 'Rating',
              value: _rating == 0 ? 'None' : '$_rating of 5',
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 1; i <= 5; i++)
                  Semantics(
                    button: true,
                    selected: i == _rating,
                    label: '$i ${i == 1 ? 'star' : 'stars'}',
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _rating = i);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: AnimatedScale(
                          scale: i == _rating ? 1.15 : 1,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutBack,
                          child: Icon(i <= _rating ? Icons.star_rounded : Icons.star_outline_rounded, size: 44, color: i <= _rating ? _star : Fo.chev),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 6),
            Text(_rating == 0 ? 'Tap a star' : _words[_rating], style: Fo.t(15, weight: FontWeight.w600, color: _rating == 0 ? Fo.sec : null, height: 20 / 15)),
          ]),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(16)),
          child: TextField(
            controller: _comment,
            onChanged: (_) => setState(() {}),
            minLines: 4,
            maxLines: 8,
            maxLength: 400,
            textCapitalization: TextCapitalization.sentences,
            cursorColor: Fo.green,
            style: Fo.t(17, height: 22 / 17),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              counterStyle: Fo.t(12, color: Fo.sec),
              hintText: coach ? 'What did $first help you with? How did it go?' : 'How did $first help your round?',
              hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text('Your name and photo show with your review.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ),
      ],
    );
  }
}
