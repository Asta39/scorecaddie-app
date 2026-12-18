import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import '../../core/providers/club_feed_provider.dart';
import '../../core/reciprocal/reciprocal_display.dart';
import '../../core/reciprocal/reciprocal_models.dart';
import '../../core/reciprocal/reciprocal_repository.dart' show DemoReciprocalRepository;
import '../../providers/auth_providers.dart';
import '../../providers/booking_providers.dart';
import '../../providers/reciprocal_providers.dart';
import '../../providers/social_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

/// One tee time on one day, as the club's tee sheet has it.
class _Slot {
  const _Slot(this.time, this.open, this.blocked, this.reason);
  final String time; // "07:20"
  final int open; // places left
  final bool blocked;
  final String? reason;
  bool get full => blocked || open <= 0;
}

/// Book a tee time in four steps: club, day and time, players, review. At a
/// partner club the review shows the reciprocal rate, and booking issues the
/// reciprocal pass with the tee time.
class CasualBookingScreen extends ConsumerStatefulWidget {
  const CasualBookingScreen({super.key, this.courseName});

  /// Starts on this club (by name), e.g. from a partner on the Club page.
  final String? courseName;

  @override
  ConsumerState<CasualBookingScreen> createState() => _CasualBookingScreenState();
}

class _CasualBookingScreenState extends ConsumerState<CasualBookingScreen> {
  static const _onAccent = ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02));
  static const _maxGuests = 3;

  final supabase = Supabase.instance.client;

  int _step = 0;
  String? _courseId;
  DateTime? _date;
  String? _time;
  final List<Map<String, dynamic>> _guests = []; // {id, name, avatarUrl, type: app_user|guest}
  bool _remind = true;
  bool _booking = false;

  /// 18 or 9; only partners with a 9-hole reciprocal rate offer the choice.
  int _holes = 18;

  /// At a partner, whether the golfer chose the visitor rate over a reciprocal
  /// visit (to keep the visit for later, say).
  bool _asVisitor = false;

  List<Map<String, dynamic>> _courses = [];
  bool _loadingCourses = true;

  /// Tee sheets already asked for, by course and day, and the ones already in.
  final Map<String, Future<List<_Slot>>> _sheets = {};
  final Map<String, List<_Slot>> _loaded = {};

  // Step 3: search for someone else.
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  List<Map<String, dynamic>> _found = [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loadCourses();
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ── Data ────────────────────────────────────────────────────────────────

  Future<void> _loadCourses() async {
    try {
      final res = await supabase.from('Course').select('id, name, location, par18').order('name', ascending: true);
      final byName = <String, Map<String, dynamic>>{};
      for (final c in List<Map<String, dynamic>>.from(res)) {
        byName.putIfAbsent(c['name'].toString(), () => c);
      }
      if (!mounted) return;
      setState(() {
        _courses = byName.values.toList();
        _loadingCourses = false;
        final asked = widget.courseName == null ? null : _norm(widget.courseName!);
        _courseId ??= _courses.where((c) => asked != null && _norm(c['name'].toString()) == asked).firstOrNull?['id']?.toString() ?? _home?['id']?.toString();
      });
    } catch (e) {
      debugPrint('Booking: courses: $e');
      if (mounted) setState(() => _loadingCourses = false);
    }
  }

  static String _norm(String n) => n.toLowerCase().replaceAll(RegExp(r'\b(golf|country|club|and|&)\b'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// The golfer's home club among the bookable courses, if it's one of them.
  Map<String, dynamic>? get _home {
    final name = ref.read(homeClubNameProvider);
    if (name == null || name.isEmpty) return null;
    final n = _norm(name);
    return _courses.where((c) => _norm(c['name'].toString()) == n).firstOrNull;
  }

  Map<String, dynamic>? get _course => _courses.where((c) => c['id'].toString() == _courseId).firstOrNull;

  /// The home club's partner that plays this course, if it is one.
  ReciprocalPartner? _partnerFor(Map<String, dynamic>? c) =>
      c == null ? null : ref.watch(reciprocalPartnerForCourseProvider((courseId: c['id']?.toString(), courseName: c['name'].toString())));

  ReciprocalPartner? get _partner => _partnerFor(_course);

  /// Whether the partner turns reciprocal visitors away on this day. The day
  /// can still be booked at the visitor rate.
  bool _blocked(DateTime d) => _partner?.terms != null && ReciprocalText.isBlocked(d, _partner!.terms!.blockedWeekdays);

  /// Whether the player can use the reciprocal rate on the chosen day; null
  /// for courses that aren't partners, or while it's being checked.
  ReciprocalEligibility? get _eligibility {
    final p = _partner;
    if (p == null || _date == null) return null;
    return ref.watch(reciprocalEligibilityProvider((hostClubId: p.clubId!, day: _date!, holes: _holes))).valueOrNull;
  }

  static String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// A course's tee sheet for a day; times already gone today are left out.
  Future<List<_Slot>> _sheet(String courseId, DateTime day) {
    final key = '$courseId|${_ymd(day)}';
    return _sheets[key] ??= _fetchSheet(courseId, day).then((slots) => _loaded[key] = slots).catchError((Object e) {
      _sheets.remove(key); // let a retry ask again
      throw e;
    });
  }

  /// A tee sheet that's already in, so a page can draw it straight away.
  List<_Slot>? _peek(String courseId, DateTime day) => _loaded['$courseId|${_ymd(day)}'];

  Future<List<_Slot>> _fetchSheet(String courseId, DateTime day) async {
    {
      final res = await supabase.rpc('get_available_tee_times', params: {'p_course_id': courseId, 'p_date': _ymd(day)});
      final now = DateTime.now();
      final today = DateUtils.isSameDay(day, now);
      final slots = <_Slot>[];
      for (final row in List<Map<String, dynamic>>.from(res as List)) {
        final t = row['time_slot'].toString().substring(0, 5);
        if (today) {
          final p = t.split(':');
          if (DateTime(day.year, day.month, day.day, int.parse(p[0]), int.parse(p[1])).isBefore(now)) continue;
        }
        slots.add(_Slot(t, (row['remaining_capacity'] as num?)?.toInt() ?? 0, row['is_blocked'] == true, row['block_reason']?.toString()));
      }
      slots.sort((a, b) => a.time.compareTo(b.time));
      return slots;
    }
  }

  static DateTime get _today => DateUtils.dateOnly(DateTime.now());
  static DateTime get _saturday => _today.add(Duration(days: (DateTime.saturday - _today.weekday) % 7));

  static String _dayShort(DateTime d) => DateUtils.isSameDay(d, _today) ? 'Today' : DateFormat('EEE').format(d);

  // ── Flow ────────────────────────────────────────────────────────────────

  void _back() {
    if (_step > 0) {
      setState(() => _step--);
    } else {
      context.pop();
    }
  }

  void _goTo(int step) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _step = step);
  }

  bool get _canContinue => switch (_step) {
        0 => _courseId != null,
        1 => _date != null && _time != null,
        _ => true,
      };

  /// Today, or the first day after it with a time still open.
  Future<DateTime> _firstOpenDay(String courseId) async {
    for (var i = 0; i < 14; i++) {
      final d = _today.add(Duration(days: i));
      if (_courseId == courseId && _blocked(d)) continue;
      final slots = await _sheet(courseId, d).catchError((_) => <_Slot>[]);
      if (slots.any((s) => !s.full)) return d;
    }
    return _today;
  }

  Future<void> _next() async {
    if (_step < 3) {
      if (_step == 0 && _date == null) _date = await _firstOpenDay(_courseId!);
      if (!mounted) return;
      _goTo(_step + 1);
    } else {
      await _book();
    }
  }

  Future<void> _book() async {
    final course = _course;
    if (course == null || _date == null || _time == null) return;
    setState(() => _booking = true);
    final when = '${DateFormat('EEE d MMM').format(_date!)} at $_time';
    // Read before the await: the page may be gone by the time the pass is made.
    final partner = _partner;
    final usePass = partner != null && issuesReciprocalPass(_eligibility, asVisitor: _asVisitor);
    String? bookingId;
    try {
      final user = ref.read(authStateProvider).valueOrNull;
      if (user == null) throw Exception('Not signed in');

      if (AppConfig.demoMode) {
        // Demo bookings stay on this phone.
        final me = ref.read(userProfileProvider).valueOrNull;
        final booking = CasualTeeTimeBooking(
          id: 'demo-${DateTime.now().microsecondsSinceEpoch}',
          courseId: course['id'].toString(),
          courseName: course['name'].toString(),
          bookingDate: _date!,
          teeTime: '$_time:00',
          status: 'CONFIRMED',
          paymentStatus: 'PENDING',
          players: [
            TeeTimePlayer(name: me?.name ?? 'You', userId: user.id, avatarUrl: me?.avatarUrl, isYou: true),
            for (final g in _guests) TeeTimePlayer(name: g['name'].toString(), userId: g['id']?.toString(), avatarUrl: g['avatarUrl']?.toString(), isGuest: g['type'] == 'guest'),
          ],
        );
        ref.read(demoTeeTimesProvider.notifier).state = [...ref.read(demoTeeTimesProvider), booking];
        bookingId = booking.id;
      } else {
        final res = await supabase.from('casual_tee_time_bookings').insert({
          'course_id': course['id'],
          'booking_date': _ymd(_date!),
          'tee_time': '$_time:00',
          'player_id': user.id,
          'status': 'CONFIRMED',
          'payment_status': 'PENDING',
        }).select().single();
        bookingId = res['id'].toString();
        await supabase.from('casual_tee_time_players').insert({
          'booking_id': bookingId,
          'user_id': user.id,
          'custom_name': null,
          'is_guest': false,
          'notify': _remind,
        });
        for (final g in _guests) {
          await supabase.from('casual_tee_time_players').insert({
            'booking_id': bookingId,
            'user_id': g['id'],
            'custom_name': g['id'] == null ? g['name'] : null,
            'is_guest': g['id'] == null,
          });
        }
        ref.invalidate(casualTeeTimeBookingsProvider);
      }
      if (!mounted) return;
      if (usePass) {
        final message = await _issuePass(partner, bookingId, when);
        if (!mounted) return;
        message.$1 ? TopNotification.showSuccess(context, message.$2) : TopNotification.showError(context, message.$2);
      } else {
        TopNotification.showSuccess(context, 'You’re booked: $when');
      }
      context.pushReplacement('/tee-times');
    } catch (e) {
      debugPrint('Booking error: $e');
      if (mounted) TopNotification.showError(context, 'Couldn’t book $when. Try another time.');
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  /// Issues the reciprocal pass for a booking just made. The booking stands
  /// either way; returns whether it worked and what to tell the golfer.
  Future<(bool, String)> _issuePass(ReciprocalPartner partner, String? bookingId, String when) async {
    final repo = ref.read(reciprocalRepositoryProvider);
    try {
      final pass = repo is DemoReciprocalRepository
          ? await repo.requestPass(partner.clubId!, _date!, holes: _holes, bookingId: bookingId, teeTime: _time)
          : await repo.requestPass(partner.clubId!, _date!, holes: _holes, bookingId: bookingId);
      refreshReciprocal(ref.invalidate);
      return pass.isApproved
          ? (true, 'You’re booked: $when. Your reciprocal pass is ready.')
          : (true, 'You’re booked: $when. ${pass.homeClubName ?? 'Your club'} approves your pass next.');
    } on ReciprocalException catch (e) {
      return (false, 'You’re booked: $when, but no reciprocal pass. ${ReciprocalText.reason(e.code, host: partner.name, blockedWeekdays: partner.terms?.blockedWeekdays ?? const [], advanceDays: partner.terms?.advanceDays)}');
    } catch (e) {
      debugPrint('Reciprocal pass: $e');
      return (false, 'You’re booked: $when, but the reciprocal pass didn’t go through. Visitor rates apply.');
    }
  }

  // ── Page ────────────────────────────────────────────────────────────────

  static const _titles = ['Where are you playing?', 'When do you want to play?', 'Who’s playing?', 'Look right?'];

  @override
  Widget build(BuildContext context) {
    ref.watch(homeClubNameProvider); // memberships can arrive after the clubs
    if (_courseId == null && !_loadingCourses) _courseId = _home?['id']?.toString();
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final label = switch (_step) { 3 => _booking ? 'Booking…' : 'Book it', 2 => 'Review booking', _ => 'Continue' };
    final enabled = _canContinue && !_booking;

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: Ob.overlay,
        child: Scaffold(
          backgroundColor: Ob.bg,
          body: DefaultTextStyle(
            style: Ob.textBase,
            child: Column(children: [
              Expanded(
                child: Stack(children: [
                  SafeArea(
                    bottom: false,
                    child: ListView(
                      key: ValueKey(_step),
                      padding: const EdgeInsets.fromLTRB(16, kFoTopBarSpace + 6, 16, 24),
                      children: [
                        _header(),
                        const SizedBox(height: 28),
                        ...switch (_step) { 0 => _clubStep(), 1 => _timeStep(), 2 => _playersStep(), _ => _reviewStep() },
                      ],
                    ),
                  ),
                  FoTopBar(onBack: _back, middle: _stepBar()),
                ]),
              ),
              Container(
                color: Ob.bg,
                padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset > 0 ? bottomInset : 20),
                child: Opacity(
                  opacity: enabled ? 1 : .4,
                  child: FoPill(label: label, background: Fo.green, foreground: _onAccent, onTap: enabled ? _next : null),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// How far through the four steps, centred in the top bar.
  Widget _stepBar() {
    return Semantics(
      label: 'Step ${_step + 1} of 4',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          width: 132,
          height: 4,
          child: Stack(children: [
            Positioned.fill(child: ColoredBox(color: Fo.fill)),
            AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              widthFactor: (_step + 1) / 4,
              heightFactor: 1,
              child: DecoratedBox(decoration: BoxDecoration(color: Fo.green, borderRadius: BorderRadius.circular(2))),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _header() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Book a tee time · ${_step + 1} of 4', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green, height: 20 / 15)),
          const SizedBox(height: 2),
          Semantics(header: true, child: Text(_titles[_step], style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
          if (_step == 2) ...[
            const SizedBox(height: 4),
            Text('Add up to $_maxGuests more to your group.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ],
        ]),
      ),
    ]);
  }

  // ── 1. Club ─────────────────────────────────────────────────────────────

  List<Widget> _clubStep() {
    if (_loadingCourses) return const [Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))];
    if (_courses.isEmpty) {
      return [_note('Couldn’t load the clubs. Check your connection and try again.', action: 'Try again', onAction: () {
        setState(() => _loadingCourses = true);
        _loadCourses();
      })];
    }
    final home = _home;
    final partners = _courses.where((c) => c != home && _partnerFor(c) != null).toList();
    final others = _courses.where((c) => c != home && !partners.contains(c)).toList();
    Widget row(Map<String, dynamic> c, {required bool first, required bool last}) => _ClubRow(
          course: c,
          first: first,
          last: last,
          selected: _courseId == c['id'].toString(),
          saturday: _saturday,
          sheet: _sheet,
          peek: _peek,
          partnerLine: ref.watch(reciprocalCourseLineProvider((courseId: c['id']?.toString(), courseName: c['name'].toString()))),
          onTap: () async {
            final id = c['id'].toString();
            setState(() {
              if (_courseId != id) {
                _time = null;
                _holes = 18;
                _asVisitor = false;
                // A day picked for another club may be closed to visitors here.
                if (_date != null && _partnerFor(c)?.terms != null && ReciprocalText.isBlocked(_date!, _partnerFor(c)!.terms!.blockedWeekdays)) _date = null;
              }
              _courseId = id;
            });
            _date ??= await _firstOpenDay(id);
            if (mounted) _goTo(1);
          },
        );
    return [
      if (home != null) ...[
        _h2('Your home club'),
        _HomeClubCard(
          course: home,
          selected: _courseId == home['id'].toString(),
          saturday: _saturday,
          sheet: _sheet,
          peek: _peek,
          onSelect: () => setState(() => _courseId = home['id'].toString()),
          onPick: (day, time) {
            setState(() {
              _courseId = home['id'].toString();
              _date = day;
              _time = time;
            });
            _goTo(2);
          },
        ),
        const SizedBox(height: 28),
      ],
      if (partners.isNotEmpty) ...[
        _h2('Partner clubs', sub: 'Reciprocal rates for ${ref.watch(homeClubNameProvider) ?? 'your club’s'} members.'),
        for (var i = 0; i < partners.length; i++) row(partners[i], first: i == 0, last: i == partners.length - 1),
        const SizedBox(height: 28),
      ],
      _h2(home == null && partners.isEmpty ? 'Clubs' : 'Other clubs'),
      for (var i = 0; i < others.length; i++) row(others[i], first: i == 0, last: i == others.length - 1),
    ];
  }

  // ── 2. Day and time ─────────────────────────────────────────────────────

  List<Widget> _timeStep() {
    final days = [for (var i = 0; i < 14; i++) _today.add(Duration(days: i))];
    final date = _date ?? _today;
    final partner = _partner;
    final terms = partner?.terms;
    return [
      if (partner != null && terms != null) ...[
        _partnerBanner(partner, terms),
        const SizedBox(height: 20),
      ],
      LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 4 * 8) / 5; // five days across, more to the right
        return SizedBox(
          height: 70,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: days.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final d = days[i];
              final on = DateUtils.isSameDay(d, date);
              // No reciprocal visitors that day: marked, still bookable at the visitor rate.
              final closed = _blocked(d);
              final fill = on ? Fo.green : (closed ? Fo.fill : Ob.cardFill);
              return Semantics(
                button: true,
                selected: on,
                label: '${DateFormat('EEEE d MMMM').format(d)}${closed ? ', visitor rate only' : ''}',
                excludeSemantics: true,
                child: FoPress(
                  onTap: () => setState(() {
                    if (!DateUtils.isSameDay(_date, d)) _time = null;
                    _date = d;
                  }),
                  child: Container(
                    width: w,
                    decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(16)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(_dayShort(d), style: Fo.t(13, weight: FontWeight.w600, color: on ? _onAccent : Fo.sec, height: 16 / 13)),
                      const SizedBox(height: 2),
                      Text('${d.day}', style: Fo.t(22, weight: FontWeight.w700, color: on ? _onAccent : (closed ? Fo.sec : null), height: 26 / 22)),
                    ]),
                  ),
                ),
              );
            },
          ),
        );
      }),
      const SizedBox(height: 28),
      if (_blocked(date)) ...[
        _note(ReciprocalText.visitorOnlyDay(partner!.name, terms!.blockedWeekdays)),
        const SizedBox(height: 20),
      ],
      FutureBuilder<List<_Slot>>(
        future: _sheet(_courseId!, date),
        builder: (context, snap) {
          final heading = DateFormat('EEE d MMM').format(date);
          final cached = _peek(_courseId!, date); // drawn at once when it's already in
          if (cached == null && snap.connectionState != ConnectionState.done) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _h2(heading),
              const Padding(padding: EdgeInsets.all(30), child: Center(child: CupertinoActivityIndicator())),
            ]);
          }
          if (cached == null && snap.hasError) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _h2(heading),
              _note('Couldn’t load the times. Check your connection and try again.', action: 'Try again', onAction: () => setState(() {})),
            ]);
          }
          final slots = cached ?? snap.data!;
          final open = slots.where((s) => !s.full).length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Expanded(child: Semantics(header: true, child: Text(heading, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
                if (slots.isNotEmpty) Text('$open of ${slots.length} open', style: Fo.t(15, color: Fo.sec)),
              ]),
            ),
            if (slots.isEmpty)
              _note(DateUtils.isSameDay(date, _today) ? 'No more tee times today. Try another day.' : 'No tee times that day. Try another.')
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisExtent: 58, crossAxisSpacing: 8, mainAxisSpacing: 8),
                itemCount: slots.length,
                itemBuilder: (_, i) => _slotTile(slots[i]),
              ),
          ]);
        },
      ),
    ];
  }

  Widget _slotTile(_Slot s) {
    final on = !s.full && _time == s.time;
    final sub = s.full ? (s.blocked ? (s.reason?.isNotEmpty == true ? s.reason! : 'Closed') : 'Full') : '${s.open} ${s.open == 1 ? 'spot' : 'spots'}';
    return Semantics(
      button: !s.full,
      selected: on,
      label: '${s.time}, $sub',
      excludeSemantics: true,
      child: FoPress(
        onTap: s.full ? null : () => setState(() => _time = s.time),
        child: Container(
          decoration: BoxDecoration(color: on ? Fo.green : (s.full ? Fo.fill : Ob.cardFill), borderRadius: BorderRadius.circular(14)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(s.time, style: Fo.t(17, weight: FontWeight.w600, color: on ? _onAccent : (s.full ? Fo.sec : null), height: 22 / 17)),
            const SizedBox(height: 1),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(12, color: on ? _onAccent : Fo.sec, height: 16 / 12)),
          ]),
        ),
      ),
    );
  }

  /// The reciprocal terms at a partner, above its tee sheet.
  Widget _partnerBanner(ReciprocalPartner p, ReciprocalTerms t) {
    final e = _eligibility;
    final line = [
      'Reciprocal ${ReciprocalText.kes(t.fee18)}',
      if (e != null) ?ReciprocalText.visitsLeft(e) else ?ReciprocalText.cap(t),
    ].join(' · ');
    final closed = t.blockedWeekdays.isEmpty ? null : 'No reciprocal visitors on ${ReciprocalText.weekdays(t.blockedWeekdays)}';
    final refused = e != null && !e.eligible && !ReciprocalReason.dayOnly.contains(e.reason);
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: refused ? Fo.fill : Fo.tint, borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1), child: Icon(LucideIcons.ticket, size: 20, color: refused ? Fo.sec : Fo.green)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(refused ? 'Visitor rates apply' : line, style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15)),
              Text(
                refused
                    ? ReciprocalText.reason(e.reason, host: p.name, home: e.homeClubName)
                    : [
                        'Partner of ${e?.homeClubName ?? ref.watch(homeClubNameProvider) ?? 'your club'}',
                        ?closed,
                      ].join(' · '),
                style: Fo.t(13, color: Fo.sec, height: 18 / 13),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  // ── 3. Players ──────────────────────────────────────────────────────────

  bool get _full => _guests.length >= _maxGuests;

  void _add(Map<String, dynamic> g) {
    if (_full || (g['id'] != null && _guests.any((x) => x['id'] == g['id']))) return;
    HapticFeedback.selectionClick();
    setState(() {
      _guests.add(g);
      _found = [];
      _search.clear();
    });
  }

  void _remove(Map<String, dynamic> g) => setState(() => _guests.remove(g));

  Future<void> _find(String q) async {
    final term = q.trim().replaceFirst(RegExp(r'^@'), '');
    if (term.length < 2) {
      setState(() => _found = []);
      return;
    }
    setState(() => _searching = true);
    try {
      final res = await supabase.from('User').select('id, name, avatarUrl').eq('role', 'PLAYER').ilike('name', '%$term%').limit(6);
      final me = supabase.auth.currentUser?.id;
      if (mounted && _search.text.trim().replaceFirst(RegExp(r'^@'), '') == term) {
        setState(() => _found = List<Map<String, dynamic>>.from(res).where((u) => u['id'] != me && !_guests.any((g) => g['id'] == u['id'])).toList());
      }
    } catch (e) {
      debugPrint('Player search: $e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  List<Widget> _playersStep() {
    final me = ref.watch(userProfileProvider).valueOrNull;
    final friends = [...(ref.watch(friendsProvider).valueOrNull ?? const [])]..sort((a, b) => (a.friendName ?? '').toLowerCase().compareTo((b.friendName ?? '').toLowerCase()));
    final term = _search.text.trim().replaceFirst(RegExp(r'^@'), '');

    Widget member({required String name, String? avatar, required String label, Color? labelColor, Map<String, dynamic>? removable}) => Column(children: [
          Stack(clipBehavior: Clip.none, children: [
            _Avatar(name: name, url: avatar, size: 56),
            if (removable != null)
              Positioned(
                top: -4,
                right: -6,
                child: Semantics(
                  button: true,
                  label: 'Remove $name',
                  excludeSemantics: true,
                  child: FoPress(
                    onTap: () => _remove(removable),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(color: Fo.chev, shape: BoxShape.circle, border: Border.all(color: Ob.cardFill, width: 2)),
                      child: Icon(LucideIcons.x, size: 12, color: Ob.cardFill),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 6),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Fo.t(13, weight: FontWeight.w600, color: labelColor, height: 16 / 13)),
        ]);

    Widget open() => Semantics(
          button: true,
          label: 'Open place. Search for someone to add.',
          excludeSemantics: true,
          child: FoPress(
            onTap: () => _searchFocus.requestFocus(),
            child: Column(children: [
              SizedBox(width: 56, height: 56, child: CustomPaint(painter: _DashedCircle(Fo.chev), child: Icon(LucideIcons.plus, size: 20, color: Fo.sec))),
              const SizedBox(height: 6),
              Text('Open', style: Fo.t(13, weight: FontWeight.w600, color: Fo.sec, height: 16 / 13)),
            ]),
          ),
        );

    return [
      Semantics(
        label: 'Your group, ${_guests.length + 1} of ${_maxGuests + 1} places filled',
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
          decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: member(name: me?.name ?? 'You', avatar: me?.avatarUrl, label: 'You')),
            for (final g in _guests) Expanded(child: member(name: g['name'].toString(), avatar: g['avatarUrl']?.toString(), label: g['name'].toString().split(' ').first, removable: g)),
            for (var i = _guests.length; i < _maxGuests; i++) Expanded(child: open()),
          ]),
        ),
      ),
      if (friends.isNotEmpty) ...[
        const SizedBox(height: 28),
        _h2('Add your friends', sub: 'Friends you’ve added on ScoreCaddie.'),
        _card(Column(children: [
          for (var i = 0; i < friends.length; i++)
            Builder(builder: (_) {
              final f = friends[i];
              final name = f.friendName ?? 'Golfer';
              final added = _guests.where((g) => g['id'] == f.friendId).firstOrNull;
              return _personRow(
                name: name,
                avatar: f.friendAvatar,
                last: i == friends.length - 1,
                trailing: added != null
                    ? _addedButton(name, () => _remove(added))
                    : _addButton(name, _full ? null : () => _add({'id': f.friendId, 'name': name, 'avatarUrl': f.friendAvatar, 'type': 'app_user'})),
              );
            }),
        ])),
      ],
      const SizedBox(height: 28),
      _h2('Someone else?', sub: _full ? 'Your group is full. Remove someone to add another.' : 'Find any ScoreCaddie golfer by username.'),
      Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(LucideIcons.search, size: 18, color: Fo.sec),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _search,
              focusNode: _searchFocus,
              enabled: !_full,
              onChanged: (q) {
                setState(() {});
                _find(q);
              },
              cursorColor: Fo.green,
              style: Fo.t(17, height: 22 / 17),
              textInputAction: TextInputAction.search,
              autocorrect: false,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Search @username',
                hintStyle: Fo.t(17, color: Fo.sec, height: 22 / 17),
              ),
            ),
          ),
          if (_searching) const CupertinoActivityIndicator(radius: 8),
        ]),
      ),
      if (!_full && term.length >= 2 && (_found.isNotEmpty || !_searching)) ...[
        const SizedBox(height: 10),
        _card(Column(children: [
          for (final u in _found)
            _personRow(
              name: u['name']?.toString() ?? 'Golfer',
              avatar: u['avatarUrl']?.toString(),
              sub: 'On ScoreCaddie',
              last: false,
              trailing: _addButton(u['name']?.toString() ?? 'Golfer', () => _add({'id': u['id'], 'name': u['name'] ?? 'Golfer', 'avatarUrl': u['avatarUrl'], 'type': 'app_user'})),
            ),
          _personRow(
            name: term,
            sub: 'Not on ScoreCaddie? Add them as a guest.',
            last: true,
            trailing: _addButton('$term as a guest', () => _add({'id': null, 'name': term, 'type': 'guest'})),
          ),
        ])),
      ],
      const SizedBox(height: 28),
      _card(Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Remind me 30 minutes before', style: Fo.t(17, height: 22 / 17)),
              const SizedBox(height: 1),
              Text('A notification before you tee off', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ]),
          ),
          CupertinoSwitch(value: _remind, activeTrackColor: Fo.green, onChanged: (v) => setState(() => _remind = v)),
        ]),
      )),
    ];
  }

  Widget _personRow({required String name, String? avatar, String? sub, required bool last, required Widget trailing}) {
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: Row(children: [
        _Avatar(name: name, url: avatar, size: 40),
        const SizedBox(width: 14),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.only(right: 16),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                  if (sub != null) ...[
                    const SizedBox(height: 1),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                  ],
                ]),
              ),
              const SizedBox(width: 8),
              trailing,
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _addButton(String name, VoidCallback? onTap) => Semantics(
        button: true,
        label: 'Add $name',
        excludeSemantics: true,
        child: Opacity(
          opacity: onTap == null ? .4 : 1,
          child: FoPress(
            onTap: onTap,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(16)),
              child: Text('Add', style: Fo.t(15, weight: FontWeight.w600, color: Fo.green)),
            ),
          ),
        ),
      );

  Widget _addedButton(String name, VoidCallback onTap) => Semantics(
        button: true,
        label: '$name is in your group. Tap to remove.',
        excludeSemantics: true,
        child: FoPress(
          onTap: onTap,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: Fo.green, shape: BoxShape.circle),
            child: Icon(LucideIcons.check, size: 16, color: _onAccent),
          ),
        ),
      );

  // ── 4. Review ───────────────────────────────────────────────────────────

  String _who() {
    if (_guests.isEmpty) return 'Just you';
    if (_guests.length == 1) return 'You and ${_guests.first['name']}';
    final firsts = [for (final g in _guests) g['name'].toString().split(' ').first];
    return 'You, ${firsts.sublist(0, firsts.length - 1).join(', ')} and ${firsts.last}';
  }

  List<Widget> _reviewStep() {
    final course = _course;
    if (course == null || _date == null || _time == null) {
      return [_note('Something’s missing. Go back a step.')];
    }
    Widget row(FoTone tone, IconData icon, String label, String value, int step, {required bool last, Widget? leading}) => Semantics(
          label: '$label: $value',
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(children: [
              leading ?? FoTile(tone, icon, size: 30, iconSize: 17),
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 66),
                  padding: const EdgeInsets.only(right: 16),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : Fo.sep))),
                  child: Row(children: [
                    Expanded(
                      child: ExcludeSemantics(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                          Text(value, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      label: 'Change ${label.toLowerCase()}',
                      excludeSemantics: true,
                      child: FoPress(
                        onTap: () => _goTo(step),
                        child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Change', style: Fo.t(15, color: Fo.green))),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        );
    final home = _home?['id']?.toString() == _courseId;
    final partner = _partner;
    final terms = partner?.terms;
    final e = _eligibility;
    final reciprocal = partner != null && e != null && e.eligible;
    return [
      _card(Column(children: [
        row(FoTone.green, LucideIcons.flag, 'Course', course['name'].toString(), 0, last: false, leading: FoCrest(course['name'].toString(), size: 30, radius: 7, logoUrl: course['logo_url']?.toString())),
        row(FoTone.pink, LucideIcons.calendar, 'Date and time', '${DateFormat('EEE d MMM').format(_date!)} · $_time', 1, last: false),
        row(FoTone.indigo, LucideIcons.users, 'Players', _who(), 2, last: true),
      ])),
      if (partner != null && terms != null) ...[
        const SizedBox(height: 28),
        _h2('Green fee', sub: 'As a ${e?.homeClubName ?? ref.watch(homeClubNameProvider) ?? 'partner club'} member'),
        if (e == null)
          const Padding(padding: EdgeInsets.all(20), child: Center(child: CupertinoActivityIndicator()))
        else
          _rateCard(partner, terms, e),
      ],
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          switch (null) {
            _ when home => 'Green fees are paid at the pro shop. You can cancel from My tee times.',
            _ when reciprocal && _asVisitor => 'Pay the visitor green fee at the ${partner.name} pro shop. Your reciprocal visits stay as they are. You can cancel from My tee times.',
            _ when reciprocal => [
                'Pay ${ReciprocalText.kes(e.feeKes ?? 0)} at the ${partner.name} pro shop; caddies are paid there as usual.',
                if (e.homeApproval == 'manual') '${e.homeClubName ?? 'Your club'} approves the pass before you play, and you’ll see it in My tee times.' else 'Your pass is ready in My tee times as soon as you book.',
                if (ReciprocalText.certificateNeeded(e.certificateRequired, _date!)) 'Bring your handicap certificate.',
                if (!e.guestsAllowed && _guests.any((g) => g['type'] == 'guest')) 'Guests pay visitor rates.',
                'You can cancel from My tee times.',
              ].join(' '),
            _ when partner != null && e != null && terms != null && e.reason != ReciprocalReason.holesNotOffered => 'Pay the visitor green fee at the ${partner.name} pro shop. You can cancel from My tee times.',
            _ when partner != null && e != null => '${ReciprocalText.reason(e.reason, host: partner.name, home: e.homeClubName, day: _date, blockedWeekdays: terms?.blockedWeekdays ?? const [], advanceDays: terms?.advanceDays)} Green fees are paid at the pro shop. You can cancel from My tee times.',
            _ => 'Green fees are paid at the pro shop, and guest rates may apply away from your home club. You can cancel from My tee times.',
          },
          style: Fo.t(13, color: Fo.sec, height: 18 / 13),
        ),
      ),
    ];
  }

  /// The fee at a partner, 18 or 9 holes, and the visits left.
  Widget _rateCard(ReciprocalPartner p, ReciprocalTerms t, ReciprocalEligibility e) {
    final refused = !e.eligible && e.reason != ReciprocalReason.holesNotOffered;
    Widget option(int holes, int fee) {
      final on = _holes == holes;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: '$holes holes, ${ReciprocalText.kes(fee)}',
          excludeSemantics: true,
          child: FoPress(
            onTap: () => setState(() => _holes = holes),
            child: Container(
              height: 64,
              decoration: BoxDecoration(color: on ? Fo.green : Fo.fill, borderRadius: BorderRadius.circular(14)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(ReciprocalText.kes(fee), style: Fo.t(20, weight: FontWeight.w700, color: on ? _onAccent : null, height: 25 / 20)),
                Text('$holes holes', style: Fo.t(13, color: on ? _onAccent : Fo.sec, height: 18 / 13)),
              ]),
            ),
          ),
        ),
      );
    }

    Widget choice({required bool visitor, required String title, required String sub}) {
      final on = _asVisitor == visitor;
      return Semantics(
        button: true,
        selected: on,
        label: '$title. $sub',
        excludeSemantics: true,
        child: FoPress(
          onTap: () => setState(() => _asVisitor = visitor),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(on ? LucideIcons.circleCheck : LucideIcons.circle, size: 22, color: on ? Fo.green : Fo.sec),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                  Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ]),
              ),
            ]),
          ),
        ),
      );
    }

    final left = ReciprocalText.visitsLeft(e);
    return _card(Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!refused) ...[
          choice(visitor: false, title: 'Reciprocal rate', sub: ['Uses one of your visits', ?left].join(' · ')),
          choice(visitor: true, title: 'Visitor rate', sub: 'Pay at the pro shop and keep your visits'),
          if (!_asVisitor) const Divider(height: 24),
        ],
        if (refused) ...[
          Text('Visitor rates apply', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
          const SizedBox(height: 2),
          Text(ReciprocalText.reason(e.reason, host: p.name, home: e.homeClubName, day: _date, blockedWeekdays: t.blockedWeekdays, advanceDays: t.advanceDays), style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
        ] else if (!_asVisitor) ...[
          if (t.fee9 != null)
            Row(children: [option(18, t.fee18), const SizedBox(width: 8), option(9, t.fee9!)])
          else
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(ReciprocalText.kes(t.fee18), style: Fo.t(28, weight: FontWeight.w700, height: 34 / 28)),
              const SizedBox(width: 6),
              Text('18 holes', style: Fo.t(15, color: Fo.sec)),
            ]),
          const SizedBox(height: 12),
          Row(children: [
            Icon(LucideIcons.ticket, size: 16, color: Fo.green),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                e.homeApproval == 'manual' ? 'Needs your club’s OK before you play' : 'Pass issued with the booking',
                style: Fo.t(13, weight: FontWeight.w600, color: Fo.green, height: 18 / 13),
              ),
            ),
          ]),
        ],
      ]),
    ));
  }

  // ── Pieces ──────────────────────────────────────────────────────────────

  Widget _h2(String text, {String? sub}) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(text, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(sub, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ],
        ]),
      );

  Widget _card(Widget child) => ClipRRect(borderRadius: BorderRadius.circular(22), child: ColoredBox(color: Ob.cardFill, child: child));

  Widget _note(String text, {String? action, VoidCallback? onAction}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          if (action != null) ...[
            const SizedBox(height: 10),
            FoPress(onTap: onAction, child: Text(action, style: Fo.t(15, weight: FontWeight.w600, color: Fo.green))),
          ],
        ]),
      );
}

