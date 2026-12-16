import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/config/app_config.dart';
import '../../core/database/database.dart' as db;
import '../../providers/app_providers.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/profile_image.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

const _sel = ObColor(Color(0xFF000000), Color(0xFFFFFFFF));
const _selFg = ObColor(Color(0xFFFFFFFF), Color(0xFF000000));

/// The crop circle's diameter and the frame around it.
const double _ring = 300;
const double _frameH = 430;

/// Take or choose a photo, move and scale it inside the circle, and see
/// how it looks at the sizes the app uses before saving.
class ProfilePhotoScreen extends ConsumerStatefulWidget {
  const ProfilePhotoScreen({super.key});

  @override
  ConsumerState<ProfilePhotoScreen> createState() => _ProfilePhotoScreenState();
}

class _ProfilePhotoScreenState extends ConsumerState<ProfilePhotoScreen> {
  ui.Image? _image;
  double _zoom = 1, _zoom0 = 1;
  Offset _offset = Offset.zero, _offset0 = Offset.zero, _focal0 = Offset.zero;
  bool _saving = false;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  /// Scale that makes the photo's short side fill the circle.
  double get _base => _image == null ? 1 : _ring / math.min(_image!.width, _image!.height);
  Size get _shown => _image == null ? Size.zero : Size(_image!.width * _base * _zoom, _image!.height * _base * _zoom);

