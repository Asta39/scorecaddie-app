import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/coaching_model.dart';
import '../../core/utils/mpesa_message.dart';
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../auth/setup_kit.dart';
import 'coach_kit.dart';
import 'coach_students_screen.dart' show CoachBooking, coachBookingsProvider;

enum _View { owed, bySession, paid }

/// Coach · Money, as on the design canvas: what's been collected against
/// what was billed, by method, and who owes, by player or by session.
class CoachPaymentManagementScreen extends ConsumerStatefulWidget {
  const CoachPaymentManagementScreen({super.key});

  @override
  ConsumerState<CoachPaymentManagementScreen> createState() => _CoachPaymentManagementScreenState();
}

class _CoachPaymentManagementScreenState extends ConsumerState<CoachPaymentManagementScreen> {
  _View _view = _View.owed;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(coachBookingsProvider);
    final all = async.valueOrNull ?? const <CoachBooking>[];
    final sessions = ref.watch(coachSessionsProvider).valueOrNull ?? const <CoachingSession>[];
    final billed = all.fold<double>(0, (a, b) => a + b.price);
    final collected = all.fold<double>(0, (a, b) => a + b.paid);
    final owed = all.fold<double>(0, (a, b) => a + b.owed);
    final owing = all.where((b) => b.owed > 0).toList()..sort((a, b) => b.owed.compareTo(a.owed));
    final paidUp = all.where((b) => b.owed <= 0).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    double by(String m) => all.where((b) => '${b.raw['payment_method'] ?? ''}'.toUpperCase() == m).fold(0, (a, b) => a + b.paid);
    int count(String m) => all.where((b) => '${b.raw['payment_method'] ?? ''}'.toUpperCase() == m && b.paid > 0).length;
    String people(int n) => n == 0 ? 'None yet' : '$n ${n == 1 ? 'player' : 'players'}';

