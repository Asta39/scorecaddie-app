import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/database/database.dart' as db;
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../auth/setup_kit.dart';
import 'ob_style.dart';

/// Where the flow starts: at the role question, or straight into a path.
enum ObEntry { role, player, provider }

enum _Step { role, name, handicap, focus, audience, service, about, photo, personality, club, done }

/// Setup after sign-in: role → the player or coach steps → welcome.
///
/// One screen, so the answers and the progress carry across steps. Saving
/// mirrors the previous onboarding screens:
/// the profile, club memberships (active when the club's roster lists the
/// user's email, pending otherwise) and, for coaches and caddies, the
/// marketplace profile. The profile is only marked complete on "Tee off", so
/// the router doesn't whisk the user away before they see the welcome.
class OnboardingFlowScreen extends ConsumerStatefulWidget {
  const OnboardingFlowScreen({super.key, this.entry = ObEntry.role});
  final ObEntry entry;

  @override
  ConsumerState<OnboardingFlowScreen> createState() => _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends ConsumerState<OnboardingFlowScreen> {
  // ── flow ────────────────────────────────────────────────────────────────
  bool _checking = true;
  _Step _step = _Step.role;
  String? _role; // player | coach | caddie

  // Username
  final _name = TextEditingController();
  String? _checkedName;
  bool? _nameAvailable;
  bool _checkingName = false;
  Timer? _nameDebounce;

  // Handicap
  double _hcp = 18.4;
  bool _hcpUnknown = false;

  // Clubs (players) / courses (coaches, caddies)
  List<Map<String, dynamic>> _clubs = [];
  List<Map<String, dynamic>> _matched = [];
  List<db.Course> _courses = [];
  bool _loadingClubs = true;
  String? _clubId; // players: clubs.id; providers: local course id as string
  final _clubQuery = TextEditingController();

  // Coach / caddie
  final Set<String> _focus = {};
  final Set<String> _audience = {};
  String? _location;
  final _rate = TextEditingController();
  final _phone = TextEditingController();
  final _years = TextEditingController();
  final _bio = TextEditingController();
  File? _photo;
  bool _hasCert = false;
  final _certName = TextEditingController();
  File? _certImage;
  String? _personality;

  bool _saving = false;

  static const _focusOptions = ['Short game', 'Putting', 'Driving', 'Full swing', 'Course strategy', 'Fitness', 'Mental game'];
  static const _audienceOptions = [
    'Children (Under 12)', 'Teenagers (13-17)', 'Young Adults (18-25)', 'Adults (26-55)', 'Seniors (55+)',
    'Beginners', 'Intermediate', 'Advanced', 'Ladies', 'Corporate Groups',
  ];
  static const _locationOptions = ['Driving Range', 'Golf Course', 'Indoor Studio', 'Mixed'];
  static const _personalityOptions = ['Quiet & Focused', 'Talkative & Fun', 'Strategic', 'Laid-back'];

  // ── lifecycle ───────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _name.addListener(_onNameChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user != null) {
      try {
        await ref.read(profileServiceProvider).ensureProfile(
              user.uid,
              displayName: user.displayName,
              photoUrl: user.photoUrl,
              email: user.email,
            );
      } catch (e) {
        // Offline: fall through to the local profile rather than hanging here.
        debugPrint('ONBOARDING: ensureProfile failed $e');
      }
      // Read the database directly: the profile stream may not have re-emitted.
      final profile = await ref.read(databaseProvider).getProfile(user.uid);
      if (!mounted) return;
      if (profile != null && profile.profileComplete) {
        context.go('/');
        return;
      }
      final role = profile?.role?.toLowerCase();
      if (widget.entry == ObEntry.player) {
        _role = 'player';
        _step = _Step.name;
      } else if (widget.entry == ObEntry.provider) {
        _role = (role == 'coach' || role == 'caddie') ? role : 'coach';
        _step = _Step.name;
      }
    }
    if (mounted) setState(() => _checking = false);
    _loadClubs();
  }

  @override
  void dispose() {
    _nameDebounce?.cancel();
    _name.removeListener(_onNameChanged);
    for (final c in [_name, _clubQuery, _rate, _phone, _years, _bio, _certName]) {
      c.dispose();
    }
    super.dispose();
  }

  void _touch([VoidCallback? change]) => setState(() => change?.call());

  // ── data ────────────────────────────────────────────────────────────────

  Future<void> _loadClubs() async {
    try {
      final user = ref.read(authStateProvider).valueOrNull;
      if (user?.email != null) {
        // Clubs whose roster lists this email: joined as active members.
        final res = await Supabase.instance.client.rpc('match_user_to_clubs', params: {'user_email': user!.email!});
        _matched = List<Map<String, dynamic>>.from(res);
        final hc = _matched.isNotEmpty ? _matched.first['handicap_index'] : null;
        if (hc is num && hc > 0) _hcp = (hc.toDouble() * 10).round() / 10;
        if (_matched.length == 1) _clubId = _matched.first['club_id'] as String?;
      }
      final clubs = await Supabase.instance.client.from('clubs').select('id, name, location, logo_url').order('name');
      _clubs = List<Map<String, dynamic>>.from(clubs);
      _courses = await ref.read(databaseProvider).getAllCourses(null);
    } catch (e) {
      debugPrint('ONBOARDING: club load failed $e');
    } finally {
      if (mounted) setState(() => _loadingClubs = false);
    }
  }

  // ── username ────────────────────────────────────────────────────────────

  static final _nameChars = RegExp(r'^[A-Za-z0-9_]+$');

  void _onNameChanged() {
    final n = _name.text.trim();
    if (n == _checkedName) return;
    _nameDebounce?.cancel();
    setState(() {
      _nameAvailable = null;
      _checkingName = false;
    });
    if (n.length < 3 || !_nameChars.hasMatch(n)) return;
    _nameDebounce = Timer(const Duration(milliseconds: 600), () async {
      if (!mounted) return;
      setState(() => _checkingName = true);
      final ok = await ref.read(profileServiceProvider).isUsernameAvailable(n);
      if (!mounted || _name.text.trim() != n) return;
      setState(() {
        _checkedName = n;
        _nameAvailable = ok;
        _checkingName = false;
      });
    });
  }

  ({bool ok, String text, Color color}) get _nameStatus {
    final n = _name.text.trim();
    final grey = Fo.sec;
    if (n.isEmpty) return (ok: false, text: 'Letters, numbers and _, at least 3', color: grey);
    if (!_nameChars.hasMatch(n)) return (ok: false, text: 'Only letters, numbers and _', color: Fo.orange);
    if (n.length < 3) return (ok: false, text: 'At least 3 characters', color: Fo.orange);
    if (_checkingName || _nameAvailable == null) return (ok: false, text: 'Checking…', color: grey);
    if (_nameAvailable == false) return (ok: false, text: '@$n is taken. Try ${n}_ke?', color: Fo.destructive);
    return (ok: true, text: '@$n is yours', color: Fo.green);
  }

  // ── steps ───────────────────────────────────────────────────────────────

  List<_Step> get _path => switch (_role) {
        'coach' => const [_Step.name, _Step.focus, _Step.audience, _Step.service, _Step.about, _Step.photo, _Step.club],
        'caddie' => const [_Step.name, _Step.about, _Step.personality, _Step.photo, _Step.club],
        _ => const [_Step.name, _Step.handicap, _Step.club],
      };

  List<_Step> get _order => [_Step.role, ..._path, _Step.done];

  /// The role question counts as a step only when the flow starts there.
  bool get _askRole => widget.entry == ObEntry.role;
  int get _stepNum => _step == _Step.role ? 1 : _path.indexOf(_step) + (_askRole ? 2 : 1);
  int get _stepTotal => _path.length + (_askRole ? 1 : 0);

  bool get _canContinue => switch (_step) {
        _Step.role => _role != null,
        _Step.name => _nameStatus.ok,
        _Step.handicap => true,
        _Step.focus => _focus.isNotEmpty,
        _Step.audience => _audience.isNotEmpty,
        _Step.service => _location != null && (double.tryParse(_rate.text.trim()) ?? 0) > 0,
        _Step.about => _phone.text.trim().isNotEmpty && _years.text.trim().isNotEmpty && _bio.text.trim().isNotEmpty,
        _Step.photo => _photo != null && (!_hasCert || _certName.text.trim().isNotEmpty),
        _Step.personality => _personality != null,
        _Step.club => _clubId != null,
        _Step.done => true,
      };

  Future<void> _next() async {
    if (!_canContinue || _saving) return;
    FocusScope.of(context).unfocus();
    // The role is saved with everything else at "Finish setup", not here: a
    // coach or caddie role on the server counts as a finished setup (see
    // isServerProfileComplete), so saving it early let someone who quit
    // halfway skip the rest of setup on their next launch.
    if (_step == _Step.club) {
      final ok = _role == 'player' ? await _savePlayer() : await _saveProvider();
      if (!ok) return;
    }
    final i = _order.indexOf(_step);
    _touch(() => _step = _order[i + 1]);
  }

  void _back() {
    FocusScope.of(context).unfocus();
    final i = _order.indexOf(_step);
    if (i <= 0) return;
    _touch(() => _step = _order[i - 1]);
  }

  void _pickRole(String role) {
    if (_role == role) return;
    _touch(() => _role = role);
  }

  // ── saving ──────────────────────────────────────────────────────────────

  Future<bool> _savePlayer() async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return false;
    setState(() => _saving = true);
    try {
      await ref.read(profileServiceProvider).updateProfile(
            user.id,
            db.UserProfilesCompanion(
              uid: drift.Value(user.id),
              name: drift.Value(_name.text.trim()),
              role: const drift.Value('player'),
              handicap: drift.Value(_hcpUnknown ? null : _hcp),
              updatedAt: drift.Value(DateTime.now()),
            ),
          );
      final client = Supabase.instance.client;
      final matchedIds = _matched.map((m) => m['club_id'] as String).toSet();
      if (matchedIds.contains(_clubId)) {
        // On the club's roster: active in every matched club.
        for (final id in matchedIds) {
          await client.from('player_club_memberships').upsert(
            {'player_id': user.id, 'club_id': id, 'status': 'active', 'is_home_club': id == _clubId},
            onConflict: 'player_id, club_id',
          );
        }
      } else {
        await client.from('player_club_memberships').upsert(
          {'player_id': user.id, 'club_id': _clubId, 'status': 'pending', 'is_home_club': true},
          onConflict: 'player_id, club_id',
        );
      }
      return true;
    } catch (e) {
      if (mounted) TopNotification.showError(context, 'Couldn’t save your profile: $e');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _saveProvider() async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return false;
    final role = _role ?? 'coach';
    final course = _courses.where((c) => '${c.id}' == _clubId).firstOrNull;
    setState(() => _saving = true);
    try {
      final database = ref.read(databaseProvider);
      var verifiedCoach = false;
      if (role == 'coach' && user.email != null) {
        final coachMatches = _matched.where((m) => m['role'] == 'coach').toList();
        if (coachMatches.isNotEmpty) {
          verifiedCoach = true;
          for (final club in coachMatches) {
            await Supabase.instance.client.from('player_club_memberships').upsert(
              {'player_id': user.id, 'club_id': club['club_id'], 'status': 'active', 'is_home_club': false},
              onConflict: 'player_id, club_id',
            );
          }
        }
      }

      final price = role == 'caddie' ? (course?.caddieFee ?? 1000.0) : (double.tryParse(_rate.text.trim()) ?? 0.0);
      await database.upsertProvider(db.ProvidersCompanion.insert(
        userId: user.id,
        role: role,
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        experience: drift.Value(int.tryParse(_years.text.trim()) ?? 0),
        bio: drift.Value(_bio.text.trim()),
        price: drift.Value(price),
        coursesJson: drift.Value(jsonEncode([course?.name])),
        personalityType: drift.Value(role == 'caddie' ? _personality : null),
        specializationsJson: drift.Value(role == 'coach' && _focus.isNotEmpty ? _focus.join(',') : null),
        hasCertification: drift.Value(role == 'coach' ? (verifiedCoach || _hasCert) : false),
        certificationName: drift.Value(role == 'coach' && _hasCert ? _certName.text.trim() : null),
        certificationUrl: drift.Value(role == 'coach' ? _certImage?.path : null),
        coachingLocation: drift.Value(role == 'coach' ? _location : null),
        targetAudienceJson: drift.Value(role == 'coach' && _audience.isNotEmpty ? jsonEncode(_audience.toList()) : null),
        profileComplete: const drift.Value(true),
      ));

      await ref.read(profileServiceProvider).updateProfile(
            user.id,
            db.UserProfilesCompanion(
              uid: drift.Value(user.id),
              name: drift.Value(_name.text.trim()),
              avatarUrl: drift.Value(_photo?.path),
              pfpVerified: drift.Value(verifiedCoach || _photo != null),
              role: drift.Value(role),
              providerStatus: const drift.Value('AVAILABLE'),
              updatedAt: drift.Value(DateTime.now()),
            ),
          );

      final provider = await database.getProvider(user.id);
      if (provider != null) await ref.read(syncServiceProvider).syncProvider(provider);
      return true;
    } catch (e) {
      if (mounted) TopNotification.showError(context, 'Couldn’t save your profile: $e');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _teeOff() async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(profileServiceProvider).updateProfile(
            user.id,
            db.UserProfilesCompanion(
              uid: drift.Value(user.id),
              profileComplete: const drift.Value(true),
              updatedAt: drift.Value(DateTime.now()),
            ),
          );
      ref.invalidate(userProfileProvider);
      ref.read(syncServiceProvider).syncAllPending().catchError((e) => debugPrint('ONBOARDING: background sync $e'));
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) {
        TopNotification.showError(context, 'Error: $e');
        setState(() => _saving = false);
      }
    }
  }

  /// Take a photo or choose one. The camera alone left people stuck on this
  /// step when it wasn't available (no camera, access refused) because the
  /// step can't be passed without a photo.
  Future<void> _pickPhoto() async {
    final source = await showCupertinoModalPopup<ImageSource>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, ImageSource.camera), child: const Text('Take photo')),
          CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, ImageSource.gallery), child: const Text('Choose from photos')),
        ],
        cancelButton: CupertinoActionSheetAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
    if (source == null) return;
    try {
      final image = await ImagePicker().pickImage(source: source, imageQuality: 80, preferredCameraDevice: CameraDevice.front);
      if (image != null) _touch(() => _photo = File(image.path));
    } on PlatformException catch (e) {
      if (!mounted) return;
      TopNotification.showError(
        context,
        source == ImageSource.camera
            ? (e.code == 'camera_access_denied'
                ? 'Camera access is off. Allow it in Settings, or choose a photo instead.'
                : 'The camera isn’t available. Choose a photo instead.')
            : 'Couldn’t open your photos. Allow access in Settings and try again.',
      );
    }
  }

  Future<void> _pickCert() async {
    final image = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (image != null) _touch(() => _certImage = File(image.path));
  }


  // ── build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return Scaffold(backgroundColor: Ob.bg, body: Center(child: CupertinoActivityIndicator(color: Fo.sec)));
    }
    if (_step == _Step.done) return _buildDone();

    final (title, subtitle) = _copy;
    final first = _order.indexOf(_step) == 0 || (!_askRole && _step == _path.first);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !first) _back();
      },
      child: SetupPage(
        key: ValueKey(_step),
        step: _stepNum,
        total: _stepTotal,
        onBack: first ? null : _back,
        title: title,
        subtitle: subtitle,
        button: SetupButton(
          _step == _Step.club ? 'Finish setup' : 'Continue',
          busy: _saving,
          onTap: _canContinue && !_saving ? _next : null,
        ),
        children: _stepBody(),
      ),
    );
  }

  (String, String?) get _copy {
    final coach = _role == 'coach';
    return switch (_step) {
      _Step.role => ('How will you use ScoreCaddie?', 'We’ll set up the right app for you.'),
      _Step.name => ('Pick a username', 'It’s how you appear on club leaderboards and to friends.'),
      _Step.handicap => ('What’s your handicap index?', 'Your World Handicap System index. It updates as you post rounds.'),
      _Step.focus => ('What do you coach?', 'Pick everything you teach.'),
      _Step.audience => ('Who do you coach?', 'Pick all that apply.'),
      _Step.service => ('Where and how much?', 'Where you usually coach, and your rate for an hour.'),
      _Step.about => ('About you', 'Players see this on your profile before they book.'),
      _Step.photo => ('Add a photo of your face', coach ? 'Players book coaches they can recognise.' : 'Players book caddies they can recognise.'),
      _Step.personality => ('How are you on the bag?', 'Pick the one that fits you best.'),
      _Step.club => _role == 'player'
          ? ('Your home club', 'Pick the club you’re a member of. You can add more later.')
          : ('Where do you work?', coach ? 'Pick the course you coach from.' : 'Pick the course you caddie at.'),
      _Step.done => ('', null),
    };
  }

  List<Widget> _stepBody() => switch (_step) {
        _Step.role => _roleStep(),
        _Step.name => _nameStep(),
        _Step.handicap => _handicapStep(),
        _Step.focus => [_multi(_focusOptions, _focus)],
        _Step.audience => [_multi(_audienceOptions, _audience)],
        _Step.service => _serviceStep(),
        _Step.about => _aboutStep(),
        _Step.photo => _photoStep(),
        _Step.personality => [
            SetupChips([for (final o in _personalityOptions) SetupChip(o, on: _personality == o, onTap: () => _touch(() => _personality = o))]),
          ],
        _Step.club => _clubStep(),
        _Step.done => const [],
      };

  // ── role ────────────────────────────────────────────────────────────────

  List<Widget> _roleStep() => [
        SetupChoice(
          tone: FoTone.green,
          icon: LucideIcons.flag,
          title: 'I play golf',
          body: 'Score rounds, track your handicap and climb the club leaderboard.',
          on: _role == 'player',
          onTap: () => _pickRole('player'),
        ),
        const SizedBox(height: 12),
        SetupChoice(
          tone: FoTone.orange,
          icon: LucideIcons.graduationCap,
          title: 'I coach golf',
          body: 'Run sessions, assign drills and take bookings from players.',
          on: _role == 'coach',
          onTap: () => _pickRole('coach'),
        ),
        const SizedBox(height: 20),
        Center(
          child: TextButton(
            onPressed: () => ref.read(supabaseAuthServiceProvider).signOut(),
            child: Text.rich(TextSpan(style: Fo.t(15, color: Fo.sec), children: [
              const TextSpan(text: 'Wrong account? '),
              TextSpan(text: 'Sign out', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
            ])),
          ),
        ),
      ];

  // ── username ────────────────────────────────────────────────────────────

  List<Widget> _nameStep() {
    final st = _nameStatus;
    return [
      SetupField(
        controller: _name,
        prefix: '@',
        hint: 'yourname',
        big: true,
        autofill: const [AutofillHints.username],
        formatters: [FilteringTextInputFormatter.deny(RegExp(r'\s')), LengthLimitingTextInputFormatter(20)],
        onChanged: (_) => _touch(),
        onSubmitted: (_) => _next(),
      ),
      const SizedBox(height: 12),
      SetupHint(st.text, color: st.color),
    ];
  }

  // ── handicap ────────────────────────────────────────────────────────────

  void _setHcp(double v) => _touch(() => _hcp = ((v.clamp(0.0, 54.0)) * 10).round() / 10);

  List<Widget> _handicapStep() {
    Widget step(IconData icon, String label, double by) => FoPress(
          onTap: _hcpUnknown ? null : () => _setHcp(_hcp + by),
          label: label,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: Fo.fill, shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: _hcpUnknown ? Fo.sec : Ob.cream),
          ),
        );
    return [
      SetupCard(padding: const EdgeInsets.fromLTRB(16, 24, 16, 16), gap: 8, children: [
        Row(children: [
          step(LucideIcons.minus, 'Lower handicap by 0.1', -.1),
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: _hcpUnknown ? 'No handicap yet' : 'Handicap index ${_hcp.toStringAsFixed(1)}',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _hcpUnknown ? '–' : _hcp.toStringAsFixed(1),
                  textAlign: TextAlign.center,
                  style: Fo.t(72, weight: FontWeight.w700, height: 1, spacing: -2, color: _hcpUnknown ? Fo.sec : null)
                      .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
            ),
          ),
          step(LucideIcons.plus, 'Raise handicap by 0.1', .1),
        ]),
        Text(
          _hcpUnknown ? 'Your index appears after three 18-hole rounds.' : 'Handicap index, 0 to 54',
          textAlign: TextAlign.center,
          style: Fo.t(15, color: Fo.sec, height: 20 / 15),
        ),
        if (!_hcpUnknown)
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: Fo.green,
              inactiveTrackColor: Fo.track,
              thumbColor: Colors.white,
              overlayColor: Fo.green.withValues(alpha: .12),
              trackHeight: 4,
            ),
            child: Slider(
              value: _hcp,
              max: 54,
              divisions: 540,
              semanticFormatterCallback: (v) => v.toStringAsFixed(1),
              onChanged: (v) {
                if ((v * 10).round() != (_hcp * 10).round()) HapticFeedback.selectionClick();
                _setHcp(v);
              },
            ),
          ),
      ]),
      const SizedBox(height: 16),
      FoList([
        FoRow(
          'I don’t have one yet',
          tone: FoTone.grey,
          icon: LucideIcons.circleHelp,
          toggle: _hcpUnknown,
          onTap: () => _touch(() => _hcpUnknown = !_hcpUnknown),
        ),
      ]),
    ];
  }

  // ── coach: focus, audience, service, about, photo ───────────────────────

  Widget _multi(List<String> options, Set<String> selected) => SetupChips([
        for (final o in options)
          SetupChip(o, on: selected.contains(o), onTap: () => _touch(() => selected.contains(o) ? selected.remove(o) : selected.add(o))),
      ]);

  List<Widget> _serviceStep() => [
        const SetupLabel('Where you coach'),
        const SizedBox(height: 8),
        SetupChips([for (final o in _locationOptions) SetupChip(o, on: _location == o, onTap: () => _touch(() => _location = o))]),
        const SizedBox(height: 24),
        SetupField(
          controller: _rate,
          label: 'Hourly rate',
          prefix: 'KES',
          hint: '2,500',
          keyboard: TextInputType.number,
          formatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => _touch(),
          suffix: Padding(padding: const EdgeInsets.only(right: 10), child: Text('per hour', style: Fo.t(15, color: Fo.sec))),
        ),
      ];

  List<Widget> _aboutStep() => [
        SetupCard(children: [
          SetupField(
            controller: _phone,
            label: 'Phone number',
            hint: '0712 345 678',
            keyboard: TextInputType.phone,
            autofill: const [AutofillHints.telephoneNumber],
            action: TextInputAction.next,
            onChanged: (_) => _touch(),
          ),
          SetupField(
            controller: _years,
            label: 'Years of experience',
            hint: '5',
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            action: TextInputAction.next,
            onChanged: (_) => _touch(),
          ),
          SetupField(
            controller: _bio,
            label: 'About you',
            hint: 'What players can expect from you',
            lines: 4,
            caps: TextCapitalization.sentences,
            onChanged: (_) => _touch(),
          ),
        ]),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('Players call this number to book you.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ),
      ];

  List<Widget> _photoStep() => [
        Center(
          child: FoPress(
            onTap: _pickPhoto,
            label: _photo == null ? 'Add a face photo' : 'Change face photo',
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 148,
                height: 148,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Ob.cardFill,
                  image: _photo != null ? DecorationImage(image: FileImage(_photo!), fit: BoxFit.cover) : null,
                ),
                child: _photo == null ? Icon(LucideIcons.user, size: 56, color: Fo.chev) : null,
              ),
              Positioned(
                right: 4,
                bottom: 4,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Fo.green, shape: BoxShape.circle, border: Border.all(color: Ob.bg, width: 3)),
                  child: Icon(LucideIcons.camera, size: 18, color: Fo.onAccent),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _photo == null ? 'Tap to take or choose a photo' : 'Looking good. Tap to change it.',
          textAlign: TextAlign.center,
          style: Fo.t(15, color: Fo.sec),
        ),
        if (_role == 'coach') ...[
          const SizedBox(height: 28),
          FoList([
            FoRow('I’m a certified coach', tone: FoTone.blue, icon: LucideIcons.badgeCheck, toggle: _hasCert, onTap: () => _touch(() => _hasCert = !_hasCert)),
            if (_hasCert)
              FoRow(
                _certImage == null ? 'Upload your certificate' : 'Certificate added',
                tone: _certImage == null ? FoTone.grey : FoTone.green,
                icon: _certImage == null ? LucideIcons.upload : LucideIcons.check,
                subtitle: _certImage == null ? 'Optional. A photo of it is fine.' : 'Tap to choose a different one',
                onTap: _pickCert,
              ),
          ]),
          if (_hasCert) ...[
            const SizedBox(height: 16),
            SetupField(controller: _certName, label: 'Certification', hint: 'PGA Professional', caps: TextCapitalization.words, onChanged: (_) => _touch()),
          ],
        ],
      ];

  // ── home club ───────────────────────────────────────────────────────────

  List<Widget> _clubStep() {
    final q = _clubQuery.text.trim().toLowerCase();
    // Players pick from the clubs on ScoreCaddie (roster matches first);
    // coaches and caddies pick the course they work from.
    final roster = _role == 'player'
        ? [for (final m in _matched) (id: m['club_id'] as String, name: (m['club_name'] ?? 'Club') as String, town: 'You’re on this club’s roster', logo: null as String?)]
        : <({String id, String name, String town, String? logo})>[];
    final all = _role == 'player'
        ? [
            for (final c in _clubs)
              if (!_matched.any((m) => m['club_id'] == c['id']))
                (id: c['id'] as String, name: (c['name'] ?? '') as String, town: (c['location'] ?? '') as String, logo: c['logo_url'] as String?),
          ]
        : [for (final c in _courses) (id: '${c.id}', name: c.name, town: c.location, logo: null as String?)];
    bool hit(({String id, String name, String town, String? logo}) c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.town.toLowerCase().contains(q);
    final shownRoster = roster.where(hit).toList();
    final shown = all.where(hit).toList();

    FoList list(List<({String id, String name, String town, String? logo})> items) => FoList([
          for (final c in items)
            FoRow(
              c.name,
              leading: FoCrest(c.name, size: 36, logoUrl: c.logo),
              subtitle: c.town.isEmpty ? null : c.town,
              semanticLabel: '${c.name}${c.town.isEmpty ? '' : ', ${c.town}'}${_clubId == c.id ? ', selected' : ''}',
              onTap: () => _touch(() => _clubId = c.id),
              trailing: SetupRadio(on: _clubId == c.id),
            ),
        ]);

    return [
      SetupField(
        controller: _clubQuery,
        hint: _role == 'player' ? 'Search clubs' : 'Search courses',
        onChanged: (_) => _touch(),
        suffix: Padding(padding: const EdgeInsets.only(right: 10), child: Icon(LucideIcons.search, size: 18, color: Fo.sec)),
      ),
      const SizedBox(height: 20),
      if (_loadingClubs)
        Padding(padding: const EdgeInsets.only(top: 24), child: Center(child: CupertinoActivityIndicator(color: Fo.sec)))
      else if (roster.isEmpty && all.isEmpty)
        // Nothing loaded at all (offline, or the request failed).
        FoList([
          FoRow('Couldn’t load clubs', tone: FoTone.orange, icon: LucideIcons.wifiOff, subtitle: 'Tap to try again', onTap: () {
            setState(() => _loadingClubs = true);
            _loadClubs();
          }),
        ])
      else if (shownRoster.isEmpty && shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('No club matches “${_clubQuery.text.trim()}”.', style: Fo.t(15, color: Fo.sec)),
        )
      else ...[
        if (shownRoster.isNotEmpty) ...[
          const SetupLabel('Your clubs'),
          const SizedBox(height: 8),
          list(shownRoster),
          const SizedBox(height: 20),
          if (shown.isNotEmpty) ...[const SetupLabel('All clubs'), const SizedBox(height: 8)],
        ],
        if (shown.isNotEmpty) list(shown),
      ],
    ];
  }

  // ── done ────────────────────────────────────────────────────────────────

  Widget _buildDone() {
    final n = _name.text.trim().isEmpty ? 'golfer' : _name.text.trim();
    final player = _role == 'player';
    final coach = _role == 'coach';
    final club = player
        ? [..._matched.map((m) => (id: m['club_id'], name: m['club_name'], logo: null)), ..._clubs.map((c) => (id: c['id'], name: c['name'], logo: c['logo_url']))]
            .where((e) => e.id == _clubId)
            .map((e) => (name: '${e.name}', logo: e.logo as String?))
            .firstOrNull
        : _courses.where((c) => '${c.id}' == _clubId).map((c) => (name: c.name, logo: null as String?)).firstOrNull;
    final pending = player && !_matched.any((m) => m['club_id'] == _clubId);

    return PopScope(
      canPop: false,
      child: SetupPage(
        header: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(gradient: FoTone.green.gradient, shape: BoxShape.circle),
            child: const Icon(LucideIcons.check, size: 32, color: Colors.white),
          ),
        ),
        title: 'You’re all set, @$n',
        subtitle: 'You can change any of this later from your profile.',
        button: SetupButton(player ? 'Tee off' : 'Get started', busy: _saving, onTap: _saving ? null : _teeOff),
        children: [
          FoList([
            if (player)
              FoRow('Handicap index', tone: FoTone.green, icon: LucideIcons.trendingDown, value: _hcpUnknown ? 'After 3 rounds' : _hcp.toStringAsFixed(1))
            else if (coach) ...[
              FoRow('Coaching', tone: FoTone.orange, icon: LucideIcons.graduationCap, value: _focus.length == 1 ? _focus.first : '${_focus.length} areas'),
              FoRow('Rate', tone: FoTone.blue, icon: LucideIcons.banknote, value: 'KES ${_rate.text.trim()} / hr'),
            ] else
              FoRow('On the bag', tone: FoTone.orange, icon: LucideIcons.briefcase, value: _personality ?? '—'),
            FoRow(
              player ? 'Home club' : 'Works at',
              leading: club == null ? null : FoCrest(club.name, size: 30, logoUrl: club.logo),
              tone: FoTone.grey,
              icon: LucideIcons.mapPin,
              value: club?.name ?? '—',
            ),
          ]),
          if (pending) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Your club still has to confirm you as a member.',
                style: Fo.t(13, color: Fo.sec, height: 18 / 13),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
