import 'package:flutter/material.dart';

import '../../core/utils/course_logo_helper.dart';
import '../../screens/onboarding/ob_style.dart';
import 'folio.dart';

/// The frame every shared card uses: an iPhone-width page (390 × 693) laid
/// out with the app's own widgets, scaled up to a 1080 × 1920 story image. Same photo, fade and cards as the screen it comes from.
class FoShareCard extends StatelessWidget {
  const FoShareCard({
    super.key,
    required this.banner,
    required this.hero,
    required this.body,
    required this.name,
    this.avatarUrl,
    this.photoHeight = 360,
    this.role,
    this.fillBody = false,
    this.scrim = false,
  });

  static const double width = 1080, height = 1920;
  static const double _w = 390, _h = _w * height / width;

  final String banner;

  /// What sits on the photo, under the wordmark.
  final Widget hero;

  /// Below the photo; the footer is pinned to the bottom.
  final Widget body;
  final String name;
  final String? avatarUrl;
  final double photoHeight;

  /// A line under the name in the footer, e.g. "Golf coach · Karen CC".
  final String? role;

  /// Gives [body] all the room down to the footer, so it can fit itself.
  final bool fillBody;

  /// Darkens the photo behind the hero, for white text on a pale photo.
  final bool scrim;

  /// Loads every image the card draws, so the captured picture has them all.
  static Future<void> preload(BuildContext context, {required String banner, String? clubName, String? avatarUrl}) async {
    final jobs = <Future<void>>[precacheImage(AssetImage(banner), context), precacheImage(const AssetImage('assets/images/logo_mark.png'), context)];
    final logo = clubName == null ? null : CourseLogoHelper.getLogoAssetPath(clubName.trim());
    if (logo != null) jobs.add(precacheImage(AssetImage(logo), context));
    if (avatarUrl != null && avatarUrl.isNotEmpty) jobs.add(precacheImage(NetworkImage(avatarUrl), context, onError: (_, _) {}));
    try {
      await Future.wait(jobs).timeout(const Duration(seconds: 4));
    } catch (_) {
      // A missing picture shouldn't stop the share.
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: FittedBox(
        child: SizedBox(
          width: _w,
          height: _h,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(_w, _h), textScaler: TextScaler.noScaling),
            child: DefaultTextStyle(
              style: Ob.textBase,
              child: ColoredBox(
                color: Ob.bg,
                child: Stack(
                  children: [
                    Positioned(left: 0, right: 0, top: 0, height: photoHeight, child: FoBanner(asset: banner, fade: 140)),
                    if (scrim)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: photoHeight - 140,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x40000000), Color(0x59000000), Color(0x00000000)],
                              stops: [0, .55, 1],
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: _wordmark()),
                          hero,
                          if (fillBody) Expanded(child: body) else ...[body, const Spacer()],
                          _footer(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _wordmark() => Row(
        children: [
          // The app icon in small: the golfer mark on a white tile.
          Container(
            width: 24,
            height: 24,
            padding: const EdgeInsets.symmetric(vertical: 3),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
            child: Image.asset('assets/images/logo_mark.png', fit: BoxFit.contain, filterQuality: FilterQuality.medium, excludeFromSemantics: true),
          ),
          const SizedBox(width: 7),
          Text('ScoreCaddie', style: Fo.t(15, weight: FontWeight.w700, color: Fo.onPhoto, spacing: -0.2, shadows: Fo.photoShadow)),
        ],
      );

  Widget _footer() {
    final initials = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    final fallback = Center(child: Text(initials.isEmpty ? '?' : initials, style: Fo.t(12, weight: FontWeight.w700, color: _onAccent)));
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: Ob.lime, shape: BoxShape.circle),
            child: avatarUrl == null || avatarUrl!.isEmpty
                ? fallback
                : Image(image: NetworkImage(avatarUrl!), fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, weight: FontWeight.w600)),
              if (role != null && role!.isNotEmpty) Text(role!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(12, color: Fo.sec, height: 16 / 12)),
            ]),
          ),
          Text('scorecaddie.app', style: Fo.t(13, color: Fo.sec)),
        ],
      ),
    );
  }

  static const _onAccent = ObColor(Colors.white, Color(0xFF0B1A02));
}