    return CoachTabPage(
      onRefresh: () async {
        ref.invalidate(coachStudentsProvider);
        ref.invalidate(coachSessionsProvider);
        ref.invalidate(coachRevenueBreakdownProvider);
      },
      children: [
        CoachTitle(
          'Money',
          line: all.isEmpty ? null : '${kes(billed)} billed so far',
          actions: [FoRoundButton(LucideIcons.plus, 'Record a payment', all.isEmpty ? null : () => context.push('/coach/payments/record'))],
        ),
        const SizedBox(height: 16),
        if (async.isLoading && all.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CupertinoActivityIndicator()))
        else if (async.hasError && all.isEmpty)
          const CoachEmpty('Couldn’t load payments', body: 'Pull down to try again.')
        else if (all.isEmpty)
          const CoachEmpty('Nothing to collect yet', body: 'Payments show up here once players book your sessions.')
        else ...[
          _collected(collected, billed, owed, owing.length),
          const SizedBox(height: 28),
          const CoachHeading('By method'),
          const SizedBox(height: 10),
          FoStats([
            FoStat('M-Pesa', kesShort(by('MPESA')), people(count('MPESA')), Fo.green),
            FoStat('Cash', kesShort(by('CASH')), people(count('CASH')), Fo.blue),
            FoStat('Bank', kesShort(by('BANK')), people(count('BANK')), Fo.violet),
          ]),
          const SizedBox(height: 28),
          CoachTabs<_View>(
            options: [(_View.owed, 'Owes · ${owing.length}'), (_View.bySession, 'By session'), (_View.paid, 'Paid up · ${paidUp.length}')],
            selected: _view,
            onChanged: (v) => setState(() => _view = v),
          ),
          const SizedBox(height: 16),
          switch (_view) {
            _View.owed => owing.isEmpty
                ? const CoachEmpty('Everyone’s paid up')
                : CoachRows([for (var i = 0; i < owing.length; i++) _bookingRow(owing[i], last: i == owing.length - 1)]),
            _View.paid => paidUp.isEmpty
                ? const CoachEmpty('Nobody has paid in full yet')
                : CoachRows([for (var i = 0; i < paidUp.length; i++) _bookingRow(paidUp[i], last: i == paidUp.length - 1)]),
            _View.bySession => _bySession(sessions, all),
          },
          if (_view == _View.owed && owing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text('Tap a player to record what they paid.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
            ),
        ],
      ],
    );
  }

  Widget _collected(double collected, double billed, double owed, int owing) {
    final share = billed <= 0 ? 0.0 : collected / billed;
    return FoGradCard(
      tone: FoTone.green,
      label: 'Collected ${kes(collected)}, ${(share * 100).round()}% of what you billed',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Collected', style: Fo.t(15, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .88), height: 20 / 15)),
        const SizedBox(height: 2),
        Text(kes(collected), style: Fo.t(40, weight: FontWeight.w700, color: Colors.white, height: 46 / 40, spacing: -1)),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Container(
            height: 10,
            color: Colors.white.withValues(alpha: .25),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: share.clamp(0, 1).toDouble(), child: Container(color: Colors.white)),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('${(share * 100).round()}% of what you billed', style: Fo.t(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .92)))),
          Text(owed > 0 ? '${kes(owed)} to come' : 'All in', style: Fo.t(13, weight: FontWeight.w600, color: Colors.white.withValues(alpha: .92))),
        ]),
        const SizedBox(height: 14),
        CoachCardButtons(
          tone: FoTone.green,
          primary: 'Record a payment',
          onPrimary: () => context.push('/coach/payments/record'),
          secondary: owing > 0 ? 'Who owes · $owing' : null,
          onSecondary: owing > 0 ? () => setState(() => _view = _View.owed) : null,
        ),
      ]),
    );
  }

  Widget _bookingRow(CoachBooking b, {required bool last}) {
    final owes = b.owed > 0;
    return CoachPersonRow(
      name: b.name,
      url: b.avatar,
      subtitle: owes && b.paid > 0 ? '${b.sessionName} · paid ${kesShort(b.paid)}' : b.sessionName,
      trailing: owes ? Text(kes(b.owed), style: Fo.t(15, weight: FontWeight.w600, color: Fo.orange)) : CoachBadge('Paid', color: Fo.green),
      onTap: owes ? () => context.push('/coach/payments/record?enrollment=${b.id}') : () => context.push('/coach/student/${b.playerId}'),
      last: last,
    );
  }

  Widget _bySession(List<CoachingSession> sessions, List<CoachBooking> all) {
    final rows = [
      for (final s in sessions)
        if (all.any((b) => b.session?.id == s.id)) (s, all.where((b) => b.session?.id == s.id).toList()),
    ];
    if (rows.isEmpty) return const CoachEmpty('No players in your sessions yet');
    const terms = {'upfront': 'Pay upfront', 'post': 'Pay after', 'split': 'Half and half'};
    return CoachRows([
      for (var i = 0; i < rows.length; i++)
        Builder(builder: (context) {
          final (s, list) = rows[i];
          final paid = list.fold<double>(0, (a, b) => a + b.paid);
          final due = list.fold<double>(0, (a, b) => a + b.price);
          final share = due <= 0 ? 1.0 : (paid / due).clamp(0, 1).toDouble();
          final tone = sessionTone(s);
          return InkWell(
            onTap: () => context.push('/coach/session/${s.id}'),
            child: Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Row(children: [
                FoTile(tone, sessionIcon(s), size: 30, iconSize: 17),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
                    decoration: BoxDecoration(border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: Fo.sep))),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Fo.t(17, height: 22 / 17)),
                          Text('${list.length} ${list.length == 1 ? 'player' : 'players'}${terms[s.paymentTerms] == null ? '' : ' · ${terms[s.paymentTerms]}'}',
                              style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                          const SizedBox(height: 6),
                          CoachBar(share, tone: tone, height: 6),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${(share * 100).round()}%', style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17)),
                        Text(kes(paid), style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                      ]),
                      const SizedBox(width: 8),
                      Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                    ]),
                  ),
                ),
              ]),
            ),
          );
        }),
    ]);
  }
}

/// Coach · Record a payment, as on the design canvas: who it's from, how
/// they paid, and for M-Pesa the pasted confirmation, which fills in the
/// code and amount.
class RecordPaymentScreen extends ConsumerStatefulWidget {
  const RecordPaymentScreen({super.key, this.enrollmentId});
  final String? enrollmentId;