  /// Keep the circle covered: the photo can't be dragged past its edge.
  Offset _clamp(Offset o) {
    final s = _shown;
    final mx = math.max(0.0, (s.width - _ring) / 2), my = math.max(0.0, (s.height - _ring) / 2);
    return Offset(o.dx.clamp(-mx, mx), o.dy.clamp(-my, my));
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, maxHeight: 2000, imageQuality: 92);
      if (file == null) return;
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() {
        _image?.dispose();
        _image = frame.image;
        _zoom = 1;
        _offset = Offset.zero;
      });
    } catch (e) {
      debugPrint('Profile photo pick: $e');
      if (mounted) {
        TopNotification.showError(
            context, source == ImageSource.camera ? 'The camera isn’t available. Choose from photos instead.' : 'Couldn’t open that photo. Try another.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).valueOrNull;
    final name = (profile?.name.trim().isNotEmpty ?? false) ? profile!.name.trim() : 'Golfer';
    final current = profile?.avatarUrl;
    final hasCurrent = current != null && current.isNotEmpty;
    final width = MediaQuery.sizeOf(context).width;

    return Stack(children: [
      FoPage(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text('Profile photo', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
              Text(_image == null ? 'Take or choose a photo' : 'Move and scale', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
            ]),
          ),
          const SizedBox(height: 24),
          // Full bleed: the page pads 16 each side.
          SizedBox(
            height: _frameH,
            child: OverflowBox(maxWidth: width, minWidth: width, child: _frame(width, name, current)),
          ),
          const SizedBox(height: 24),
          _heading(FoTone.green, LucideIcons.eye, 'How it looks'),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
            decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
            child: Row(children: [
              for (final (size, label) in const [(64.0, 'Your profile'), (44.0, 'Leaderboards'), (32.0, 'Friends')])
                Expanded(
                  child: Column(children: [
                    SizedBox(height: 64, child: Center(child: _preview(size, name, current))),
                    const SizedBox(height: 8),
                    Text(label, style: Fo.t(13, color: Fo.sec, height: 18 / 13)),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 24),
          FoList([
            FoRow('Take a photo', tone: FoTone.blue, icon: LucideIcons.camera, onTap: () => _pick(ImageSource.camera)),
            FoRow('Choose from photos', tone: FoTone.green, icon: LucideIcons.images, onTap: () => _pick(ImageSource.gallery)),
            if (hasCurrent)
              FoRow('Remove photo',
                  tone: FoTone.pink,
                  icon: LucideIcons.trash2,
                  subtitle: 'Your initials show instead',
                  trailing: const SizedBox.shrink(),
                  onTap: _remove),
          ]),
          const SizedBox(height: 24),
          FoPill(
            label: _saving ? 'Saving…' : 'Use this photo',
            background: _image != null ? _sel : Fo.fill,
            foreground: _image != null ? _selFg : Fo.sec,
            height: 52,
            onTap: _image != null && !_saving ? _save : null,
          ),
        ],
      ),
      if (_saving) const Positioned.fill(child: ColoredBox(color: Color(0x33000000))),
    ]);
  }

  Widget _frame(double width, String name, String? current) {
    final centre = Offset(width / 2, _frameH / 2);
    final photo = _image == null
        ? Positioned(
            left: centre.dx - _ring / 2,
            top: centre.dy - _ring / 2,
            child: _placeholder(_ring, name, current),
          )
        : Positioned(
            left: centre.dx - _shown.width / 2 + _offset.dx,
            top: centre.dy - _shown.height / 2 + _offset.dy,
            width: _shown.width,
            height: _shown.height,
            child: RawImage(image: _image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          );
    return Semantics(
      label: _image == null ? 'Photo frame. Take or choose a photo to start.' : 'Photo frame. Pinch to zoom, drag to move.',
      child: RawGestureDetector(
        // Claims the gesture at once, so dragging the photo doesn't scroll the page.
        gestures: {
          _EagerScale: GestureRecognizerFactoryWithHandlers<_EagerScale>(
            _EagerScale.new,
            (r) => r
              ..onStart = (d) {
                _zoom0 = _zoom;
                _offset0 = _offset;
                _focal0 = d.localFocalPoint;
              }
              ..onUpdate = (d) {
                if (_image == null) return;
                setState(() {
                  _zoom = (_zoom0 * d.scale).clamp(1.0, 5.0);
                  _offset = _clamp(_offset0 * (_zoom / _zoom0) + (d.localFocalPoint - _focal0));
                });
              },
          ),
        },
        child: ClipRect(
          child: ColoredBox(
            color: Colors.black,
            child: Stack(children: [
              photo,
              Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _MaskPainter(centre)))),
              Positioned(
                left: 0,
                right: 0,
                top: centre.dy + _ring / 2 - 30,
                child: IgnorePointer(
                  child: Text(
                    _image == null ? 'Choose a photo below' : 'Pinch to zoom · drag to move',
                    textAlign: TextAlign.center,
                    style: Fo.t(13, weight: FontWeight.w600, color: const Color(0xD9FFFFFF)),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// The current photo, or initials on the avatar gradient.
  Widget _placeholder(double size, String name, String? current) {
    if (current != null && current.isNotEmpty) return ProfileImage(url: current, name: name, size: size, isCircle: true);
    final parts = name.split(RegExp(r'\s+'));
    final initials = (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: FoTone.green.gradient),
      child: Text(initials, style: Fo.t(size * 0.36, weight: FontWeight.w700, color: Colors.white)),
    );
  }

  /// The crop as it will look at [size]: the same move and scale, shrunk.
  Widget _preview(double size, String name, String? current) {
    if (_image == null) return _placeholder(size, name, current);
    final k = size / _ring;
    final s = _shown * k;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(clipBehavior: Clip.hardEdge, children: [
          Positioned(
            left: size / 2 - s.width / 2 + _offset.dx * k,
            top: size / 2 - s.height / 2 + _offset.dy * k,
            width: s.width,
            height: s.height,
            child: RawImage(image: _image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ),
        ]),
      ),
    );
  }

  Widget _heading(FoTone tone, IconData icon, String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(children: [
          FoTile(tone, icon),
          const SizedBox(width: 8),
          Expanded(child: Semantics(header: true, child: Text(title, style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -0.2)))),
        ]),
      );

  /// Draws the circle's contents into a 512px square and saves it as a JPEG.
  Future<File> _render() async {
    const out = 512.0;
    const k = out / _ring;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    final s = _shown * k;
    final dst = Rect.fromLTWH(out / 2 - s.width / 2 + _offset.dx * k, out / 2 - s.height / 2 + _offset.dy * k, s.width, s.height);
    canvas.drawImageRect(
      _image!,
      Rect.fromLTWH(0, 0, _image!.width.toDouble(), _image!.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
    final square = await rec.endRecording().toImage(out.toInt(), out.toInt());
    final rgba = await square.toByteData(format: ui.ImageByteFormat.rawRgba);
    square.dispose();
    final jpg = img.encodeJpg(
      img.Image.fromBytes(width: out.toInt(), height: out.toInt(), bytes: rgba!.buffer, numChannels: 4),
      quality: 88,
    );
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg').writeAsBytes(jpg);
  }

  Future<void> _save() async {
    if (AppConfig.demoMode) {
      // The demo account is a real account wearing a made-up name.
      TopNotification.showSuccess(context, 'Demo account: nothing was saved');
      context.pop();
      return;
    }
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      final file = await _render();
      await ref.read(profileServiceProvider).updateProfile(user.uid, db.UserProfilesCompanion(avatarUrl: drift.Value(file.path)));
      ref.invalidate(userProfileProvider);
      if (!mounted) return;
      TopNotification.showSuccess(context, 'Photo updated');
      context.pop();
    } catch (e) {
      debugPrint('Profile photo save: $e');
      if (mounted) TopNotification.showError(context, 'Couldn’t save your photo. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FoSheet(
        title: 'Remove your photo?',
        subtitle: 'Your initials show instead.',
        footer: Row(children: [
          Expanded(child: FoPill(label: 'Cancel', background: Fo.fill, foreground: Ob.cream, onTap: () => Navigator.pop(ctx, false))),
          const SizedBox(width: 10),
          Expanded(child: FoPill(label: 'Remove', background: Fo.destructive, foreground: Colors.white, onTap: () => Navigator.pop(ctx, true))),
        ]),
        children: const [],
      ),
    );
    if (ok != true || !mounted) return;
    if (AppConfig.demoMode) {
      TopNotification.showSuccess(context, 'Demo account: nothing was saved');
      return;
    }
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(profileServiceProvider).updateProfile(user.uid, const db.UserProfilesCompanion(avatarUrl: drift.Value(null)));
      ref.invalidate(userProfileProvider);
      if (!mounted) return;
      HapticFeedback.lightImpact();
      TopNotification.showSuccess(context, 'Photo removed');
      context.pop();
    } catch (e) {
      debugPrint('Profile photo remove: $e');
      if (mounted) TopNotification.showError(context, 'Couldn’t remove your photo. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

/// Wins the gesture arena on touch-down, ahead of the page's scroll.
class _EagerScale extends ScaleGestureRecognizer {
  _EagerScale() : super();

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// Darkens everything outside the circle and draws its white ring.
class _MaskPainter extends CustomPainter {
  _MaskPainter(this.centre);
  final Offset centre;

  @override
  void paint(Canvas canvas, Size size) {
    final circle = Rect.fromCircle(center: centre, radius: _ring / 2);
    final shade = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addOval(circle));
    canvas.drawPath(shade, Paint()..color = const Color(0x9E000000));
    canvas.drawOval(
      circle.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xE6FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_MaskPainter old) => old.centre != centre;
}
