import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/reciprocal/reciprocal_display.dart';
import '../core/reciprocal/reciprocal_models.dart';
import '../screens/onboarding/ob_style.dart';
import 'folio/folio.dart';

const _qrInk = Color(0xFF14300E);

/// The pass a member shows at a partner club's shop: the QR the shop scans,
/// the six-character code to type if it won't, and what the shop checks
/// (host, day, fee, handicap index and when it was taken).
class ReciprocalPassCard extends StatelessWidget {
  const ReciprocalPassCard({super.key, required this.pass, required this.playerName, this.membershipLabel, this.certificateRule, this.now});
  final ReciprocalPass pass;
  final String playerName;

  /// "Full member", from the home membership.
  final String? membershipLabel;

  /// The host's handicap certificate rule: never, weekends or always.
  final String? certificateRule;

  /// For tests; defaults to the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final p = pass;
    final today = now ?? DateTime.now();
    final status = ReciprocalText.status(p, now: today);
    final live = p.isLive(today);
    final ready = p.isApproved && live;
    final pending = p.isPending && live;
    final host = p.hostClubName ?? 'Partner club';
    final day = DateFormat('EEE d MMM').format(p.playDate);
    final cert = ReciprocalText.certificateNeeded(certificateRule, p.playDate);

    Widget field(String label, String value, {String? sub}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: Fo.t(11, weight: FontWeight.w700, spacing: .6, height: 14 / 11, color: Fo.sec),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
        ),
        if (sub != null)
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Fo.t(13, color: Fo.sec, height: 18 / 13),
          ),
      ],
    );

    final hi = p.handicapIndex;
    final fields = [
      field('Day', p.teeTime == null ? day : '$day · ${p.teeTime}', sub: '${p.holes} holes'),
      field('Fee', ReciprocalText.kes(p.feeKes), sub: 'At the pro shop'),
      field('Handicap Index', hi == null ? 'None yet' : hi.toStringAsFixed(1), sub: p.handicapAsOf == null ? null : 'As of ${DateFormat('d MMM').format(p.handicapAsOf!)}'),
      field('Home club', p.homeClubName ?? 'Your club', sub: membershipLabel),
    ];
    final (Color tone, IconData icon) = switch (p.status) {
      _ when ready => (Fo.green, LucideIcons.circleCheck),
      _ when pending => (Fo.orange, LucideIcons.hourglass),
      _ => (Fo.sec, LucideIcons.circleSlash),
    };

    return Semantics(
      container: true,
      label: 'Reciprocal pass for $host on $day, $status',
      child: Container(
        decoration: BoxDecoration(
          color: Ob.cardFill,
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, 8))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Host band.
            Container(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment(-.5, -1), end: Alignment(.5, 1), colors: [Color(0xFF3E9A2A), Color(0xFF1E5C14)]),
              ),
              child: Row(
                children: [
                  FoCrest(host, size: 44, radius: 11, logoUrl: p.hostLogoUrl),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reciprocal pass',
                          style: Fo.t(13, weight: FontWeight.w600, height: 18 / 13, color: Colors.white.withValues(alpha: .85)),
                        ),
                        Text(
                          host,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Fo.t(20, weight: FontWeight.w700, height: 25 / 20, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          playerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -.2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(color: tone.withValues(alpha: .14), borderRadius: BorderRadius.circular(13)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 14, color: tone),
                            const SizedBox(width: 5),
                            Text(
                              // The note below names the home club; the pill stays short so the name fits.
                              pending ? 'Needs approval' : status,
                              style: Fo.t(13, weight: FontWeight.w600, color: tone),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  for (var i = 0; i < fields.length; i += 2)
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: fields[i]),
                          const SizedBox(width: 16),
                          Expanded(child: fields[i + 1]),
                        ],
                      ),
                    ),
                  const SizedBox(height: 18),
                  Container(height: 1, color: Fo.sep),
                  const SizedBox(height: 18),
                  if (ready) ...[
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Fo.sep),
                        ),
                        child: QrImageView(
                          data: p.qrPayload,
                          size: 176,
                          padding: EdgeInsets.zero,
                          eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: _qrInk),
                          dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: _qrInk),
                          semanticsLabel: 'Pass QR code for the pro shop to scan',
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Or tell the shop this code',
                      textAlign: TextAlign.center,
                      style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                    ),
                    const SizedBox(height: 2),
                    Semantics(
                      label: 'Pass code ${p.code.split('').join(' ')}',
                      excludeSemantics: true,
                      child: Text(
                        ReciprocalText.code(p.code),
                        textAlign: TextAlign.center,
                        style: Fo.t(30, weight: FontWeight.w700, spacing: 3, height: 36 / 30),
                      ),
                    ),
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FoTile(pending ? FoTone.orange : FoTone.grey, pending ? LucideIcons.hourglass : LucideIcons.ticketX, size: 36, radius: 10, iconSize: 19),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pending ? 'Waiting for ${p.homeClubName ?? 'your club'}' : status,
                                style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
                              ),
                              const SizedBox(height: 2),
                              Text(switch (p.status) {
                                _ when pending => 'Your club checks reciprocal passes for $host. The QR shows up here once they approve it.',
                                'declined' => 'Your club didn’t approve this pass. Visitor rates apply if you still play.',
                                'used' => 'Checked in at $host.',
                                'revoked' => 'This pass was cancelled.',
                                _ => 'This pass was for $day.',
                              }, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (ready && cert)
              Container(
                color: Fo.fill,
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: Text(
                  '${p.hostClubName ?? 'The club'} asks for your handicap certificate ${certificateRule == 'always' ? 'on every visit' : 'at weekends'}. Bring it along.',
                  style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A pass in a list: host, day and state; opens the pass.
FoRow reciprocalPassRow(BuildContext context, ReciprocalPass p, {DateTime? now}) {
  final day = DateFormat('EEE d MMM').format(p.playDate);
  final status = ReciprocalText.status(p, now: now);
  return FoRow(
    p.hostClubName ?? 'Partner club',
    leading: FoCrest(p.hostClubName ?? 'Partner club', size: 40, radius: 11, logoUrl: p.hostLogoUrl),
    subtitle: '${p.teeTime == null ? day : '$day · ${p.teeTime}'} · $status',
    semanticLabel: 'Reciprocal pass, ${p.hostClubName}, $day, $status',
    onTap: () => context.push('/reciprocal/pass/${p.id}'),
  );
}

/// The strip under a booking with a pass: the rate, and the pass or the wait.
class ReciprocalPassStrip extends StatelessWidget {
  const ReciprocalPassStrip({super.key, required this.pass});
  final ReciprocalPass pass;

  @override
  Widget build(BuildContext context) {
    final p = pass;
    final pending = p.isPending;
    final ready = p.isApproved;
    final title = ready ? 'Reciprocal pass ready' : (pending ? 'Waiting for ${p.homeClubName ?? 'your club'}' : 'Reciprocal pass ${ReciprocalText.status(p).toLowerCase()}');
    final sub = '${ReciprocalText.kes(p.feeKes)} at the pro shop · ${p.holes} holes';
    return Semantics(
      button: true,
      label: '$title. $sub. Show pass',
      excludeSemantics: true,
      child: FoPress(
        onTap: () => context.push('/reciprocal/pass/${p.id}'),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(color: (ready ? Fo.green : (pending ? Fo.orange : Fo.sec)).withValues(alpha: .12), borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              Icon(ready ? LucideIcons.qrCode : (pending ? LucideIcons.hourglass : LucideIcons.ticketX), size: 22, color: ready ? Fo.green : (pending ? Fo.orange : Fo.sec)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Fo.t(15, weight: FontWeight.w600, height: 20 / 15),
                    ),
                    Text(
                      sub,
                      style: Fo.t(13, color: Fo.sec, height: 18 / 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                ready ? 'Show' : 'View',
                style: Fo.t(15, weight: FontWeight.w600, color: Fo.green),
              ),
              Icon(LucideIcons.chevronRight, size: 16, color: Fo.green),
            ],
          ),
        ),
      ),
    );
  }
}
