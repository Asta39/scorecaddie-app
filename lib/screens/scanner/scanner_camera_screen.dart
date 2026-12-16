import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../providers/scorecard_scanner_provider.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';

/// First step of scanning a paper scorecard: tips for a clean photo, then
/// take one or pick one, check it, and send it to be read.
class ScannerCameraScreen extends ConsumerStatefulWidget {
  const ScannerCameraScreen({super.key});

  @override
  ConsumerState<ScannerCameraScreen> createState() => _ScannerCameraScreenState();
}

class _ScannerCameraScreenState extends ConsumerState<ScannerCameraScreen> {
  static const _faint = ObColor(Color(0xFFC7C7CC), Color(0xFF48484A));
  static const _onAccent = ObColor(Color(0xFFFFFFFF), Color(0xFF0B1A02));

  final ImagePicker _picker = ImagePicker();
  File? _previewFile;

  @override
  void initState() {
    super.initState();
    final scanState = ref.read(scorecardScannerProvider);
    if (scanState.imagePath != null && scanState.imagePath!.isNotEmpty) {
      _previewFile = File(scanState.imagePath!);
    }
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final XFile? image = await _picker.pickImage(source: source, imageQuality: 85, maxWidth: 1600, maxHeight: 1600);
      if (image == null) return;
      final file = File(image.path);
      final bytes = await file.readAsBytes();
      ref.read(scorecardScannerProvider.notifier).setImage(bytes, image.path);
      if (mounted) setState(() => _previewFile = file);
    } catch (e) {
      debugPrint('Error getting scorecard image: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(source == ImageSource.camera
            ? 'Couldn’t open the camera. Check camera access in Settings.'
            : 'Couldn’t open your photos. Check photo access in Settings.'),
      ));
    }
  }

  void _retake() {
    ref.read(scorecardScannerProvider.notifier).clearImage();
    setState(() => _previewFile = null);
  }

  @override
  Widget build(BuildContext context) {
    final course = ref.watch(scorecardScannerProvider).course;
    final hasPhoto = _previewFile != null;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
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
                    padding: const EdgeInsets.fromLTRB(16, kFoTopBarSpace, 16, 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Semantics(header: true, child: Text('Scan a card', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
                          if (course != null) Text(course.name, style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
                        ]),
                      ),
                      const SizedBox(height: 28),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
                        child: hasPhoto ? _photo() : _frame(),
                      ),
                      const SizedBox(height: 28),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(hasPhoto ? 'Check the photo' : 'Photograph the card', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)),
                          const SizedBox(height: 4),
                          Text(
                            hasPhoto
                                ? 'Make sure every score is sharp. Daniel reads each hole and fills in the round for you to check.'
                                : 'Daniel reads each hole and fills in the round for you to check.',
                            style: Fo.t(17, color: Fo.sec, height: 22 / 17),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 28),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                        child: Semantics(header: true, child: Text('For a clean read', style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2))),
                      ),
                      const FoList([
                        FoRow('Lay it flat', tone: FoTone.green, icon: LucideIcons.layers, subtitle: 'On a dark, even surface'),
                        FoRow('Avoid glare', tone: FoTone.orange, icon: LucideIcons.sun, subtitle: 'No shadows or shiny reflections'),
                        FoRow('Fit every column', tone: FoTone.blue, icon: LucideIcons.scan, subtitle: 'Every hole and the totals'),
                      ]),
                    ],
                  ),
                ),
                const FoTopBar(),
              ]),
            ),
            Container(
              color: Ob.bg,
              padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset > 0 ? bottomInset : 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FoPill(
                  label: hasPhoto ? 'Read scores' : 'Take photo',
                  background: Fo.green,
                  foreground: _onAccent,
                  onTap: hasPhoto ? () => context.pushReplacement('/scanner/processing') : () => _pick(ImageSource.camera),
                ),
                const SizedBox(height: 6),
                _textButton(hasPhoto ? 'Use a different photo' : 'Choose from library', hasPhoto ? _retake : () => _pick(ImageSource.gallery)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _textButton(String label, VoidCallback onTap) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: FoPress(
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(child: Text(label, style: Fo.t(17, weight: FontWeight.w600, color: Fo.green))),
          ),
        ),
      );

  /// The empty viewfinder: a dashed card outline, green corner brackets and a camera.
  Widget _frame() => ExcludeSemantics(
        child: Center(
          child: SizedBox(
            width: 322,
            height: 176,
            child: CustomPaint(painter: _FramePainter(dash: _faint, accent: Fo.green)),
          ),
        ),
      );

  Widget _photo() => Semantics(
        image: true,
        label: 'Your scorecard photo',
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(_previewFile!, fit: BoxFit.contain),
          ),
        ),
      );
}

class _FramePainter extends CustomPainter {
  _FramePainter({required this.dash, required this.accent});
  final Color dash;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // Scale the 322×176 drawing to the box.
    canvas.scale(size.width / 322, size.height / 176);

    // Dashed card outline.
    final outline = Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(14, 14, 294, 148), const Radius.circular(12)));
    final dashPaint = Paint()
      ..color = dash
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in outline.computeMetrics()) {
      for (double d = 0; d < m.length; d += 12) {
        canvas.drawPath(m.extractPath(d, (d + 6).clamp(0, m.length)), dashPaint);
      }
    }

    // Corner brackets.
    final bracket = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final pts in const [
      [Offset(4, 26), Offset(4, 4), Offset(26, 4)],
      [Offset(318, 26), Offset(318, 4), Offset(296, 4)],
      [Offset(4, 150), Offset(4, 172), Offset(26, 172)],
      [Offset(318, 150), Offset(318, 172), Offset(296, 172)],
    ]) {
      canvas.drawPath(Path()..addPolygon(pts, false), bracket);
    }

    // Camera in the middle.
    canvas.translate(137, 64);
    final cam = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final body = Path()
      ..moveTo(4, 12)
      ..lineTo(12, 12)
      ..lineTo(16, 6)
      ..lineTo(32, 6)
      ..lineTo(36, 12)
      ..lineTo(44, 12)
      ..arcToPoint(const Offset(48, 16), radius: const Radius.circular(4))
      ..lineTo(48, 40)
      ..arcToPoint(const Offset(44, 44), radius: const Radius.circular(4))
      ..lineTo(4, 44)
      ..arcToPoint(const Offset(0, 40), radius: const Radius.circular(4))
      ..lineTo(0, 16)
      ..arcToPoint(const Offset(4, 12), radius: const Radius.circular(4))
      ..close();
    canvas.drawPath(body, cam);
    canvas.drawCircle(const Offset(24, 27), 8, cam);
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.dash != dash || old.accent != accent;
}
