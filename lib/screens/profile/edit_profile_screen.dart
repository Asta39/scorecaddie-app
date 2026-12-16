import 'package:drift/drift.dart' as drift;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/config/app_config.dart';
import '../../core/database/database.dart' as db;
import '../../core/providers/club_feed_provider.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

/// Black pill on light, white pill on dark: chosen chips and segments.
const _sel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _selFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

/// What other golfers see: photo, name, home club, usual tees, email and
/// who can see the rest. Nothing is saved until Save changes.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  // The saved values, to tell what changed.
  String _name0 = '', _email0 = '', _tees0 = '', _privacy0 = 'Private';
  int? _club0;

  String _tees = '';
  String _privacy = 'Private';
  int? _clubId;
  String? _clubName;
  List<String> _teeNames = const ['Black', 'Blue', 'White', 'Yellow', 'Red'];

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    _email.addListener(() => setState(() {}));
    _loadTees();
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  /// The tee colours the courses on this phone use, in a sensible order.
  Future<void> _loadTees() async {
    try {
      final database = ref.read(databaseProvider);
      // Only plain colours: some courses name tees after animals or genders,
      // and the usual-tees match is by colour.
      const order = ['Black', 'Gold', 'Blue', 'White', 'Yellow', 'Green', 'Red'];
      final names = <String>{
        for (final t in await database.select(database.tees).get())
          if (order.contains(_cap(t.name.trim().toLowerCase()))) _cap(t.name.trim().toLowerCase()),
      };
      if (names.isEmpty || !mounted) return;
      int rank(String n) => order.contains(n) ? order.indexOf(n) : order.length;
      setState(() => _teeNames = names.toList()..sort((a, b) => rank(a).compareTo(rank(b))));
    } catch (_) {}
  }

  void _fill(db.UserProfile? p, String? email) {
    if (_loaded || p == null) return;
    _loaded = true;
    _name.text = _name0 = p.name;
    _email.text = _email0 = email ?? '';
    _tees = _tees0 = _cap((p.preferredTees ?? '').trim().toLowerCase());
    _privacy = _privacy0 = p.privacyLevel == 'Public' ? 'Public' : 'Private';
    _clubId = _club0 = p.homeCourseId;
    _clubName = p.homeCourseName;
  }

  bool get _dirty =>
      _name.text.trim() != _name0 || _email.text.trim() != _email0 || _tees != _tees0 || _privacy != _privacy0 || _clubId != _club0;

  static String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final user = ref.watch(authStateProvider).valueOrNull;
    _fill(profile, user?.email);
    final homeClub = _clubName ?? ref.watch(homeClubNameProvider);

    return PopScope(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && mounted) {
          // Let the page go: mark what's on screen as the saved state, then leave.
          setState(() {
            _name0 = _name.text.trim();
            _email0 = _email.text.trim();
            _tees0 = _tees;
            _privacy0 = _privacy;
            _club0 = _clubId;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) context.pop();
          });
        }
      },
      child: Stack(children: [
        FoPage(
          // Through maybePop, so unsaved changes get asked about.
          onBack: () => Navigator.of(context).maybePop(),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text('Edit profile', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
                Text('What other golfers see', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
              ]),
            ),
            const SizedBox(height: 28),
            if (profile == null)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CupertinoActivityIndicator()))
            else ...[
              _photo(profile),
              const SizedBox(height: 24),
              _card([
                _field('Name', _name, hint: 'Your name', caps: TextCapitalization.words),
              ]),
              const SizedBox(height: 28),
              _heading(FoTone.green, LucideIcons.flag, 'Your golf'),
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: ColoredBox(
                  color: Ob.cardFill,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    FoList([
                      FoRow('Home club',
                          tone: FoTone.teal,
                          icon: LucideIcons.mapPin,
                          leading: homeClub == null ? null : FoCrest(homeClub, size: 30, radius: 7),
                          value: homeClub == null ? 'Not set' : _short(homeClub),
                          onTap: _pickClub),
                    ]),
                    Container(height: .5, margin: const EdgeInsets.only(left: 16), color: Fo.sep),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _label('Usual tees'),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final t in _teeNames)
                            _chip(t, t == _tees, () => setState(() => _tees = t == _tees ? '' : t)),
                        ]),
                        const SizedBox(height: 10),
                        Text('Picked first when you start a round at a new course.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                      ]),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 28),
              _heading(FoTone.blue, LucideIcons.mail, 'Contact'),
              _card([
                _field('Email', _email, hint: 'you@example.com', keyboard: TextInputType.emailAddress),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                  child: Text('A new address only takes over once you tap the link we send to it.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ),
              ]),
              const SizedBox(height: 28),
              _heading(FoTone.violet, LucideIcons.eye, 'Who can see it'),
              _segments(),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                child: Text(
                  _privacy == 'Public'
                      ? 'Golfers can find you and see your handicap and rounds.'
                      : 'Friends see your handicap and rounds. Everyone else sees your name and club.',
                  style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                ),
              ),
              const SizedBox(height: 28),
              FoPill(
                label: _saving ? 'Saving…' : 'Save changes',
                background: _dirty ? _sel : Fo.fill,
                foreground: _dirty ? _selFg : Fo.sec,
                height: 52,
                onTap: _dirty && !_saving ? _save : null,
              ),
            ],
          ],
        ),
        if (_saving) const Positioned.fill(child: ColoredBox(color: Color(0x33000000))),
      ]),
    );
  }

  Widget _photo(db.UserProfile p) {
    final name = p.name.trim().isEmpty ? 'Golfer' : p.name.trim();
    final parts = name.split(RegExp(r'\s+'));
    final initials = (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    final url = p.avatarUrl;
    return Column(children: [
      Semantics(
        button: true,
        label: 'Change profile photo',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: _pickPhoto,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 128,
              height: 128,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: url == null || url.isEmpty ? FoTone.green.gradient : null,
                border: Border.all(color: Ob.cardFill, width: 4),
                boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 20, offset: Offset(0, 6))],
              ),
              alignment: Alignment.center,
              child: url == null || url.isEmpty
                  ? Text(initials, style: Fo.t(44, weight: FontWeight.w700, color: Colors.white))
                  : ProfileImage(url: url, name: name, size: 120, isCircle: true),
            ),
            Positioned(
              right: -2,
              bottom: 2,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: FoTone.green.gradient, border: Border.all(color: Ob.bg, width: 3)),
                child: const Icon(LucideIcons.camera, size: 17, color: Colors.white),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: _pickPhoto,
        child: Text('Change photo', style: Fo.t(17, weight: FontWeight.w600, color: Fo.green)),
      ),
    ]);
  }

  Widget _card(List<Widget> children) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _heading(FoTone tone, IconData icon, String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(children: [
          FoTile(tone, icon),
          const SizedBox(width: 8),
          Expanded(child: Semantics(header: true, child: Text(title, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
        ]),
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(text, style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 18 / 13)),
      );

  Widget _field(String label, TextEditingController c, {String? hint, TextInputType? keyboard, TextCapitalization caps = TextCapitalization.none}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _label(label),
        const SizedBox(height: 6),
        Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(14)),
          child: TextField(
            controller: c,
            keyboardType: keyboard,
            textCapitalization: caps,
            autocorrect: keyboard != TextInputType.emailAddress,
            style: Fo.t(17, height: 22 / 17),
            decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17)),
          ),
        ),
      ]);

  Widget _chip(String label, bool on, VoidCallback onTap) => Semantics(
        button: true,
        selected: on,
        label: '$label tees',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: on ? _sel : Fo.fill, borderRadius: BorderRadius.circular(17)),
            child: Center(widthFactor: 1, child: Text(label, style: Fo.t(15, weight: on ? FontWeight.w600 : FontWeight.w500, color: on ? _selFg : null))),
          ),
        ),
      );

  Widget _segments() {
    const options = [('Public', 'Everyone'), ('Private', 'Friends')];
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(20)),
      child: Row(children: [
        for (final (v, label) in options)
          Expanded(
            child: Semantics(
              button: true,
              selected: v == _privacy,
              label: '$label can see your profile',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _privacy = v);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(color: v == _privacy ? _sel : Colors.transparent, borderRadius: BorderRadius.circular(17)),
                  alignment: Alignment.center,
                  child: Text(label, style: Fo.t(15, weight: v == _privacy ? FontWeight.w600 : FontWeight.w500, color: v == _privacy ? _selFg : null)),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  /// "Karen Country Club" → "Karen CC", "Muthaiga Golf Club" → "Muthaiga".
  static String _short(String course) => course
      .replaceAll(RegExp(r'\s+Golf\s*(Hotel\s*)?(&|and)\s*Country Club$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+Country Club$', caseSensitive: false), ' CC')
      .replaceAll(RegExp(r'\s+Golf Club$', caseSensitive: false), '')
      .trim();

  Future<T?> _sheet<T>(WidgetBuilder builder) => showModalBottomSheet<T>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: builder,
      );

  Future<void> _pickClub() async {
    final courses = await ref.read(databaseProvider).getAllCourses(null);
    if (!mounted) return;
    final picked = await _sheet<db.Course>(
      (ctx) => FoSheet(
        title: 'Home club',
        subtitle: 'Your club’s news, events and leaderboard.',
        children: [
          FoList(color: Fo.sheetCard, [
            for (final c in courses)
              FoRow(c.name, leading: FoCrest(c.name, size: 30, radius: 7), value: c.id == _clubId ? 'Home' : null, onTap: () => Navigator.pop(ctx, c)),
          ]),
        ],
      ),
    );
    if (picked != null) {
      setState(() {
        _clubId = picked.id;
        _clubName = picked.name;
      });
    }
  }

  /// Photos are saved from their own page, straight away.
  void _pickPhoto() => context.push('/profile/photo');

  Future<bool> _confirmDiscard() async {
    final ok = await _sheet<bool>(
      (ctx) => FoSheet(
        title: 'Discard your changes?',
        subtitle: 'You haven’t saved them yet.',
        footer: Row(children: [
          Expanded(child: FoPill(label: 'Keep editing', background: Fo.fill, foreground: Ob.cream, onTap: () => Navigator.pop(ctx, false))),
          const SizedBox(width: 10),
          Expanded(child: FoPill(label: 'Discard', background: Fo.destructive, foreground: Colors.white, onTap: () => Navigator.pop(ctx, true))),
        ]),
        children: const [],
      ),
    );
    return ok == true;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    if (name.isEmpty) {
      TopNotification.showError(context, 'Add your name first.');
      return;
    }
    if (email != _email0 && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      TopNotification.showError(context, 'That email doesn’t look right.');
      return;
    }
    // The demo account is a real account wearing a made-up name: don't
    // write any of it back.
    if (AppConfig.demoMode) {
      _name0 = name;
      _email0 = email;
      _tees0 = _tees;
      _privacy0 = _privacy;
      _club0 = _clubId;
      TopNotification.showSuccess(context, 'Demo account: nothing was saved');
      context.pop();
      return;
    }
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    setState(() => _saving = true);
    var emailSent = false;
    try {
      await ref.read(profileServiceProvider).updateProfile(
            user.uid,
            db.UserProfilesCompanion(
              name: drift.Value(name),
              preferredTees: drift.Value(_tees.isEmpty ? null : _tees),
              privacyLevel: drift.Value(_privacy),
              homeCourseId: drift.Value(_clubId),
              homeCourseName: drift.Value(_clubName),
            ),
          );
      if (email != _email0) {
        await ref.read(supabaseAuthServiceProvider).updateEmail(email);
        emailSent = true;
      }
      ref.invalidate(userProfileProvider);
      _name0 = name;
      _email0 = emailSent ? email : _email0;
      _tees0 = _tees;
      _privacy0 = _privacy;
      _club0 = _clubId;
      if (!mounted) return;
      TopNotification.showSuccess(context, emailSent ? 'Saved. Check your inbox to confirm the new email.' : 'Profile saved');
      context.pop();
    } catch (e) {
      debugPrint('Edit profile: $e');
      if (mounted) TopNotification.showError(context, 'Couldn’t save. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
