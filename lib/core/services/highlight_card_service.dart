import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../widgets/top_notification.dart';

final highlightCardServiceProvider = Provider((ref) => HighlightCardService());

class HighlightCardService {
  final ScreenshotController _screenshotController = ScreenshotController();

  ScreenshotController get controller => _screenshotController;

  Future<void> shareHighlight({
    required Widget cardWidget,
    required BuildContext context,
    String? text,
    String? subject,
  }) async {
    try {
      // 1. Capture the card at the Stories size, 1080 × 1920. Without a
      // target size the capture lays the card out at the phone's screen size
      // and letterboxes it into a small image.
      final Uint8List imageBytes = await _screenshotController.captureFromWidget(
        Material(
          color: Colors.transparent,
          child: cardWidget,
        ),
        delay: const Duration(milliseconds: 500),
        context: context,
        pixelRatio: 1.0,
        targetSize: const Size(1080, 1920),
      );

      // 2. Save to temporary directory
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/scorecaddie_highlight_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(imageBytes);

      // 3. Share using share_plus. iOS refuses to open the share sheet
      // without a non-empty anchor inside the screen.
      final xFile = XFile(file.path);
      Rect? origin;
      if (context.mounted) {
        final box = context.findRenderObject();
        if (box is RenderBox && box.hasSize && !box.size.isEmpty) origin = box.localToGlobal(Offset.zero) & box.size;
      }
      origin ??= const Rect.fromLTWH(0, 0, 1, 1);
      await Share.shareXFiles(
        [xFile],
        text: text ?? 'Check out my latest golf round on ScoreCaddie! 🏌️‍♂️⛳',
        subject: subject ?? 'ScoreCaddie Highlight',
        sharePositionOrigin: origin,
      );
    } catch (e) {
      debugPrint('Error sharing highlight: $e');
      if (context.mounted) {
        TopNotification.showError(context, 'Error sharing highlight: $e');
      }
    }
  }
}
