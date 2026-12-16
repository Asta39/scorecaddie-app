import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/database/database.dart' as db;
import '../../core/models/coaching_model.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../auth/setup_kit.dart';
import '../onboarding/ob_style.dart';
import 'coach_kit.dart';

/// Coach · New session, as on the design canvas; also edits a session when
/// [session] is given. Name and what it covers, the kind of session, size and
/// price, where and for whom, when, and how players pay.
class SessionForm extends ConsumerStatefulWidget {
  const SessionForm({super.key, this.session});
  final CoachingSession? session;

  @override
  ConsumerState<SessionForm> createState() => _SessionFormState();
}

class _SessionFormState extends ConsumerState<SessionForm> {
  static const _types = ['Group', '1-on-1', 'Clinic', 'Camp'];
  static const _areas = ['Driving Range', 'Putting Green', 'Bunker Area', 'Chipping Green', 'On-Course'];
  static const _areaLabels = {'Driving Range': 'Driving range', 'Putting Green': 'Putting green', 'Bunker Area': 'Bunker', 'Chipping Green': 'Chipping green', 'On-Course': 'On the course'};
  static const _levels = ['All', 'Beginner', 'Intermediate', 'Advanced'];
  static const _durations = [30, 60, 90, 120, 180];
  static const _weekOptions = [1, 2, 3, 4, 6, 8, 10, 12];
  static const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _terms = [
    ('upfront', 'Pay upfront', 'Players pay the full price when they book'),
    ('post', 'Pay after', 'Players pay once the sessions are done'),
    ('split', 'Half and half', 'Half to book, the rest at the end'),
  ];

  late final _name = TextEditingController(text: widget.session?.name ?? '');
  late final _description = TextEditingController(text: widget.session?.description ?? '');
  late final _price = TextEditingController(text: widget.session == null ? '' : widget.session!.pricePerSession.toStringAsFixed(0));
  late final _prerequisites = TextEditingController(text: widget.session?.prerequisites ?? '');
  late final _cancellation = TextEditingController(text: widget.session?.cancellationPolicy ?? '');

  late String _location = widget.session?.location ?? '';
  late int _maxPlayers = widget.session?.maxPlayers ?? 6;
  late int _weeks = widget.session?.weeks ?? 4;
  late DateTime _startDate = widget.session?.startDate ?? DateTime.now().add(const Duration(days: 1));
  late TimeOfDay _startTime = _parseTime(widget.session?.startTime) ?? const TimeOfDay(hour: 7, minute: 0);
  late int _duration = widget.session?.durationMinutes ?? 120;
  late String _type = _pick(widget.session?.sessionType, _types);
  late String _area = _pick(widget.session?.locationArea, _areas);
  late String _level = _pick(widget.session?.targetSkillLevel, _levels);
  late String _paymentTerms = widget.session?.paymentTerms ?? 'upfront';
  late final Set<int> _days = {...?widget.session?.daysOfWeek};
  late final List<PaymentMethod> _methods = [...?widget.session?.paymentMethods];
  bool _busy = false;

  bool get _editing => widget.session != null;

  static String _pick(String? v, List<String> options) => options.contains(v) ? v! : options.first;

  static TimeOfDay? _parseTime(String? t) {
    if (t == null) return null;
    final p = t.split(':');
    final h = int.tryParse(p.first), m = p.length > 1 ? int.tryParse(p[1]) : 0;
    return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
  }

