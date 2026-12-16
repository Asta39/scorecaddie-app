import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../providers/app_providers.dart';
import '../../widgets/top_notification.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import '../onboarding/ob_widgets.dart';
import 'privacy_screen.dart';
import 'setup_kit.dart';
import 'terms_screen.dart';

/// The welcome slides, then sign in or create an account.
///
/// The auth behaviour is unchanged from the previous screen: Google sign-in,
/// email sign-in, and email sign-up with terms consent and the "confirm your
/// email" hand-off. The router moves on once the session changes.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _Slide {
  const _Slide(this.eyebrow, this.title, this.body, {required this.image, required this.alt});
  final String eyebrow, title, body, image, alt;
}

const _slides = [
  _Slide('ScoreCaddie · Kenya', 'Every shot, counted.', 'Score your round hole by hole and let your handicap keep itself up to date.',
      image: 'assets/images/onboarding_page_3.jpeg', alt: 'A golf ball on the lip of the cup'),
  _Slide('Your club’s real card', 'Played on the official scorecard.', 'Stroke index and yardages entered by your club, including nine-hole cards.',
      image: 'assets/images/onboarding_page_1.jpeg', alt: 'An illustrated fairway from above'),
  _Slide('Your club', 'Your club, in your pocket.', 'Book a tee time, see what’s on this weekend and follow the club leaderboard.',
      image: 'assets/images/onboarding_club.jpg', alt: 'A green with its flag, forest-covered hills behind'),
];

class _AuthScreenState extends ConsumerState<AuthScreen> with SingleTickerProviderStateMixin {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _signIn = false; // false = intro carousel
  int _slide = 0;
  bool _isLoading = false;
  bool _isRegistering = false;
  bool _obscurePassword = true;
  bool _agreedToTerms = false;

  late final AnimationController _kenBurns = AnimationController(vsync: this, duration: const Duration(seconds: 18))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _kenBurns.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ── auth (unchanged behaviour) ──────────────────────────────────────────

