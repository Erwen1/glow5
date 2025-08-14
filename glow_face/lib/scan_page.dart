import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'camera_service.dart';
import 'face_alignment_service.dart';
import 'services/camera_stream.dart';
import 'services/landmark_service.dart';
import 'services/quality_service.dart';
import 'services/offline_analyzer.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'services/face_metrics.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'dart:math' as math;

class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key});

  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> {
  DateTime? _alignedSince;
  DateTime? _qualitySince;
  final _quality = QualityService();
  bool _gatePass = false;
  final _offline = OfflineAnalyzer();
  final _picker = ImagePicker();

  Future<void> _runOfflineTest() async {
    try {
  // Load asset bytes and analyze offline.
  final data = await rootBundle.load('imagetest/si_imad.png');
  final result = await _offline.analyzeBytes(data.buffer.asUint8List());
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(result.pass ? 'Test image: PASS' : 'Test image: CHECK'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Yaw: ${result.yaw.toStringAsFixed(1)}°'),
              Text('Pitch: ${result.pitch.toStringAsFixed(1)}°'),
              Text('Eyes open: ${result.eyesOpen.toStringAsFixed(2)}'),
              const SizedBox(height: 8),
              if (result.reasons.isEmpty)
                const Text('All checks passed')
              else ...[
                const Text('Reasons:'),
                for (final r in result.reasons) Text('- $r'),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Offline test failed: $e')));
    }
  }

  Future<void> _pickAndAnalyze() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 2000);
      if (picked == null) return;
      final res = await _offline.analyzeFile(picked.path);
      if (!mounted) return;
      final metrics = FaceMetricsService().compute(res);
      await showDialog(
        context: context,
        builder: (ctx) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Photo analysis', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  _PhotoDebugOverlay(
                    imagePath: picked.path,
                    result: res,
                  ),
                  const SizedBox(height: 12),
                  _ScoreBar(label: 'Facial thirds', value: metrics.facialThirds),
                  _ScoreBar(label: 'Eye spacing', value: metrics.eyeSpacingScore,
                    subtitle: 'IPD ${metrics.interPupilPx.toStringAsFixed(0)}px • ${metrics.eyeSpacingRatio.toStringAsFixed(2)}× eye • ${(metrics.ipdFaceRatio*100).toStringAsFixed(0)}% face'),
                  _ScoreBar(label: 'Canthal tilt', value: metrics.canthalTiltScore),
                  _ScoreBar(label: 'Jawline', value: metrics.jawlineScore),
                  _ScoreBar(label: 'Lips', value: metrics.lipsScore),
                  _ScoreBar(label: 'Cheekbones', value: metrics.cheekbonesScore),
                  _ScoreBar(label: 'Nose', value: metrics.noseScore),
                  _ScoreBar(label: 'Golden ratio', value: metrics.goldenRatioScore),
                  const Divider(),
                  _ScoreBar(label: 'Facial harmony', value: metrics.harmony),
                  _ScoreBar(label: 'Masculinity', value: metrics.masculinity),
                  _ScoreBar(label: 'Face rating', value: metrics.overall),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Pick/Analyze failed: $e')));
    }
  }

  void _checkProceed(bool aligned) {
    final now = DateTime.now();
    if (!aligned) {
      _alignedSince = null;
      return;
    }
    _alignedSince ??= now;
    if (now.difference(_alignedSince!).inMilliseconds > 1200) {
      // Placeholder: show a confirmation
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Aligned! Proceeding...')),
        );
      }
      _alignedSince = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cameraState = ref.watch(cameraServiceProvider);
  final camStream = ref.watch(cameraImageStreamProvider);
    return Scaffold(
  body: cameraState.when(
        data: (controller) {
          if (controller == null || !controller.value.isInitialized) {
            return const Center(child: CircularProgressIndicator());
          }
          final alignment = ref.watch(faceAlignmentProvider);
          alignment.whenData((s) => _checkProceed(s.aligned));
          // Landmarks + Quality
          final landmarksStream = ref.watch(landmarkStreamProvider);
          return Stack(
            fit: StackFit.expand,
            children: [
              CameraPreview(controller),
              Container(
                color: Colors.black.withValues(alpha: 0.2),
              ),
              Positioned(
                top: 44,
                right: 12,
                child: FilledButton.tonal(
                  onPressed: _pickAndAnalyze,
                  child: const Text('Pick Photo'),
                ),
              ),
              // Top status pill
              Positioned(
                top: 48,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: landmarksStream.when(
                      data: (lf) {
                        if (lf == null || !camStream.hasValue) {
                          _gatePass = false;
                          return const Text('Detecting...', style: TextStyle(color: Colors.white));
                        }
                        final img = camStream.value!;
                        final qr = _quality.passGate(
                          minBrightness: 0.35,
                          minBlur: 120,
                          maxYaw: 15,
                          maxPitch: 15,
                          eyesOpenMin: 0.23,
                          image: img,
                          yaw: lf.yaw,
                          pitch: lf.pitch,
                          landmarks: lf.landmarks,
                        );
                        if (!qr.pass) {
                          _qualitySince = null;
                        } else {
                          _qualitySince ??= DateTime.now();
                        }
                        final sustained = qr.pass && _qualitySince != null && DateTime.now().difference(_qualitySince!).inMilliseconds >= 1000;
                        _gatePass = sustained;
                        final label = sustained ? 'Good' : (qr.pass ? 'Fair' : 'Bad');
                        return Text(label, style: TextStyle(color: sustained ? Colors.greenAccent : (qr.pass ? Colors.orangeAccent : Colors.redAccent), fontWeight: FontWeight.w600));
                      },
                      loading: () => const Text('Detecting...', style: TextStyle(color: Colors.white)),
                      error: (_, __) => const Text('Detector error', style: TextStyle(color: Colors.redAccent)),
                    ),
                  ),
                ),
              ),
              Center(
                child: AspectRatio(
                  aspectRatio: 3/4,
                  child: CustomPaint(
                    painter: OvalGuidePainter(
                      color: alignment.when(
                        data: (s) => s.aligned ? Colors.greenAccent : Colors.white,
                        error: (_, __) => Colors.white,
                        loading: () => Colors.white,
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Align(
                alignment: Alignment(0, 0.5),
                child: Text(
                  alignment.maybeWhen(
                    data: (s) => s.aligned ? 'Hold still…' : 'Align your face',
                    orElse: () => 'Align your face',
                  ),
                  style: const TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.bold, shadows: [Shadow(blurRadius: 4, color: Colors.black)]),
                ),
              ),
              const Align(
                alignment: Alignment(0, 0.7),
                child: Text(
                  'Good lighting helps',
                  style: TextStyle(fontSize: 16, color: Colors.white, shadows: [Shadow(blurRadius: 4, color: Colors.black)]),
                ),
              ),
              // Reasons list (bottom-left)
              Positioned(
                left: 16,
                bottom: 100,
                right: 16,
                child: landmarksStream.when(
                  data: (lf) {
                    if (lf == null || camStream.value == null) return const SizedBox.shrink();
                    final img = camStream.value!;
                    final qr = _quality.passGate(
                      minBrightness: 0.35,
                      minBlur: 120,
                      maxYaw: 15,
                      maxPitch: 15,
                      eyesOpenMin: 0.23,
                      image: img,
                      yaw: lf.yaw,
                      pitch: lf.pitch,
                      landmarks: lf.landmarks,
                    );
                    if (qr.reasons.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        for (final r in qr.reasons)
                          Text(r, style: const TextStyle(color: Colors.white, fontSize: 14), textAlign: TextAlign.center),
                      ],
                    );
                  },
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                ),
              ),
              // Capture button
              Positioned(
                bottom: 28,
                left: 0,
                right: 0,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        onPressed: _gatePass ? () {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Captured')));
                        } : null,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                          child: Text('Capture'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _runOfflineTest,
                        child: const Text('Test image'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, color: Colors.redAccent, size: 48),
              const SizedBox(height: 16),
              Text(
                'Camera failed to start',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text('$e', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              const Text('Check permission in Settings and that no other app is using the camera.'),
            ],
          ),
        ),
      ),
    );
  }
}

class OvalGuidePainter extends CustomPainter {
  final Color color;
  OvalGuidePainter({this.color = Colors.white});
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawOval(rect, paint);
    // Center marker
    final center = Offset(size.width / 2, size.height / 2);
  canvas.drawCircle(center, 6, Paint()
    ..color = color.withValues(alpha: 0.9)
    ..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class PhotoOverlay extends StatelessWidget {
  final String imagePath;
  final Rect? bbox; // pixels
  final List<Offset> landmarks; // pixels
  final int imageWidth;
  final int imageHeight;
  const PhotoOverlay({
    super.key,
    required this.imagePath,
    required this.bbox,
    required this.landmarks,
    required this.imageWidth,
    required this.imageHeight,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: imageWidth > 0 && imageHeight > 0 ? imageWidth / imageHeight : 1,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            imagePath.startsWith('imagetest/') ? imagePath : '',
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Image.file(
              File(imagePath),
              fit: BoxFit.contain,
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              // Map image pixels to canvas: since AspectRatio matches the image,
              // the painted area equals constraints.maxWidth/Height.
              final sx = constraints.maxWidth / (imageWidth == 0 ? constraints.maxWidth : imageWidth.toDouble());
              final sy = constraints.maxHeight / (imageHeight == 0 ? constraints.maxHeight : imageHeight.toDouble());
              final scaledPts = landmarks.map((p) => Offset(p.dx * sx, p.dy * sy)).toList();
              Rect? scaledBox;
              if (bbox != null) {
                scaledBox = Rect.fromLTWH(bbox!.left * sx, bbox!.top * sy, bbox!.width * sx, bbox!.height * sy);
              }
              return CustomPaint(
                painter: _LandmarkPainter(
                  bbox: scaledBox,
                  landmarks: scaledPts,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _LandmarkPainter extends CustomPainter {
  final Rect? bbox;
  final List<Offset> landmarks;
  _LandmarkPainter({this.bbox, required this.landmarks});

  @override
  void paint(Canvas canvas, Size size) {
    final paintBox = Paint()
      ..color = Colors.greenAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final paintPoint = Paint()
      ..color = Colors.redAccent
      ..style = PaintingStyle.fill;

    // The PhotoOverlay parent uses AspectRatio matching the image, so the
    // image fills the canvas with a uniform scale. Map pixel coords directly.
    // We need the image dimensions to scale, but here we assume the canvas
    // already matches the image pixel grid proportionally (handled above).
    // We'll infer scale factors by comparing max landmark/bbox coords; but a
    // better approach is to pass image dims; to keep painter generic, landmarks
    // and bbox are expected to be in canvas space already by the caller.

    // Draw landmarks (already in pixel space scaled by PhotoOverlay before).
    for (final p in landmarks) {
      canvas.drawCircle(p, 2.2, paintPoint);
    }
    if (bbox != null) {
      canvas.drawRect(bbox!, paintBox);
    }
  }

  @override
  bool shouldRepaint(covariant _LandmarkPainter oldDelegate) => true;
}

class _PhotoDebugOverlay extends StatelessWidget {
  final String imagePath;
  final OfflineAnalysisResult result;
  const _PhotoDebugOverlay({required this.imagePath, required this.result});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: result.imageWidth / result.imageHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.file(File(imagePath), fit: BoxFit.contain),
          LayoutBuilder(
            builder: (context, c) {
              final sx = c.maxWidth / result.imageWidth;
              final sy = c.maxHeight / result.imageHeight;
              Rect? box;
              final b = result.bbox;
              if (b != null) {
                box = Rect.fromLTWH(b.left * sx, b.top * sy, b.width * sx, b.height * sy);
              }
              // Scale contours
              final Map<FaceContourType, List<Offset>> scaledContours = {};
              result.contoursPx.forEach((k, v) {
                scaledContours[k] = [for (final p in v) Offset(p.dx * sx, p.dy * sy)];
              });
              final Map<FaceLandmarkType, Offset> scaledLandmarks = {
                for (final e in result.namedLandmarksPx.entries)
                  e.key: Offset(e.value.dx * sx, e.value.dy * sy)
              };
              return CustomPaint(
                painter: _DebugPainter(
                  bbox: box,
                  contours: scaledContours,
                  landmarks: scaledLandmarks,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DebugPainter extends CustomPainter {
  final Rect? bbox;
  final Map<FaceContourType, List<Offset>> contours;
  final Map<FaceLandmarkType, Offset> landmarks;
  _DebugPainter({this.bbox, required this.contours, required this.landmarks});

  @override
  void paint(Canvas canvas, Size size) {
    final pBox = Paint()
      ..color = Colors.greenAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    if (bbox != null) canvas.drawRect(bbox!, pBox);

    Paint pLine(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    // Draw face contour, eyebrows, lips, nose, eyes
    void drawPath(List<Offset> pts, Color c) {
      if (pts.length < 2) return;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, pLine(c));
      for (final p in pts) {
        canvas.drawCircle(p, 1.8, Paint()..color = c);
      }
    }

    // Draw contours by type with colors
    for (final entry in contours.entries) {
      final k = entry.key;
      final pts = entry.value;
      Color c = Colors.white70;
      if (k == FaceContourType.face) c = Colors.orangeAccent;
      else if (k.toString().contains('eyebrow')) c = Colors.amberAccent;
      else if (k.toString().contains('eye')) c = Colors.cyanAccent;
      else if (k.toString().contains('nose')) c = Colors.limeAccent;
      else if (k.toString().contains('lip')) c = Colors.pinkAccent;
      drawPath(pts, c);
    }

    // Facial thirds markers using bbox
    if (bbox != null) {
      final top = bbox!.top;
      final h = bbox!.height;
      final l = bbox!.left;
      final r = bbox!.right;
      for (int i = 1; i <= 2; i++) {
        final y = top + h * (i / 3);
        canvas.drawLine(Offset(l, y), Offset(r, y), pLine(Colors.white38));
        // label
        final tp = TextPainter(text: TextSpan(text: i == 1 ? '1/3' : '2/3', style: const TextStyle(color: Colors.white70, fontSize: 10)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, Offset(r + 4, y - 6));
      }
    }

    // Eye spacing (inter-pupil) line and label
    Offset? leye = landmarks[FaceLandmarkType.leftEye];
    Offset? reye = landmarks[FaceLandmarkType.rightEye];
    leye ??= _avg(contours[FaceContourType.leftEye] ?? const []);
    reye ??= _avg(contours[FaceContourType.rightEye] ?? const []);
    if (leye != null && reye != null) {
      canvas.drawLine(leye, reye, pLine(Colors.cyanAccent));
      final d = (leye - reye).distance;
      final tp = TextPainter(text: TextSpan(text: d.toStringAsFixed(0), style: const TextStyle(color: Colors.cyanAccent, fontSize: 10)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, (leye + reye) / 2 + const Offset(4, -12));
    }

    // Canthal tilt on left eye (outer->inner corner)
    final leftPts = contours[FaceContourType.leftEye] ?? const [];
    if (leftPts.length >= 2) {
      final inner = _maxX(leftPts)!;
      final outer = _minX(leftPts)!;
      canvas.drawLine(outer, inner, pLine(Colors.lightBlueAccent));
      final dx = inner.dx - outer.dx;
      final dy = inner.dy - outer.dy;
      final deg = (180 / 3.141592653589793) * (dy == 0 && dx == 0 ? 0 : (dy).atan2(dx));
      final tp = TextPainter(text: TextSpan(text: '${deg.toStringAsFixed(0)}°', style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 10)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, inner + const Offset(4, -10));
    }
  }

  @override
  bool shouldRepaint(covariant _DebugPainter oldDelegate) => true;
}

// Small helpers for painter only
Offset? _avg(List<Offset> pts) => pts.isEmpty
    ? null
    : Offset(
        pts.map((e) => e.dx).reduce((a, b) => a + b) / pts.length,
        pts.map((e) => e.dy).reduce((a, b) => a + b) / pts.length,
      );
Offset? _minX(List<Offset> pts) => pts.isEmpty ? null : pts.reduce((a, b) => a.dx < b.dx ? a : b);
Offset? _maxX(List<Offset> pts) => pts.isEmpty ? null : pts.reduce((a, b) => a.dx > b.dx ? a : b);
extension on double { double atan2(double x) => math.atan2(this, x); }

class _ScoreBar extends StatefulWidget {
  final String label;
  final double value; // 0..100
  final String? subtitle;
  const _ScoreBar({required this.label, required this.value, this.subtitle});

  @override
  State<_ScoreBar> createState() => _ScoreBarState();
}

class _ScoreBarState extends State<_ScoreBar> with SingleTickerProviderStateMixin {
  late AnimationController _c;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _anim = Tween<double>(begin: 0, end: widget.value.clamp(0, 100)).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));
    _c.forward();
  }

  @override
  void didUpdateWidget(covariant _ScoreBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _anim = Tween<double>(begin: 0, end: widget.value.clamp(0, 100)).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));
      _c
        ..reset()
        ..forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(widget.label),
              AnimatedBuilder(
                animation: _anim,
                builder: (_, __) => Text('${_anim.value.toStringAsFixed(0)}/100'),
              ),
            ],
          ),
          if (widget.subtitle != null) ...[
            const SizedBox(height: 2),
            Text(widget.subtitle!, style: const TextStyle(fontSize: 11, color: Colors.black54)),
          ],
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) => AnimatedBuilder(
              animation: _anim,
              builder: (_, __) => Stack(
                children: [
                  Container(height: 8, width: constraints.maxWidth, decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(6))),
                  Container(height: 8, width: constraints.maxWidth * (_anim.value / 100), decoration: BoxDecoration(color: Colors.lightBlueAccent, borderRadius: BorderRadius.circular(6))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