/// The home club, selected, with how busy Saturday is and its next open times.
class _HomeClubCard extends StatefulWidget {
  const _HomeClubCard({required this.course, required this.selected, required this.saturday, required this.sheet, required this.peek, required this.onSelect, required this.onPick});
  final Map<String, dynamic> course;
  final bool selected;
  final DateTime saturday;
  final Future<List<_Slot>> Function(String courseId, DateTime day) sheet;
  final List<_Slot>? Function(String courseId, DateTime day) peek;
  final VoidCallback onSelect;
  final void Function(DateTime day, String time) onPick;

  @override
  State<_HomeClubCard> createState() => _HomeClubCardState();
}

class _HomeClubCardState extends State<_HomeClubCard> {
  late final Future<List<_Slot>> _sat;
  late final Future<List<(DateTime, String)>> _next;

  String get _id => widget.course['id'].toString();

  @override
  void initState() {
    super.initState();
    _sat = widget.sheet(_id, widget.saturday);
    _next = _nextOpen();
  }

  static List<DateTime> get _week {
    final today = DateUtils.dateOnly(DateTime.now());
    return [for (var i = 0; i < 7; i++) today.add(Duration(days: i))];
  }

  /// The first open time on each of the next days that have one, up to three.
  Future<List<(DateTime, String)>> _nextOpen() async {
    final days = _week;
    return _firstTimes(days, await Future.wait(days.map((d) => widget.sheet(_id, d).catchError((_) => <_Slot>[]))));
  }