  Future<void> _handleGoogleSignIn() async {
    setState(() => _isLoading = true);
    try {
      await ref.read(supabaseAuthServiceProvider).signInWithGoogle();
    } catch (e) {
      _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleEmailAuth() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    if (email.isEmpty || password.isEmpty) {
      _showError('Please fill in all fields.');
      return;
    }
    final emailRegex = RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
    if (!emailRegex.hasMatch(email)) {
      _showError('Please enter a valid email address.');
      return;
    }
    if (_isRegistering && password.length < 6) {
      _showError('Password must be at least 6 characters.');
      return;
    }
    if (_isRegistering && !_agreedToTerms) {
      _showError('Please agree to the Terms and Privacy Policy.');
      return;
    }
    if (_isLoading) return;

    setState(() => _isLoading = true);
    try {
      final authService = ref.read(supabaseAuthServiceProvider);
      if (_isRegistering) {
        final user = await authService.registerWithEmail(email, password);
        // Email confirmation is on: no session until they confirm.
        if (user != null && authService.currentUser?.emailConfirmedAt == null) {
          if (mounted) {
            TopNotification.showSuccess(context, 'Account created! Check your email to confirm before signing in.');
            setState(() => _isRegistering = false);
          }
          return;
        }
      } else {
        await authService.signInWithEmail(email, password);
      }
    } catch (e) {
      _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    TopNotification.showError(context, message);
  }

  // ── build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_signIn) return _buildSignIn(context);
    // The slides are photos: white type and a light status bar.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: DefaultTextStyle(style: Ob.textBase, child: _buildIntro(context)),
      ),
    );
  }

  Widget _buildIntro(BuildContext context) {
    final slide = _slides[_slide];
    final pad = MediaQuery.of(context).padding;
    const ink = Colors.white;
    return Stack(
      children: [
        // The slide's photo, with a slow Ken Burns.
        Positioned.fill(
          child: AnimatedBuilder(
                  animation: _kenBurns,
                  builder: (context, child) {
                    final k = Curves.easeInOut.transform(_kenBurns.value);
                    return FractionalTranslation(
                      translation: Offset(-.03 * k, -.04 * k),
                      child: Transform.scale(scale: 1.06 + .14 * k, child: child),
                    );
                  },
                  child: Image.asset(
                    slide.image,
                    key: ValueKey(slide.image),
                    fit: BoxFit.cover,
                    semanticLabel: slide.alt,
                  ),
                ),
        ),
        // Scrim so white copy reads over any photo: dark at the top for the
        // logo and status bar, clear through the middle, dark under the text.
        const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x8C000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000), Color(0xF2000000)],
                  stops: [0, .22, .45, .72, 1],
                ),
              ),
            ),
          ),
        Positioned(
          left: 24,
          right: 24,
          top: pad.top + 12,
          child: Row(
            children: [
              Image.asset('assets/images/logo_mark.png', height: 46, excludeFromSemantics: true),
              const SizedBox(width: 10),
              Text('ScoreCaddie', style: Ob.display(30, height: 1, color: ink)),
              const Spacer(),
              ObButton(
                tone: ObButtonTone.dark,
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onPressed: () => setState(() => _signIn = true),
                child: Text('Skip', style: Ob.label(14, weight: FontWeight.w600)),
              ),
            ],
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: pad.bottom + 40,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              KeyedSubtree(
                key: ValueKey(_slide),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(slide.eyebrow.toUpperCase(), style: Ob.eyebrow().copyWith(color: const Color(0xCCFFFFFF))).rise(),
                    const SizedBox(height: 12),
                    Semantics(header: true, child: Text(slide.title, style: Ob.display(48, height: 1.02, color: ink)).rise(1)),
                    const SizedBox(height: 12),
                    Text(slide.body, style: Ob.body(17, height: 1.45, color: const Color(0xE6FFFFFF))).rise(2),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ObWormDots(index: _slide, count: _slides.length),
                  ObButton(
                    onPressed: () {
                      if (_slide < _slides.length - 1) {
                        setState(() => _slide++);
                      } else {
                        setState(() => _signIn = true);
                      }
                    },
                    child: Text(_slide == _slides.length - 1 ? 'Get started' : 'Next', style: Ob.label(16, weight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSignIn(BuildContext context) {
    final reg = _isRegistering;
    return SetupPage(
      onBack: () => setState(() => _signIn = false),
      header: Align(
        alignment: Alignment.centerLeft,
        child: Image.asset('assets/images/logo_mark.png', height: 52, excludeFromSemantics: true),
      ),
      title: reg ? 'Create your account' : 'Welcome back',
      subtitle: reg ? 'It takes a minute. You’ll set up your profile next.' : 'Sign in to score, book and follow your club.',
      button: SetupButton(reg ? 'Create account' : 'Sign in', busy: _isLoading, onTap: _isLoading ? null : _handleEmailAuth),
      children: [
        FoSegmented<bool>(
          options: const [(false, 'Sign in'), (true, 'Create account')],
          selected: reg,
          onChanged: (v) => setState(() => _isRegistering = v),
        ),
        const SizedBox(height: 20),
        _googleButton(),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: Container(height: .5, color: Fo.sep)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('or with email', style: Fo.t(13, color: Fo.sec))),
          Expanded(child: Container(height: .5, color: Fo.sep)),
        ]),
        const SizedBox(height: 20),
        AutofillGroup(
          child: SetupCard(children: [
            SetupField(
              controller: _emailController,
              label: 'Email',
              hint: 'you@example.com',
              keyboard: TextInputType.emailAddress,
              autofill: const [AutofillHints.email],
              action: TextInputAction.next,
            ),
            SetupField(
              controller: _passwordController,
              label: 'Password',
              hint: reg ? 'At least 6 characters' : 'Your password',
              obscure: _obscurePassword,
              autofill: [reg ? AutofillHints.newPassword : AutofillHints.password],
              onSubmitted: (_) => _handleEmailAuth(),
              suffix: IconButton(
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(_obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff, size: 18, color: Fo.sec),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        if (reg)
          _termsConsent()
        else
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _isLoading ? null : _forgotPassword,
              child: Text('Forgot password?', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
            ),
          ),
        if (!reg) ...[
          const SizedBox(height: 16),
          Text.rich(
            TextSpan(
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
              children: [
                const TextSpan(text: 'By continuing you agree to our '),
                _link('Terms', const TermsScreen()),
                const TextSpan(text: ' and '),
                _link('Privacy Policy', const PrivacyScreen()),
                const TextSpan(text: '.'),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }

  Widget _googleButton() => FoPress(
        onTap: _isLoading ? null : _handleGoogleSignIn,
        label: 'Continue with Google',
        child: Container(
          height: 54,
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(27), border: Border.all(color: Fo.sep)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Image.asset('assets/images/google_g.png', width: 20, height: 20, excludeFromSemantics: true),
            const SizedBox(width: 12),
            Text('Continue with Google', style: Fo.t(17, weight: FontWeight.w600)),
          ]),
        ),
      );

  /// Emails a reset link to the address typed above (asks for it if empty).
  Future<void> _forgotPassword() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      TopNotification.showError(context, 'Type your email above, then tap Forgot password');
      return;
    }
    setState(() => _isLoading = true);
    try {
      await ref.read(supabaseAuthServiceProvider).sendPasswordReset(email);
      if (mounted) TopNotification.showSuccess(context, 'Check $email for a link to set a new password. Open it on this phone.');
    } catch (e) {
      if (mounted) TopNotification.showError(context, '$e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  InlineSpan _link(String text, Widget page) => WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page)),
          child: Text(text, style: Fo.t(13, weight: FontWeight.w600, color: Fo.green, height: 18 / 13)),
        ),
      );

  /// Ticked before an account can be created; the two documents open in place.
  Widget _termsConsent() => Semantics(
        checked: _agreedToTerms,
        label: 'I agree to the Terms and Privacy Policy',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _agreedToTerms = !_agreedToTerms);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
            child: Row(children: [
              SetupRadio(on: _agreedToTerms),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: Fo.t(15, height: 20 / 15),
                    children: [
                      const TextSpan(text: 'I agree to the '),
                      _link('Terms', const TermsScreen()),
                      const TextSpan(text: ' and '),
                      _link('Privacy Policy', const PrivacyScreen()),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}