  @override
  ConsumerState<RecordPaymentScreen> createState() => _RecordPaymentScreenState();
}

class _RecordPaymentScreenState extends ConsumerState<RecordPaymentScreen> {
  String? _for;
  final _amount = TextEditingController();
  final _message = TextEditingController();
  final _code = TextEditingController();
  String _method = 'MPESA';
  String? _sender;
  bool _read = false;
  bool _saving = false;
  bool _prefilled = false;

  @override
  void initState() {
    super.initState();
    _for = widget.enrollmentId;
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _message.dispose();
    _code.dispose();
    super.dispose();
  }

  CoachBooking? _booking(List<CoachBooking> all) => all.where((b) => b.id == _for).firstOrNull;

  void _readMessage(String text, List<CoachBooking> all) {
    final m = MpesaMessage.parse(text);
    if (m.isEmpty) {
      setState(() => _read = false);
      return;
    }
    setState(() {
      _read = true;
      _method = 'MPESA';
      if (m.amount != null) _amount.text = m.amount!.toStringAsFixed(0);
      if (m.code != null) _code.text = m.code!;
      _sender = m.sender;
      // Match the sender's name to a player, if nobody's picked yet.
      if (_for == null && m.sender != null) {
        final words = m.sender!.toLowerCase().split(' ').where((w) => w.length > 2).toSet();
        final hits = all.where((b) => b.owed > 0 && words.any(b.name.toLowerCase().contains)).toList();
        if (hits.length == 1) _for = hits.first.id;
      }
    });
  }