  /// The same, from tee sheets already in; null until all of them are.
  List<(DateTime, String)>? _nextOpenNow() {
    final days = _week;
    final sheets = [for (final d in days) widget.peek(_id, d)];
    return sheets.any((s) => s == null) ? null : _firstTimes(days, sheets.cast<List<_Slot>>());
  }

  static List<(DateTime, String)> _firstTimes(List<DateTime> days, List<List<_Slot>> sheets) {
    final out = <(DateTime, String)>[];
    for (var i = 0; i < days.length && out.length < 3; i++) {
      final first = sheets[i].where((s) => !s.full).firstOrNull;
      if (first != null) out.add((days[i], first.time));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    final meta = [
      if ((c['location']?.toString() ?? '').isNotEmpty) c['location'].toString(),
      if (c['par18'] != null) 'Par ${c['par18']}',
      if (widget.selected) 'Selected',
    ].join(' · ');
    final isToday = DateUtils.isSameDay(widget.saturday, DateTime.now());

    return Semantics(
      button: true,
      selected: widget.selected,
      child: FoPress(
        onTap: widget.onSelect,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Ob.cardFill,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: widget.selected ? Fo.green : Colors.transparent, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              FoCrest(c['name'].toString(), size: 44, radius: 11),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c['name'].toString(), style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                  const SizedBox(height: 1),
                  Text(meta, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                ]),
              ),
              if (widget.selected) Icon(LucideIcons.circleCheck, size: 22, color: Fo.green),
            ]),
            FutureBuilder<List<_Slot>>(
              future: _sat,
              initialData: widget.peek(_id, widget.saturday),
              builder: (context, snap) {
                final slots = (snap.data ?? const <_Slot>[]).where((s) => !s.blocked).toList();
                if (slots.isEmpty) return const SizedBox.shrink();
                // Places per time: the most any time still has, at least four.
                final cap = slots.map((s) => s.open).fold<int>(4, (a, b) => b > a ? b : a);
                final booked = slots.fold<int>(0, (a, s) => a + (cap - s.open.clamp(0, cap)));
                final pct = (booked * 100 / (cap * slots.length)).round();
                final busy = pct >= 75;
                return Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Semantics(
                    label: '${isToday ? 'Today' : 'This Saturday'} is $pct% booked',
                    excludeSemantics: true,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: Text(isToday ? 'Today' : 'This Saturday', style: Fo.t(13, color: Fo.sec, height: 18 / 13))),
                        Text('$pct% full', style: Fo.t(13, weight: FontWeight.w600, color: busy ? Ob.warn : Fo.sec, height: 18 / 13)),
                      ]),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: SizedBox(
                          height: 4,
                          child: Stack(children: [
                            Positioned.fill(child: ColoredBox(color: Fo.fill)),
                            FractionallySizedBox(widthFactor: pct / 100, heightFactor: 1, child: ColoredBox(color: busy ? Ob.warn : Fo.green)),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                );
              },
            ),
            FutureBuilder<List<(DateTime, String)>>(
              future: _next,
              initialData: _nextOpenNow(),
              builder: (context, snap) {
                final picks = snap.data ?? const [];
                if (picks.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Next open times · tap one to skip ahead', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                    const SizedBox(height: 8),
                    Row(children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: i < picks.length ? _pick(picks[i]) : const SizedBox.shrink()),
                      ],
                    ]),
                  ]),
                );
              },
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pick((DateTime, String) p) {
    final day = _CasualBookingScreenState._dayShort(p.$1);
    return Semantics(
      button: true,
      label: 'Book ${DateFormat('EEEE d MMMM').format(p.$1)} at ${p.$2}',
      excludeSemantics: true,
      child: FoPress(
        onTap: () => widget.onPick(p.$1, p.$2),
        child: Container(
          height: 52,
          decoration: BoxDecoration(color: Fo.tint, borderRadius: BorderRadius.circular(14)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(day, style: Fo.t(12, weight: FontWeight.w600, color: Fo.green.withValues(alpha: .85), height: 16 / 12)),
            Text(p.$2, style: Fo.t(17, weight: FontWeight.w700, color: Fo.green, height: 22 / 17)),
          ]),
        ),
      ),
    );
  }
}