  @override
  void dispose() {
    for (final c in [_name, _description, _price, _prerequisites, _cancellation]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Every date the session will run on, from the start date for [_weeks] weeks.
  List<DateTime> get _dates {
    final start = DateTime(_startDate.year, _startDate.month, _startDate.day);
    return [
      for (var i = 0; i < _weeks * 7; i++)
        if (_days.contains(start.add(Duration(days: i)).weekday)) start.add(Duration(days: i)),
    ];
  }

  Future<void> _save() async {
    final missing = [
      if (_name.text.trim().isEmpty) 'a name',
      if ((double.tryParse(_price.text) ?? 0) <= 0) 'a price',
      if (_location.trim().isEmpty) 'the club',
      if (_days.isEmpty) 'at least one day',
      if (_methods.isEmpty) 'how players pay you',
    ];
    if (missing.isNotEmpty) {
      TopNotification.showError(context, 'Add ${missing.length == 1 ? missing.first : '${missing.sublist(0, missing.length - 1).join(', ')} and ${missing.last}'}');
      return;
    }
    setState(() => _busy = true);
    final service = ref.read(coachingServiceProvider);
    try {
      if (_editing) {
        await service.updateSession(
          sessionId: widget.session!.id,
          name: _name.text.trim(),
          description: _description.text.trim(),
          maxPlayers: _maxPlayers,
          price: double.tryParse(_price.text) ?? 0,
          durationMinutes: _duration,
          location: _location.trim(),
          daysOfWeek: _days,
          startTime: _startTime,
          weeks: _weeks,
          startDate: _startDate,
          paymentTerms: _paymentTerms,
          sessionType: _type,
          locationArea: _area,
          targetSkillLevel: _level,
          prerequisites: _prerequisites.text,
          cancellationPolicy: _cancellation.text,
          paymentMethods: _methods,
        );
        ref.invalidate(sessionOccurrencesProvider(widget.session!.id));
        ref.invalidate(specificCoachingSessionProvider(widget.session!.id));
      } else {
        await service.createSession(
          name: _name.text.trim(),
          description: _description.text.trim(),
          maxPlayers: _maxPlayers,
          price: double.tryParse(_price.text) ?? 0,
          durationMinutes: _duration,
          location: _location.trim(),
          daysOfWeek: _days,
          startTime: _startTime,
          weeks: _weeks,
          startDate: _startDate,
          paymentTerms: _paymentTerms,
          sessionType: _type,
          locationArea: _area,
          targetSkillLevel: _level,
          prerequisites: _prerequisites.text,
          cancellationPolicy: _cancellation.text,
          paymentMethods: _methods,
        );
        final me = ref.read(authStateProvider).valueOrNull;
        if (me != null) ref.invalidate(providerSessionsProvider(me.id));
      }
      ref.invalidate(coachSessionsProvider);
      if (!mounted) return;
      TopNotification.showSuccess(context, _editing ? 'Session updated' : 'Session published');
      context.pop();
    } catch (e) {
      if (mounted) TopNotification.showError(context, 'Couldn\'t save the session: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelSession() async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Cancel the whole session?'),
        content: const Text('Every upcoming date is cancelled and your players are told. This can’t be undone.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancel session')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(coachingServiceProvider).cancelSession(widget.session!.id);
      ref.invalidate(coachSessionsProvider);
      if (!mounted) return;
      TopNotification.showSuccess(context, 'Session cancelled');
      context.pop();
    } catch (e) {
      if (mounted) TopNotification.showError(context, 'Couldn\'t cancel the session: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── pickers ───────────────────────────────────────────────────────────

  Future<void> _wheel(String title, Widget picker) => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => FoSheet(
          title: title,
          footer: SetupButton('Done', onTap: () => Navigator.pop(ctx)),
          children: [SizedBox(height: 216, child: picker)],
        ),
      );

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = _editing && _startDate.isBefore(now) ? _startDate : DateTime(now.year, now.month, now.day);
    var picked = _startDate.isBefore(first) ? first : _startDate;
    await _wheel(
      'Starts',
      CupertinoDatePicker(
        mode: CupertinoDatePickerMode.date,
        initialDateTime: picked,
        minimumDate: first,
        maximumDate: now.add(const Duration(days: 365)),
        onDateTimeChanged: (d) => picked = d,
      ),
    );
    setState(() => _startDate = picked);
  }

  Future<void> _pickTime() async {
    final n = DateTime.now();
    var picked = DateTime(n.year, n.month, n.day, _startTime.hour, _startTime.minute);
    await _wheel(
      'Time',
      CupertinoDatePicker(
        mode: CupertinoDatePickerMode.time,
        use24hFormat: true,
        minuteInterval: 5,
        initialDateTime: picked.subtract(Duration(minutes: picked.minute % 5)),
        onDateTimeChanged: (d) => picked = d,
      ),
    );
    setState(() => _startTime = TimeOfDay(hour: picked.hour, minute: picked.minute));
  }

  Future<void> _choose(String title, List<String> options, String selected, ValueChanged<String> onPick) async {
    final v = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(title),
        actions: [
          for (final o in options)
            CupertinoActionSheetAction(isDefaultAction: o == selected, onPressed: () => Navigator.pop(ctx, o), child: Text(o)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
      ),
    );
    if (v != null) setState(() => onPick(v));
  }

  /// Picks the club from the courses on the phone.
  Future<void> _pickClub() async {
    final user = ref.read(authStateProvider).valueOrNull;
    List<db.Course> courses = const [];
    try {
      courses = await ref.read(databaseProvider).getAllCourses(user?.id);
    } catch (_) {}
    if (!mounted) return;
    final names = {for (final c in courses) c.name: c.location}.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final query = TextEditingController();
    final picked = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final q = query.text.trim().toLowerCase();
          final shown = names.where((e) => q.isEmpty || e.key.toLowerCase().contains(q) || e.value.toLowerCase().contains(q)).toList();
          return FoSheet(
            title: 'Where you coach',
            subtitle: 'The club players come to',
            children: [
              SetupField(
                controller: query,
                hint: 'Search clubs',
                onChanged: (_) => set(() {}),
                suffix: Padding(padding: const EdgeInsets.only(right: 10), child: Icon(LucideIcons.search, size: 18, color: Fo.sec)),
              ),
              const SizedBox(height: 14),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  child: Text(names.isEmpty ? 'No clubs on this phone yet.' : 'No club matches “${query.text.trim()}”.', style: Fo.t(15, color: Fo.sec)),
                )
              else
                FoList(color: Fo.sheetCard, [
                  for (final e in shown)
                    FoRow(
                      e.key,
                      leading: FoCrest(e.key, size: 36),
                      subtitle: e.value.isEmpty ? null : e.value,
                      trailing: SetupRadio(on: e.key == _location),
                      onTap: () => Navigator.pop(ctx, e.key),
                    ),
                ]),
            ],
          );
        },
      ),
    );
    Future.delayed(const Duration(seconds: 1), query.dispose);
    if (picked != null) setState(() => _location = picked);
  }

  static String _methodLine(PaymentMethod m) => switch (m.type) {
        'paybill' => 'Business ${m.number} · account ${m.account}${m.name.isEmpty ? '' : ' · ${m.name}'}',
        'cash' => 'Record it when you receive it',
        _ => m.name.isEmpty ? m.number : m.name,
      };

  static String _methodTitle(PaymentMethod m) => switch (m.type) {
        'send_money' => 'M-Pesa ${m.number}',
        'paybill' => 'M-Pesa Paybill ${m.number}',
        'till' => 'M-Pesa Till ${m.number}',
        _ => 'Cash in person',
      };

  /// Adds a payment method, or edits (or removes) the one at [index].
  Future<void> _editMethod(int? index) async {
    final old = index == null ? null : _methods[index];
    var type = old?.type ?? 'send_money';
    final number = TextEditingController(text: old?.number);
    final account = TextEditingController(text: old?.account);
    final name = TextEditingController(text: old?.name);
    final result = await showModalBottomSheet<Object>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => FoSheet(
          title: index == null ? 'Add a way to pay' : 'Edit payment',
          footer: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SetupButton('Save', onTap: () {
              if (type != 'cash' && number.text.trim().isEmpty) return;
              if (type == 'paybill' && account.text.trim().isEmpty) return;
              Navigator.pop(
                ctx,
                PaymentMethod(
                  type: type,
                  number: type == 'cash' ? '' : number.text.trim(),
                  account: type == 'paybill' ? account.text.trim() : '',
                  name: type == 'cash' ? '' : name.text.trim(),
                ),
              );
            }),
            if (index != null)
              CupertinoButton(onPressed: () => Navigator.pop(ctx, 'remove'), child: Text('Remove', style: Fo.t(17, color: Fo.destructive))),
          ]),
          children: [
            FoSegmented<String>(
              options: const [('send_money', 'Send money'), ('paybill', 'Paybill'), ('till', 'Till'), ('cash', 'Cash')],
              selected: type,
              onChanged: (v) => set(() => type = v),
            ),
            const SizedBox(height: 16),
            if (type != 'cash') ...[
              SetupField(
                controller: number,
                label: switch (type) { 'paybill' => 'Business number', 'till' => 'Till number', _ => 'Phone number' },
                hint: type == 'send_money' ? '0712 345 678' : '123456',
                keyboard: TextInputType.phone,
              ),
              if (type == 'paybill') ...[const SizedBox(height: 12), SetupField(controller: account, label: 'Account number', hint: 'Your name or code')],
              const SizedBox(height: 12),
              SetupField(controller: name, label: 'Name players will see', hint: 'As M-Pesa shows it', caps: TextCapitalization.words),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text('Players pay you in person. Record it when you receive it.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
              ),
          ],
        ),
      ),
    );
    // After the sheet's closing animation, which still draws the fields.
    Future.delayed(const Duration(seconds: 1), () {
      for (final c in [number, account, name]) {
        c.dispose();
      }
    });
    if (result == null) return;
    setState(() {
      if (result == 'remove') {
        _methods.removeAt(index!);
      } else if (result is PaymentMethod) {
        index == null ? _methods.add(result) : _methods[index] = result;
      }
    });
  }

  // ── page ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final dates = _dates;
    return SetupPage(
      onBack: () => context.pop(),
      title: _editing ? 'Edit session' : 'New session',
      subtitle: _editing ? 'Players see changes straight away' : 'Players see it once you publish',
      button: SetupButton(_editing ? 'Save changes' : 'Publish session', onTap: _busy ? null : _save, busy: _busy),
      children: [
        SetupCard(children: [
          SetupField(controller: _name, label: 'Name', hint: 'Short game in 6 weeks', caps: TextCapitalization.sentences, action: TextInputAction.next),
          SetupField(controller: _description, label: 'What you’ll cover', hint: 'Optional', lines: 3, caps: TextCapitalization.sentences),
        ]),
        const SizedBox(height: 28),
        _section('Type', FoTone.blue, LucideIcons.layoutGrid, [
          SetupChips([
            for (final t in _types)
              SetupChip(t, on: _type == t, onTap: () => setState(() {
                    _type = t;
                    if (t == '1-on-1') _maxPlayers = 1;
                  })),
          ]),
        ]),
        _section('Size and price', FoTone.orange, LucideIcons.users, [
          Row(children: [
            Expanded(child: _label('Players', 'Most you’ll take')),
            _round(LucideIcons.minus, 'Fewer players', _maxPlayers > 1 ? () => setState(() => _maxPlayers--) : null),
            SizedBox(width: 44, child: Text('$_maxPlayers', textAlign: TextAlign.center, style: Fo.t(17, weight: FontWeight.w600))),
            _round(LucideIcons.plus, 'More players', _maxPlayers < 40 ? () => setState(() => _maxPlayers++) : null),
          ]),
          Divider(height: 1, thickness: 1, color: Fo.sep),
          Row(children: [
            Expanded(child: _label('Price', 'For each player, each session')),
            Text('KES ', style: Fo.t(22, weight: FontWeight.w700, color: Fo.sec, height: 28 / 22)),
            SizedBox(
              width: 96,
              child: TextField(
                controller: _price,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                textAlign: TextAlign.right,
                onChanged: (_) => setState(() {}),
                cursorColor: Fo.green,
                style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: '1,500',
                  hintStyle: Fo.t(22, weight: FontWeight.w700, color: Fo.chev, height: 28 / 22),
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
          ]),
        ]),
        _section('Where and who', FoTone.green, LucideIcons.mapPin, [
          FoPress(
            onTap: _pickClub,
            label: _location.isEmpty ? 'Pick the club' : 'Club, $_location. Change',
            child: Row(children: [
              _location.isEmpty ? const FoTile(FoTone.grey, LucideIcons.plus, size: 30, iconSize: 17) : FoCrest(_location, size: 30, radius: 8),
              const SizedBox(width: 12),
              Expanded(child: Text(_location.isEmpty ? 'Pick the club' : _location, style: Fo.t(17, color: _location.isEmpty ? Fo.green : null))),
              Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
            ]),
          ),
          Divider(height: 1, thickness: 1, color: Fo.sep),
          const SetupLabel('Where at the club'),
          SetupChips([for (final a in _areas) SetupChip(_areaLabels[a]!, on: _area == a, onTap: () => setState(() => _area = a))]),
          const SetupLabel('Level'),
          SetupChips([for (final l in _levels) SetupChip(l == 'All' ? 'All levels' : l, on: _level == l, onTap: () => setState(() => _level = l))]),
        ]),
        _section('When', FoTone.violet, LucideIcons.calendar, [
          Row(children: [
            for (var d = 1; d <= 7; d++) ...[
              if (d > 1) const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _days.contains(d),
                  label: _dayNames[d - 1],
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _days.contains(d) ? _days.remove(d) : _days.add(d));
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _days.contains(d) ? setupSel : Fo.fill, borderRadius: BorderRadius.circular(12)),
                      child: Text(_dayLetters[d - 1], style: Fo.t(15, weight: FontWeight.w600, color: _days.contains(d) ? setupSelFg : null)),
                    ),
                  ),
                ),
              ),
            ],
          ]),
          Row(children: [
            Expanded(child: _tile('Starts', DateFormat('EEE d MMM').format(_startDate), _pickDate)),
            const SizedBox(width: 8),
            Expanded(child: _tile('Time', _startTime.format(context), _pickTime)),
          ]),
          Row(children: [
            Expanded(
              child: _tile('Each one', '$_duration min',
                  () => _choose('Each session', [for (final d in _durations) '$d min'], '$_duration min', (v) => _duration = int.parse(v.split(' ').first))),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _tile('Runs for', '$_weeks ${_weeks == 1 ? 'week' : 'weeks'}',
                  () => _choose('Runs for', [for (final w in _weekOptions) '$w ${w == 1 ? 'week' : 'weeks'}'], '$_weeks ${_weeks == 1 ? 'week' : 'weeks'}', (v) => _weeks = int.parse(v.split(' ').first))),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              dates.isEmpty
                  ? 'Pick the days it runs.'
                  : '${dates.length} ${dates.length == 1 ? 'session' : 'sessions'}, ${dates.length == 1 ? 'on' : 'last one'} ${DateFormat('EEE d MMM').format(dates.last)}.',
              style: Fo.t(13, color: Fo.sec, height: 18 / 13),
            ),
          ),
        ]),
        _section('How players pay', FoTone.pink, LucideIcons.wallet, [
          for (final (i, (val, title, sub)) in _terms.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: Fo.sep),
            Semantics(
              button: true,
              selected: _paymentTerms == val,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _paymentTerms = val);
                },
                child: Row(children: [
                  SetupRadio(on: _paymentTerms == val),
                  const SizedBox(width: 12),
                  Expanded(child: _label(title, sub)),
                ]),
              ),
            ),
          ],
        ], gap: 12),
        FoList([
          for (final (i, m) in _methods.indexed)
            FoRow(
              _methodTitle(m),
              tone: m.type == 'cash' ? FoTone.blue : FoTone.green,
              icon: m.type == 'cash' ? LucideIcons.banknote : LucideIcons.smartphone,
              subtitle: _methodLine(m),
              onTap: () => _editMethod(i),
            ),
          FoRow('Add a way to pay', tone: FoTone.grey, icon: LucideIcons.plus, onTap: () => _editMethod(null)),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text('Players see these with a copy button. You record each payment from the M-Pesa message.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
        ),
        const SizedBox(height: 28),
        _section('Good to know', FoTone.teal, LucideIcons.info, [
          SetupField(controller: _prerequisites, label: 'What to bring', hint: 'A wedge and a putter', caps: TextCapitalization.sentences),
          SetupField(controller: _cancellation, label: 'Cancelling', hint: '24 hours’ notice, please', caps: TextCapitalization.sentences),
        ]),
        if (_editing && widget.session!.status != 'cancelled')
          FoList([
            FoRow('Cancel this session', tone: FoTone.pink, icon: LucideIcons.calendarX, onTap: _busy ? null : _cancelSession),
          ]),
      ],
    );
  }

  Widget _section(String title, FoTone tone, IconData icon, List<Widget> children, {double gap = 14}) => Padding(
        padding: const EdgeInsets.only(bottom: 28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CoachHeading(title, tone: tone, icon: icon),
          const SizedBox(height: 10),
          SetupCard(gap: gap, children: children),
        ]),
      );

  Widget _label(String title, String sub) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Fo.t(17, height: 22 / 17)),
        Text(sub, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
      ]);

  Widget _round(IconData icon, String label, VoidCallback? onTap) => FoPress(
        onTap: onTap,
        label: label,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: Fo.fill, shape: BoxShape.circle),
          child: Icon(icon, size: 18, color: onTap == null ? Fo.chev : Ob.cream),
        ),
      );

  Widget _tile(String label, String value, VoidCallback onTap) => FoPress(
        onTap: onTap,
        label: '$label, $value. Change',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: Fo.fill, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Fo.t(12, weight: FontWeight.w600, color: Fo.sec, height: 16 / 12)),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
          ]),
        ),
      );
}
