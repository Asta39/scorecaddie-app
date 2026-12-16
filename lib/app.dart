import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'providers/app_providers.dart';
import 'widgets/fit_width.dart';
import 'widgets/offline_pill.dart';
import 'screens/onboarding/ob_style.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

bool _pushTapsWired = false;

class ScoreCaddieApp extends ConsumerWidget {
  const ScoreCaddieApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    // Initialize autonomous sync and handicap tracking
    ref.watch(syncControllerProvider);
    ref.watch(handicapTrackerProvider);

    // Tapping a push opens the screen it's about. Registered once: this
    // used to be added on every sign-in, so taps fired once per login.
    if (!_pushTapsWired) {
      _pushTapsWired = true;
      OneSignal.Notifications.addClickListener((event) {
        final data = event.notification.additionalData;
        final route = data?['route'];
        if (route is String && route.startsWith('/')) {
          router.push(route);
        } else if (data?['type'] == 'tee_time_reminder') {
          router.push('/tee-times');
        } else if (data?['club_id'] != null) {
          router.push('/club-life');
        }
      });
      // A password-reset link signs the golfer in; send them to set the new one.
      // (Skipped when Supabase isn't set up, as in widget tests.)
      try {
        ref.read(supabaseClientProvider).auth.onAuthStateChange.listen((data) {
          if (data.event == AuthChangeEvent.passwordRecovery) router.go('/new-password');
        });
      } catch (_) {}
    }

    // Initialize Supabase Realtime when user is available
    ref.listen(authStateProvider, (previous, next) {
      if (next.value != null && previous?.value == null) {
        debugPrint('APP: User logged in, initializing Supabase Realtime');
        ref.read(supabaseServiceProvider).init();
      }
    });

    return _FollowAppearance(router: router, builder: (context) => MaterialApp.router(
      title: 'ScoreCaddie',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      // Keep the app on light surfaces to preserve expected white backgrounds.
      themeMode: ThemeMode.light,
      routerConfig: router,
      builder: (context, child) {
        // iOS-style controls (search fields, switches, action sheets) take
        // their colours from the Cupertino brightness, so match the palette.
        return CupertinoTheme(
          data: CupertinoTheme.of(context).copyWith(brightness: ObAppearance.isDark ? Brightness.dark : Brightness.light),
          // Wide phone screens draw the app larger instead of stretching it.
          child: FitWidth(
            child: Stack(children: [
              Positioned.fill(child: _scaled(context, child)),
              const Positioned(top: 0, left: 0, right: 0, child: Material(type: MaterialType.transparency, child: OfflinePill())),
            ]),
          ),
        );
      },
    ));
  }

  Widget _scaled(BuildContext context, Widget? child) {
        return AnnotatedRegion<SystemUiOverlayStyle>(
          // Status and nav bar icons contrast with the current palette.
          value: Ob.overlay,
          // No shrink-to-fit: the layout follows the phone's own text size
          // (Dynamic Type), as Apple's guidelines ask.
          child: child ?? const SizedBox.shrink(),
        );
  }
}

/// Sets the app's palette from the phone's appearance and redraws the whole
/// app when it changes.
///
/// The palette tokens ([Ob]) are constants that pick their light or dark value
/// as they draw, so a plain rebuild would leave laid-out text in the old
/// colours. Instead the app is taken down for one frame and built again,
/// then the router is put back on the pages that were open, so the person
/// stays on the same screen.
class _FollowAppearance extends StatefulWidget {
  const _FollowAppearance({required this.router, required this.builder});
  final GoRouter router;
  final WidgetBuilder builder;

  @override
  State<_FollowAppearance> createState() => _FollowAppearanceState();
}

class _FollowAppearanceState extends State<_FollowAppearance> with WidgetsBindingObserver {
  bool _blank = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ObAppearance.follow(WidgetsBinding.instance.platformDispatcher.platformBrightness);
    ObAppearance.choice.addListener(didChangePlatformBrightness);
    // The golfer's Appearance choice from Settings, saved on this phone.
    if (AppConfig.darkMode) {
      SharedPreferences.getInstance().then((p) {
        final v = p.getString('appearance');
        if (v != null) ObAppearance.choice.value = v;
      });
    }
  }

  @override
  void dispose() {
    ObAppearance.choice.removeListener(didChangePlatformBrightness);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    final was = ObAppearance.isDark;
    ObAppearance.follow(WidgetsBinding.instance.platformDispatcher.platformBrightness);
    if (was == ObAppearance.isDark) return;
    // A new Router starts from the last URL and would drop pushed pages
    // (a profile opened from Today, say), so keep the full stack.
    final open = widget.router.routerDelegate.currentConfiguration;
    setState(() => _blank = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _blank = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && open.isNotEmpty) widget.router.routerDelegate.setNewRoutePath(open);
      });
    });
  }

  @override
  Widget build(BuildContext context) => _blank ? const ColoredBox(color: Ob.bg) : widget.builder(context);
}
