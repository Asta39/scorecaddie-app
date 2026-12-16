import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:drift/drift.dart' as drift;
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../onboarding/ob_app.dart';
import '../onboarding/ob_forms.dart';
import '../onboarding/ob_style.dart';
import '../../core/config/app_config.dart';
import '../../core/providers/club_feed_provider.dart';
import '../../providers/app_providers.dart';
import '../../core/database/database.dart' as db;
import '../../core/models/auth_user.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/top_notification.dart';
import '../../widgets/sheet_text_controller.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

/// Pink for labels, which [Fo] has no token for.
const _pink = ObColor(Color(0xFFC2304C), Color(0xFFFF6B86));

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _search = TextEditingController();
  bool _isProcessing = false;
  bool _notifs = true;
  bool _searching = false;

  /// The demo account is a real account shown under a made-up name, and
  /// these settings sync to it. In demo builds nothing here is saved.
  bool _demoBlocked() {
    if (!AppConfig.demoMode) return false;
    TopNotification.showSuccess(context, 'Demo account: nothing was saved');
    return true;
  }

  void _pickImage() => context.push('/profile/photo');

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _notifs = p.getBool('notifications_on') ?? true);
    });
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _setNotifs(bool on) async {
    if (_demoBlocked()) return;
    setState(() => _notifs = on);
    try {
      (await SharedPreferences.getInstance()).setBool('notifications_on', on);
      on ? OneSignal.User.pushSubscription.optIn() : OneSignal.User.pushSubscription.optOut();
    } catch (e) {
      debugPrint('Notifications toggle: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final profile = profileAsync.valueOrNull;

    return Stack(children: [
      FoPage(
        actions: [
          FoRoundButton(_searching ? LucideIcons.x : LucideIcons.search, _searching ? 'Close search' : 'Search settings', () {
            setState(() => _searching = !_searching);
            if (!_searching) _search.clear();
          }),
        ],
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text('Settings', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
              Text('Account, golf and privacy', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
          const SizedBox(height: 24),
          if (profileAsync.isLoading && profile == null)
            const Padding(padding: EdgeInsets.all(48), child: Center(child: CupertinoActivityIndicator()))
          else if (profileAsync.hasError && profile == null)
            _note('Couldn’t load your profile. Check your connection and try again.')
          else
            ..._buildContent(context, profile, user),
        ],
      ),
      if (_isProcessing) Container(color: Colors.black54, child: const Center(child: CupertinoActivityIndicator(color: Colors.white))),
    ]);
  }

  List<Widget> _buildContent(BuildContext context, db.UserProfile? profile, AuthUser? user) {
    final bool isGoogleUser = user?.metadata?['iss']?.contains('google') ?? false;
    final bool isCaddie = profile?.role == 'caddie';
    final bool isPro = profile?.role == 'coach' || isCaddie;
    final homeClub = ref.watch(homeClubNameProvider) ?? profile?.homeCourseName;
    final clubs = ref.watch(userClubMembershipsProvider).valueOrNull?.length;
    final metres = profile?.units == 'Meters';
    final tees = (profile?.preferredTees ?? '').trim();

    final sections = <(String, List<FoRow>)>[
      ('Account', [
        FoRow('Name', tone: FoTone.grey, icon: LucideIcons.user, value: profile?.name ?? 'Not set', onTap: () => _showEditNameDialog(context, profile?.name)),
        FoRow('Email', tone: FoTone.blue, icon: LucideIcons.mail, value: user?.email ?? 'Not set', onTap: () => _showEditEmailDialog(context, user?.email ?? '')),
        FoRow(isGoogleUser ? 'Set a password' : 'Password', tone: FoTone.grey, icon: LucideIcons.lock, onTap: () => _showChangePasswordDialog(context)),
        if (!isPro) ...[
          FoRow('Home club',
              tone: FoTone.green,
              icon: LucideIcons.flag,
              leading: homeClub == null ? null : FoCrest(homeClub, size: 30, radius: 7),
              value: homeClub == null ? 'Not set' : _short(homeClub),
              onTap: _pickHomeCourse),
          FoRow('My clubs', tone: FoTone.violet, icon: LucideIcons.users, value: clubs == null || clubs == 0 ? 'Join a club' : '$clubs', onTap: () => context.push('/profile/clubs')),
        ],
      ]),
      if (isPro) (isCaddie ? 'Your caddie profile' : 'Your coaching profile', _buildProviderSettings(profile)),
      if (!isPro)
        ('Golf', [
          FoRow('Usual tees', tone: FoTone.teal, icon: LucideIcons.circleDot, value: tees.isEmpty ? 'Not set' : _cap(tees), onTap: _pickTees),
          FoRow('Distances', tone: FoTone.green, icon: LucideIcons.ruler, value: metres ? 'Metres' : 'Yards', onTap: _pickUnits),
        ]),
      ('Privacy and alerts', [
        if (!isCaddie)
          FoRow('Public profile',
              tone: FoTone.teal,
              icon: LucideIcons.eye,
              subtitle: 'Others can see your index',
              toggle: profile?.privacyLevel == 'Public',
              onTap: () => _updateProfile(db.UserProfilesCompanion(privacyLevel: drift.Value(profile?.privacyLevel == 'Public' ? 'Private' : 'Public')))),
        FoRow('Notifications', tone: FoTone.pink, icon: LucideIcons.bell, subtitle: 'Tee times, results and requests', toggle: _notifs, onTap: () => _setNotifs(!_notifs)),
        FoRow('How we use your data', tone: FoTone.blue, icon: LucideIcons.shield, onTap: () => _showDataUsageInfo(context, isCaddie)),
      ]),
      ('Help', [
        FoRow('Help and questions', tone: FoTone.blue, icon: LucideIcons.circleHelp, onTap: () => context.push('/help', extra: profile?.role)),
        FoRow('Talk to support', tone: FoTone.green, icon: LucideIcons.messageCircle, value: 'WhatsApp', onTap: _launchWhatsApp),
        FoRow('Report a problem', tone: FoTone.orange, icon: LucideIcons.circleAlert, onTap: _launchEmail),
      ]),
    ];

    // Searching: only the rows that match, under their section names.
    final q = _search.text.trim().toLowerCase();
    bool hit(FoRow r) => [r.title, r.value, r.subtitle].any((t) => t != null && t.toLowerCase().contains(q));
    final shown = [
      for (final (name, rows) in sections)
        if (rows.where((r) => q.isEmpty || hit(r)).toList() case final rs when rs.isNotEmpty) (name, rs),
    ];

    return [
      if (_searching) ...[
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Icon(LucideIcons.search, size: 18, color: Fo.sec),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.search,
                style: Fo.t(17),
                decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: 'Search settings', hintStyle: Fo.t(17, color: Fo.sec)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 24),
      ],
      if (q.isEmpty) ...[
        _profileCard(profile, isPro: isPro, isCaddie: isCaddie, homeClub: homeClub),
        const SizedBox(height: 24),
        Row(children: [
          if (AppConfig.darkMode)
            _quick(FoTone.violet, Fo.violet, LucideIcons.moon, 'Appearance', const {'System': 'Automatic', 'Light': 'Light', 'Dark': 'Dark'}[ObAppearance.choice.value]!, _pickAppearance)
          else
            _quick(FoTone.teal, const ObColor(Color(0xFF178EA4), Color(0xFF45C6DC)), LucideIcons.circleDot, 'Tees', tees.isEmpty ? 'Not set' : _cap(tees), _pickTees),
          const SizedBox(width: 10),
          _quick(FoTone.green, Fo.green, LucideIcons.ruler, 'Distances', metres ? 'Metres' : 'Yards', _pickUnits),
          const SizedBox(width: 10),
          _quick(FoTone.pink, _pink, LucideIcons.bell, 'Alerts', _notifs ? 'On' : 'Off', () => _setNotifs(!_notifs)),
        ]),
      ],
      if (shown.isEmpty) ...[
        _note('No settings match “${_search.text.trim()}”.'),
      ],
      for (final (name, rows) in shown) ...[
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Semantics(header: true, child: Text(name, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
        ),
        FoList(rows),
      ],
      if (q.isEmpty) ...[
        const SizedBox(height: 28),
        FoPill(label: 'Sign out', background: Ob.cardFill, foreground: Fo.destructive, height: 52, onTap: () => _showLogoutConfirmation(context)),
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            onPressed: () => _showDeleteConfirmation(context),
            child: Text('Delete my account', style: Fo.t(15, color: Fo.destructive)),
          ),
        ),
        Text('Your rounds are saved on this phone and synced when you’re online.', textAlign: TextAlign.center, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      ],
    ];
  }

  Widget _profileCard(db.UserProfile? profile, {required bool isPro, required bool isCaddie, String? homeClub}) {
    final name = (profile?.name.trim().isNotEmpty ?? false) ? profile!.name : 'Golfer';
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty ? 'G' : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    final hi = ref.watch(handicapProvider).valueOrNull?.currentIndex ?? profile?.handicap;
    final teal = FoTone.teal.deep;
    final url = profile?.avatarUrl;
    final line = [
      if (isPro) (isCaddie ? 'Caddie' : 'Coach') else if (hi != null) 'HC ${hi.toStringAsFixed(1)}',
      ?homeClub,
    ].join(' · ');
    return FoGradCard(
      tone: FoTone.teal,
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Semantics(
            button: true,
            label: 'Change profile photo',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: _pickImage,
              child: Stack(clipBehavior: Clip.none, children: [
                Container(
                  width: 64,
                  height: 64,
                  clipBehavior: Clip.antiAlias,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: url == null || url.isEmpty
                      ? Text(initials, style: Fo.t(24, weight: FontWeight.w700, color: teal))
                      : ProfileImage(url: url, name: name, size: 64, isCircle: true),
                ),
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: teal, width: 1.5)),
                    child: Icon(LucideIcons.camera, size: 12, color: teal),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(22, weight: FontWeight.w700, color: Colors.white, height: 28 / 22)),
              if (line.isNotEmpty) Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(15, color: Colors.white.withValues(alpha: .92), height: 20 / 15)),
              if (profile != null) Text('Joined ${DateFormat('MMMM y').format(profile.createdAt)}', style: Fo.t(13, color: Colors.white.withValues(alpha: .85), height: 18 / 13)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: FoPill(label: isPro ? 'Edit name' : 'Edit profile', height: 40, fontSize: 15, background: Colors.white, foreground: teal, onTap: () => isPro ? _showEditNameDialog(context, profile?.name) : context.push('/profile/edit'))),
          if (!isPro) ...[
            const SizedBox(width: 10),
            Expanded(
              child: FoPill(
                label: 'Member card',
                height: 40,
                fontSize: 15,
                background: Colors.white.withValues(alpha: .2),
                foreground: Colors.white,
                onTap: () => context.push('/profile/clubs'),
              ),
            ),
          ],
        ]),
      ]),
    );
  }

  Widget _quick(FoTone tone, Color color, IconData icon, String label, String value, VoidCallback onTap) => Expanded(
        child: FoPress(
          label: '$label, $value',
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FoTile(tone, icon, size: 34, radius: 10, iconSize: 18),
              const SizedBox(height: 10),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, weight: FontWeight.w600, color: color, height: 18 / 13)),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
            ]),
          ),
        ),
      );

  Widget _note(String text) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Text(text, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
      );

  static String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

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

  Future<void> _pickHomeCourse() async {
    final courses = await ref.read(databaseProvider).getAllCourses(null);
    if (!mounted) return;
    final current = ref.read(userProfileProvider).valueOrNull?.homeCourseId;
    final picked = await _sheet<db.Course>(
      (ctx) => FoSheet(
        title: 'Home club',
        subtitle: 'Your club’s news, events and leaderboard.',
        children: [
          FoList(color: Fo.sheetCard, [
            for (final c in courses)
              FoRow(c.name, leading: FoCrest(c.name, size: 30, radius: 7), value: c.id == current ? 'Home' : null, onTap: () => Navigator.pop(ctx, c)),
          ]),
        ],
      ),
    );
    if (picked != null) {
      _updateProfile(db.UserProfilesCompanion(homeCourseId: drift.Value(picked.id), homeCourseName: drift.Value(picked.name)));
    }
  }

  Future<void> _pickTees() async {
    // Only plain colours: some courses name tees after animals or genders.
    const colours = ['Black', 'Gold', 'Blue', 'White', 'Yellow', 'Green', 'Red'];
    final found = <String>{};
    try {
      final database = ref.read(databaseProvider);
      for (final t in await database.select(database.tees).get()) {
        found.add(_cap(t.name.trim().toLowerCase()));
      }
    } catch (_) {}
    final names = <String>{for (final c in colours) if (found.contains(c)) c};
    if (names.isEmpty) names.addAll(const ['Black', 'Blue', 'White', 'Yellow', 'Red']);
    final now = _cap((ref.read(userProfileProvider).valueOrNull?.preferredTees ?? '').trim().toLowerCase());
    final v = await _pickOne<String>('Usual tees', [for (final n in names) (n, n)], note: 'Picked first when you start a round at a course you haven’t played.', selected: now);
    if (v != null) _updateProfile(db.UserProfilesCompanion(preferredTees: drift.Value(v)));
  }

  Future<void> _pickUnits() async {
    final now = ref.read(userProfileProvider).valueOrNull?.units ?? 'Yards';
    final v = await _pickOne<String>('Distances', const [('Yards', 'Yards'), ('Meters', 'Metres')], note: 'For your bag and course distances.', selected: now);
    if (v != null && v != now) _updateProfile(db.UserProfilesCompanion(units: drift.Value(v)));
  }

  Future<void> _pickAppearance() async {
    final now = ObAppearance.choice.value;
    final v = await _pickOne<String>('Appearance', const [('System', 'Automatic'), ('Light', 'Light'), ('Dark', 'Dark')], note: 'Automatic follows your phone.', selected: now);
    if (v == null || v == now) return;
    (await SharedPreferences.getInstance()).setString('appearance', v);
    ObAppearance.choice.value = v;
  }

  /// A sheet with one text field; returns the text on Save.
  Future<String?> _askText(String title, {String? initial, String? hint, String? note, bool obscure = false, bool long = false, TextInputType? keyboard}) {
    return _sheet<String>(
      (ctx) => SheetTextController(
        text: initial,
        builder: (ctx, c) => FoSheet(
          title: title,
          subtitle: note,
          footer: FoPill(label: 'Save', background: Fo.green, foreground: Fo.onAccent, onTap: () => Navigator.pop(ctx, c.text)),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: Fo.sheetCard, borderRadius: BorderRadius.circular(14)),
              child: TextField(
                controller: c,
                autofocus: true,
                obscureText: obscure,
                keyboardType: keyboard,
                maxLines: long ? 5 : 1,
                style: Fo.t(17),
                decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintStyle: Fo.t(17, color: Fo.sec)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _confirm(String title, String body, String yes, {bool danger = false}) async {
    final ok = await _sheet<bool>(
      (ctx) => FoSheet(
        title: title,
        subtitle: body,
        footer: Row(children: [
          Expanded(child: FoPill(label: 'Cancel', background: Fo.fill, foreground: Ob.cream, onTap: () => Navigator.pop(ctx, false))),
          const SizedBox(width: 10),
          Expanded(child: FoPill(label: yes, background: danger ? Fo.destructive : Fo.green, foreground: Colors.white, onTap: () => Navigator.pop(ctx, true))),
        ]),
        children: const [],
      ),
    );
    return ok == true;
  }

  Future<T?> _pickOne<T>(String title, List<(T, String)> options, {String? note, T? selected}) => _sheet<T>(
        (ctx) => FoSheet(
          title: title,
          subtitle: note,
          children: [
            FoList(color: Fo.sheetCard, [
              for (final o in options)
                FoRow(
                  o.$2,
                  leading: const SizedBox.shrink(),
                  trailing: o.$1 == selected ? Icon(LucideIcons.check, size: 20, color: Fo.green) : const SizedBox(width: 20),
                  semanticLabel: o.$1 == selected ? '${o.$2}, selected' : o.$2,
                  onTap: () => Navigator.pop(ctx, o.$1),
                ),
            ]),
          ],
        ),
      );

  List<FoRow> _buildProviderSettings(db.UserProfile? profile) {
    final provider = ref.watch(currentProviderProvider).valueOrNull;
    final user = ref.watch(authStateProvider).valueOrNull;
    if (provider == null || user == null) return const [];

    final isCaddie = profile?.role == 'caddie';
    String currentCourse = 'Not set';
    try {
      final List<dynamic> courses = jsonDecode(provider.coursesJson);
      if (courses.isNotEmpty) currentCourse = courses[0];
    } catch (_) {}

    return [
      FoRow('Home club', tone: FoTone.green, icon: LucideIcons.mapPin, leading: currentCourse == 'Not set' ? null : FoCrest(currentCourse, size: 30, radius: 7), value: currentCourse == 'Not set' ? currentCourse : _short(currentCourse), onTap: () => _showCoursePicker(provider)),
      FoRow(isCaddie ? 'Caddie fee' : 'Hourly rate', tone: FoTone.orange, icon: LucideIcons.banknote, value: 'KES ${provider.price?.toInt() ?? 0}', onTap: isCaddie
          ? () => _showError('Caddie fees are set by the golf club.')
          : () => _showEditProviderFieldDialog('Rate', provider.price?.toString(), (v) => _updateProvider(db.ProvidersCompanion(price: drift.Value(double.tryParse(v)))))),
      FoRow('Experience', tone: FoTone.blue, icon: LucideIcons.calendar, value: '${provider.experience} years', onTap: () => _showEditProviderFieldDialog('Experience', provider.experience.toString(), (v) => _updateProvider(db.ProvidersCompanion(experience: drift.Value(int.tryParse(v) ?? 0))))),
      if (isCaddie)
        FoRow('Personality', tone: FoTone.pink, icon: LucideIcons.smile, value: provider.personalityType ?? 'Not set', onTap: () => _showPersonalityPicker(provider)),
      FoRow('Bio', tone: FoTone.grey, icon: LucideIcons.fileText, onTap: () => _showEditProviderFieldDialog('Bio', provider.bio, (v) => _updateProvider(db.ProvidersCompanion(bio: drift.Value(v))), isLongText: true)),
      FoRow('Certifications', tone: FoTone.violet, icon: LucideIcons.award, value: '${_parseCertificates(provider.certificatesJson).length} total', onTap: () => _showCertificatesManager(provider)),
    ];
  }

  List<Map<String, dynamic>> _parseCertificates(String? json) {
    if (json == null || json.isEmpty) return [];
    try {
      final decoded = jsonDecode(json);
      if (decoded is List) {
        return decoded.map((e) {
          if (e is Map<String, dynamic>) return e;
          if (e is String) return {'name': e, 'imagePath': null};
          return <String, dynamic>{};
        }).where((e) => e.isNotEmpty).toList();
      }
    } catch (e) {
      debugPrint('Error parsing json certificates: $e');
    }
    return [];
  }

  void _showCoursePicker(db.Provider provider) async {
    final courses = await ref.read(databaseProvider).getAllCourses(null);
    if (!mounted) return;
    final c = await _pickOne<db.Course>('Home club', [for (final c in courses) (c, c.name)], note: 'Your rates follow your home club.');
    if (c == null) return;
    final isCaddie = provider.role == 'caddie';
    _updateProvider(db.ProvidersCompanion(
      coursesJson: drift.Value(jsonEncode([c.name])),
      price: isCaddie ? drift.Value(c.caddieFee) : const drift.Value.absent(),
    ));
  }

  void _showPersonalityPicker(db.Provider provider) async {
    const personalities = ['Quiet & Focused', 'Talkative & Fun', 'Strategic', 'Laid-back'];
    final p = await _pickOne<String>('Personality', [for (final p in personalities) (p, p)]);
    if (p != null) _updateProvider(db.ProvidersCompanion(personalityType: drift.Value(p)));
  }

  // --- Logic Methods ---

  void _updateProvider(db.ProvidersCompanion companion) async {
    if (_demoBlocked()) return;
    final database = ref.read(databaseProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    try {
      await (database.update(database.providers)..where((p) => p.userId.equals(user.id))).write(companion);
      final provider = await (database.select(database.providers)..where((p) => p.userId.equals(user.id))).get().then((rows) => rows.firstOrNull);
      if (provider != null) {
        await ref.read(syncServiceProvider).syncProvider(provider);
      }
      ref.invalidate(currentProviderProvider);
      ref.invalidate(userProfileProvider);
    } catch (e) {
      _showError('Error updating professional profile: $e');
    }
  }

  void _updateProfile(db.UserProfilesCompanion companion) async {
    if (_demoBlocked()) return;
    final service = ref.read(profileServiceProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    if (user != null) {
      await service.updateProfile(user.id, companion);
      ref.invalidate(userProfileProvider);
    }
  }

  // --- Dialogs ---

  Future<void> _showEditNameDialog(BuildContext context, String? currentName) async {
    final v = await _askText('Your name', initial: currentName, hint: 'Name');
    if (v != null && v.trim().isNotEmpty) _updateProfile(db.UserProfilesCompanion(name: drift.Value(v.trim())));
  }

  Future<void> _showEditEmailDialog(BuildContext context, String currentEmail) async {
    if (_demoBlocked()) return;
    final v = (await _askText('Email', initial: currentEmail, keyboard: TextInputType.emailAddress, note: 'We\'ll send a link to the new address to confirm it.'))?.trim();
    if (v == null || v.isEmpty || v == currentEmail) return;
    setState(() => _isProcessing = true);
    try {
      await ref.read(supabaseAuthServiceProvider).updateEmail(v);
      _updateProfile(db.UserProfilesCompanion(email: drift.Value(v)));
      _showSuccess('Check your inbox to confirm the new email.');
    } catch (e) {
      _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _showChangePasswordDialog(BuildContext context) async {
    if (_demoBlocked()) return;
    final v = (await _askText('New password', obscure: true, note: 'At least 6 characters.'))?.trim();
    if (v == null) return;
    if (v.length < 6) {
      _showError('Password must be at least 6 characters.');
      return;
    }
    setState(() => _isProcessing = true);
    try {
      await ref.read(supabaseAuthServiceProvider).updatePassword(v);
      _showSuccess('Password updated');
    } catch (e) {
      _showError(e.toString());
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _showDeleteConfirmation(BuildContext context) async {
    if (_demoBlocked()) return;
    final ok = await _confirm('Delete your account?', 'You lose every round, stat, caddie booking and achievement. This can\'t be undone.', 'Delete', danger: true);
    if (ok) _handleDeleteAccount();
  }

  Future<void> _handleDeleteAccount() async {
    setState(() => _isProcessing = true);
    
    try {
      final user = ref.read(authStateProvider).valueOrNull;
      if (user == null) return;
      final uid = user.id;
      
      // 2. Wipe Local DB (Dependency order)
      final database = ref.read(databaseProvider);
      
      // Delete hole scores for user rounds
      final userRounds = await (database.select(database.rounds)..where((r) => r.userId.equals(uid))).get();
      final userRoundIds = userRounds.map((r) => r.id).toList();
      if (userRoundIds.isNotEmpty) {
        await (database.delete(database.holeScores)..where((h) => h.roundId.isIn(userRoundIds))).go();
      }
      
      // Delete practice shots for user sessions
      final userSessions = await (database.select(database.practiceSessions)..where((s) => s.userId.equals(uid))).get();
      final userSessionIds = userSessions.map((s) => s.id).toList();
      if (userSessionIds.isNotEmpty) {
        await (database.delete(database.practiceShots)..where((s) => s.sessionId.isIn(userSessionIds))).go();
      }

      // Delete drill steps for user drills
      final userDrills = await (database.select(database.drills)..where((d) => d.userId.equals(uid))).get();
      final userDrillIds = userDrills.map((d) => d.id).toList();
      if (userDrillIds.isNotEmpty) {
        await (database.delete(database.drillSteps)..where((s) => s.drillId.isIn(userDrillIds))).go();
      }

      // Now delete the main tables
      await (database.delete(database.rounds)..where((r) => r.userId.equals(uid))).go();
      await (database.delete(database.practiceSessions)..where((s) => s.userId.equals(uid))).go();
      await (database.delete(database.clubs)..where((c) => c.userId.equals(uid))).go();
      await (database.delete(database.friends)..where((f) => f.userId.equals(uid) | f.friendId.equals(uid))).go();
      await (database.delete(database.drills)..where((d) => d.userId.equals(uid))).go();
      await (database.delete(database.providers)..where((p) => p.userId.equals(uid))).go();
      await (database.delete(database.interactions)..where((i) => i.playerId.equals(uid) | i.providerId.equals(uid))).go();
      await (database.delete(database.reviews)..where((r) => r.playerId.equals(uid) | r.providerId.equals(uid))).go();
      await (database.delete(database.bookings)..where((b) => b.playerId.equals(uid) | b.providerId.equals(uid))).go();
      await (database.delete(database.messages)..where((m) => m.senderId.equals(uid) | m.receiverId.equals(uid))).go();
      await (database.delete(database.inquiries)..where((i) => i.playerId.equals(uid) | i.providerId.equals(uid))).go();
      await (database.delete(database.groupRoundParticipants)..where((p) => p.userId.equals(uid))).go();
      await (database.delete(database.groupRounds)..where((g) => g.captainId.equals(uid))).go();
      await (database.delete(database.userProfiles)..where((u) => u.uid.equals(uid))).go();

      // 3. Delete Auth Account
      final authService = ref.read(supabaseAuthServiceProvider);
      await authService.deleteAccount();
      
      // Force immediate auth state update
      ref.invalidate(authStateProvider);
      ref.invalidate(userProfileProvider);
      
      if (mounted) context.go('/auth');
    } catch (e) {
      _showError('Deletion failed: $e. You may need to re-authenticate first.');
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _showLogoutConfirmation(BuildContext context) async {
    final ok = await _confirm('Log out?', 'Your rounds stay saved to your account.', 'Log out', danger: true);
    if (!ok) return;
    await ref.read(supabaseAuthServiceProvider).signOut();
    if (mounted) this.context.go('/auth');
  }

  void _showCertificatesManager(db.Provider provider) {
    showObSheet(
      context,
      (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final certs = _parseCertificates(ref.read(currentProviderProvider).valueOrNull?.certificatesJson ?? provider.certificatesJson);
        return ObSheet(
          title: 'Certifications',
          subtitle: 'Players see these on your profile.',
          height: MediaQuery.of(context).size.height * .7,
          child: Column(children: [
            Expanded(
              child: certs.isEmpty
                  ? Center(child: Text('Nothing added yet.', style: Ob.body(14, color: Ob.creamA(.6))))
                  : ListView(children: [
                      for (final (i, cert) in certs.indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ObCard(
                            padding: const EdgeInsets.all(12),
                            child: Row(children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 52,
                                  height: 52,
                                  child: _certImage(cert['imagePath'] as String?),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: Text('${cert['name'] ?? 'Certification'}', style: Ob.body(15, weight: FontWeight.w700))),
                              IconButton(
                                tooltip: 'Remove',
                                icon: const Icon(LucideIcons.trash2, color: Ob.warn, size: 18),
                                onPressed: () {
                                  final next = List<Map<String, dynamic>>.from(certs)..removeAt(i);
                                  _updateProvider(db.ProvidersCompanion(certificatesJson: drift.Value(jsonEncode(next))));
                                  Future.delayed(const Duration(milliseconds: 400), () => setSheet(() {}));
                                },
                              ),
                            ]),
                          ),
                        ),
                    ]),
            ),
            const SizedBox(height: 12),
            ObButton(
              onPressed: () {
                Navigator.pop(ctx);
                _showAddCertificateDialog(provider);
              },
              child: Text('Add a certification', style: Ob.label(15, weight: FontWeight.w800)),
            ),
          ]),
        );
      }),
    );
  }

  Widget _certImage(String? path) {
    final fallback = Container(color: Ob.creamA(.06), child: Icon(LucideIcons.award, color: Ob.creamA(.4)));
    if (path == null) return fallback;
    return path.startsWith('http')
        ? Image.network(path, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback)
        : Image.file(File(path), fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback);
  }

  void _showAddCertificateDialog(db.Provider provider) {
    File? picked;
    showObSheet(
      context,
      (ctx) => SheetTextController(
        builder: (ctx, controller) => StatefulBuilder(
        builder: (ctx, setSheet) => ObSheet(
          title: 'Add a certification',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: controller,
              autofocus: true,
              cursorColor: Ob.lime,
              style: Ob.body(15, weight: FontWeight.w700),
              decoration: obInput('Name', hint: 'PGA Kenya Level 2'),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () async {
                final image = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 70);
                if (image != null) setSheet(() => picked = File(image.path));
              },
              child: Container(
                height: 110,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(18), border: Border.all(color: Ob.creamA(.12))),
                child: picked == null
                    ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(LucideIcons.image, color: Ob.creamA(.5)),
                        const SizedBox(height: 6),
                        Text('Add a photo of it', style: Ob.body(13, color: Ob.creamA(.6))),
                      ])
                    : Image.file(picked!, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 16),
            ObButton(
              onPressed: () {
                if (controller.text.trim().isNotEmpty) {
                  final certs = _parseCertificates(provider.certificatesJson)..add({'name': controller.text.trim(), 'imagePath': picked?.path});
                  _updateProvider(db.ProvidersCompanion(certificatesJson: drift.Value(jsonEncode(certs))));
                }
                Navigator.pop(ctx);
              },
              child: Text('Add', style: Ob.label(15, weight: FontWeight.w800)),
            ),
          ]),
        ),
      ),
      ),
    );
  }

  Future<void> _showEditProviderFieldDialog(String label, String? currentValue, Function(String) onSave, {bool isLongText = false}) async {
    final v = await _askText(label, initial: currentValue, long: isLongText, keyboard: isLongText ? null : TextInputType.number);
    if (v != null) onSave(v);
  }

  void _showDataUsageInfo(BuildContext context, bool isCaddie) {
    _sheet<void>(
      (ctx) => FoSheet(
        title: 'How we use your data',
        footer: FoPill(label: 'Got it', background: Fo.fill, foreground: Ob.cream, onTap: () => Navigator.pop(ctx)),
        children: [
          Text(
            isCaddie
                ? 'We use your details to manage bookings, track earnings and show your profile to golfers looking for a caddie.'
                : 'We use your data to sync your rounds, work out your handicap and share practice notes with your coach. It’s stored securely and never sold.',
            style: Fo.t(17, height: 24 / 17),
          ),
        ],
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    TopNotification.showError(context, message);
  }

  void _showSuccess(String message) {
    if (!mounted) return;
    TopNotification.showSuccess(context, message);
  }

  Future<void> _launchWhatsApp() async {
    final url = Uri.parse('https://wa.me/254115706542');
    if (await canLaunchUrl(url)) { await launchUrl(url, mode: LaunchMode.externalApplication); }
  }

  Future<void> _launchEmail() async {
    const address = 'evoqcreativetech@gmail.com';
    final url = Uri(scheme: 'mailto', path: address, query: 'subject=${Uri.encodeComponent('Report a problem - ScoreCaddie')}');
    // No email app: hand over the address instead of doing nothing.
    final opened = await launchUrl(url).catchError((_) => false);
    if (!opened && mounted) {
      await Clipboard.setData(const ClipboardData(text: address));
      if (mounted) TopNotification.showError(context, 'No email app found. Address copied: $address');
    }
  }
}