  Future<void> _pick(List<CoachBooking> all) async {
    final list = [...all.where((b) => b.owed > 0), ...all.where((b) => b.owed <= 0)];
    final picked = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Who is it from?',
        subtitle: 'Players who owe come first',
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: ColoredBox(
              color: Fo.sheetCard,
              child: Column(children: [
                for (var i = 0; i < list.length; i++)
                  CoachPersonRow(
                    name: list[i].name,
                    url: list[i].avatar,
                    subtitle: list[i].sessionName,
                    trailing: list[i].owed > 0 ? Text(kes(list[i].owed), style: Fo.t(15, weight: FontWeight.w600, color: Fo.orange)) : CoachBadge('Paid', color: Fo.green),
                    onTap: () => Navigator.pop(ctx, list[i].id),
                    chevron: false,
                    last: i == list.length - 1,
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
    if (picked == null) return;
    setState(() {
      _for = picked;
      final b = _booking(all);
      if (b != null && _amount.text.trim().isEmpty && b.owed > 0) _amount.text = b.owed.toStringAsFixed(0);
    });
  }

  Future<void> _save(CoachBooking? b) async {
    final amount = double.tryParse(_amount.text.trim());
    if (b == null) {
      TopNotification.showError(context, 'Pick who the payment is from');
      return;
    }
    if (amount == null || amount <= 0) {
      TopNotification.showError(context, 'Enter the amount');
      return;
    }
    if (_method == 'MPESA' && _code.text.trim().length < 8) {
      TopNotification.showError(context, 'Paste the M-Pesa message, or type its code');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(coachingServiceProvider).recordPayment(
            enrollmentId: b.id,
            amount: amount,
            method: _method,
            sessionId: b.session?.id ?? '${b.raw['session_id']}',
            playerId: b.playerId,
            reference: _method == 'MPESA' ? _code.text.trim() : null,
            message: _message.text.trim(),
          );
      HapticFeedback.mediumImpact();
      ref.invalidate(sessionEnrollmentsProvider('${b.raw['session_id']}'));
      ref.invalidate(coachRevenueBreakdownProvider);
      ref.invalidate(coachStudentsProvider);
      ref.invalidate(coachSessionsProvider);
      if (!mounted) return;
      TopNotification.showSuccess(context, '${kes(amount)} from ${b.name.split(' ').first} recorded');
      context.pop();
    } catch (e) {
      final dup = '$e'.contains('duplicate') || '$e'.contains('23505');
      if (mounted) TopNotification.showError(context, dup ? 'That M-Pesa code is already recorded' : 'Couldn’t record the payment: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(coachBookingsProvider).valueOrNull ?? const <CoachBooking>[];
    final b = _booking(all);
    if (!_prefilled && b != null) {
      _prefilled = true;
      if (b.owed > 0) _amount.text = b.owed.toStringAsFixed(0);
    }
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final inFull = b != null && b.owed > 0 && amount >= b.owed;

    return SetupPage(
      onBack: () => context.pop(),
      title: 'Record a payment',
      subtitle: 'What they owe updates straight away',
      button: SetupButton(amount > 0 ? 'Record ${kes(amount)}' : 'Record payment', onTap: _saving ? null : () => _save(b), busy: _saving),
      children: [
        const CoachHeading('Who is it from?'),
        const SizedBox(height: 10),
        CoachRows([
          b == null
              ? CoachPersonRow(
                  leading: const FoTile(FoTone.grey, LucideIcons.user, size: 40, radius: 20, iconSize: 20),
                  name: 'Pick a player',
                  subtitle: all.isEmpty ? 'Nobody has booked yet' : 'Or paste the M-Pesa message below',
                  onTap: all.isEmpty ? null : () => _pick(all),
                  last: true,
                )
              : CoachPersonRow(
                  name: b.name,
                  url: b.avatar,
                  subtitle: b.sessionName,
                  trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(b.owed > 0 ? kes(b.owed) : 'Paid up', style: Fo.t(15, weight: FontWeight.w600, color: b.owed > 0 ? Fo.orange : Fo.green)),
                    if (b.owed > 0) Text('Still owes', style: Fo.t(12, color: Fo.sec)),
                  ]),
                  onTap: () => _pick(all),
                  last: true,
                ),
        ]),
        const SizedBox(height: 20),
        CoachTabs<String>(
          options: const [('MPESA', 'M-Pesa'), ('CASH', 'Cash'), ('BANK', 'Bank')],
          selected: _method,
          onChanged: (m) => setState(() => _method = m),
        ),
        const SizedBox(height: 16),
        if (_method == 'MPESA') ...[
          SetupCard(gap: 10, children: [
            Row(children: [
              const FoTile(FoTone.green, LucideIcons.messageSquareText),
              const SizedBox(width: 10),
              Expanded(child: Text('M-Pesa message', style: Fo.t(17, weight: FontWeight.w600))),
              FoPress(
                onTap: () async {
                  final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
                  if (text.isEmpty) {
                    if (context.mounted) TopNotification.showError(context, 'Nothing to paste. Copy the M-Pesa message first.');
                    return;
                  }
                  _message.text = text;
                  _readMessage(text, all);
                },
                label: 'Paste the M-Pesa message',
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: setupSel, borderRadius: BorderRadius.circular(16)),
                  child: Center(widthFactor: 1, child: Text('Paste', style: Fo.t(15, weight: FontWeight.w600, color: setupSelFg))),
                ),
              ),
            ]),
            SetupField(controller: _message, hint: 'Paste the confirmation the player forwarded you', lines: 4, onChanged: (t) => _readMessage(t, all)),
            if (_read)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'We filled in the code and amount${_sender == null ? '' : ' (from $_sender)'}. Check they match.',
                  style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                ),
              ),
          ]),
          const SizedBox(height: 12),
        ],
        SetupCard(children: [
          SetupField(
            controller: _amount,
            label: 'Amount',
            prefix: 'KES',
            hint: '0',
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            suffix: inFull ? Padding(padding: const EdgeInsets.only(right: 8), child: CoachBadge('Pays it in full', color: Fo.green)) : null,
          ),
          if (_method == 'MPESA')
            SetupField(controller: _code, label: 'M-Pesa code', hint: 'SLG3H8P2KD', caps: TextCapitalization.characters),
        ]),
        if (_method != 'MPESA') ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(_method == 'CASH' ? 'Record cash once it’s in your hand.' : 'Record a bank transfer once it shows in your account.', style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
          ),
        ],
      ],
    );
  }
}