/// A club in the list, with when Saturday's first open time is.
class _ClubRow extends StatefulWidget {
  const _ClubRow({required this.course, required this.first, required this.last, required this.selected, required this.saturday, required this.sheet, required this.peek, required this.onTap, this.partnerLine});
  final Map<String, dynamic> course;

  /// The reciprocal rate and visits left, for a partner club.
  final String? partnerLine;
  final bool first, last, selected;
  final DateTime saturday;
  final Future<List<_Slot>> Function(String courseId, DateTime day) sheet;
  final List<_Slot>? Function(String courseId, DateTime day) peek;
  final VoidCallback onTap;

  @override
  State<_ClubRow> createState() => _ClubRowState();
}

class _ClubRowState extends State<_ClubRow> {
  // Asked for once the row is first laid out, so a long list loads as it scrolls.
  late final Future<List<_Slot>> _sat = widget.sheet(widget.course['id'].toString(), widget.saturday);

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    final place = c['location']?.toString() ?? '';
    final day = _CasualBookingScreenState._dayShort(widget.saturday);
    final radius = BorderRadius.vertical(top: Radius.circular(widget.first ? 22 : 0), bottom: Radius.circular(widget.last ? 22 : 0));

    return FutureBuilder<List<_Slot>>(
      future: _sat,
      initialData: widget.peek(widget.course['id'].toString(), widget.saturday),
      builder: (context, snap) {
        String? when;
        if (snap.hasData) {
          final first = snap.data!.where((s) => !s.full).firstOrNull;
          when = first != null ? 'Open $day from ${first.time}' : (snap.data!.isEmpty ? null : '$day fully booked');
        }
        final sub = [if (place.isNotEmpty) place, ?when].join(' · ');
        return Semantics(
          button: true,
          selected: widget.selected,
          label: [c['name'].toString(), if (sub.isNotEmpty) sub, ?widget.partnerLine].join(', '),
          excludeSemantics: true,
          child: ClipRRect(
            borderRadius: radius,
            child: Material(
              color: Ob.cardFill,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onTap();
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(children: [
                    FoCrest(c['name'].toString(), logoUrl: c['logo_url']?.toString()),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 62),
                        padding: EdgeInsets.fromLTRB(0, widget.partnerLine == null ? 0 : 10, 16, widget.partnerLine == null ? 0 : 10),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: widget.last ? Colors.transparent : Fo.sep))),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text(c['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                              if (sub.isNotEmpty) ...[
                                const SizedBox(height: 1),
                                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                              ],
                              if (widget.partnerLine case final line?) ...[
                                const SizedBox(height: 1),
                                Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: Fo.t(13, weight: FontWeight.w600, color: Fo.green, height: 18 / 13)),
                              ],
                            ]),
                          ),
                          const SizedBox(width: 8),
                          widget.selected ? Icon(LucideIcons.check, size: 18, color: Fo.green) : Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A round photo, or initials on the soft green when there's none.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, this.url, required this.size});
  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (url != null && url!.isNotEmpty) return ProfileImage(url: url, name: name, size: size, isCircle: true);
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final ini = parts.isEmpty ? '?' : (parts.length == 1 ? parts.first[0] : '${parts.first[0]}${parts.last[0]}').toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Fo.tint, shape: BoxShape.circle),
      child: Text(ini, style: Fo.t(size >= 50 ? 19 : 14, weight: size >= 50 ? FontWeight.w700 : FontWeight.w600, color: Fo.green)),
    );
  }
}

class _DashedCircle extends CustomPainter {
  _DashedCircle(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addOval(Rect.fromLTWH(.75, .75, size.width - 1.5, size.height - 1.5));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, (d + 4).clamp(0, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedCircle old) => old.color != color;
}
