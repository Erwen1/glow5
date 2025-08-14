// Removed unused imports after refactor
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'services/camera_stream.dart';

class FaceAlignmentState {
  final bool aligned;
  final double score; // 0..1 alignment score
  const FaceAlignmentState({required this.aligned, required this.score});
}

final faceDetectorProvider = Provider<FaceDetector?>((ref) {
  if (kIsWeb) return null; // ML Kit not for web
  return FaceDetector(options: FaceDetectorOptions(
    performanceMode: FaceDetectorMode.accurate,
    enableLandmarks: false,
    enableContours: false,
    enableClassification: false,
  ));
});

final faceAlignmentProvider = StreamProvider.autoDispose<FaceAlignmentState>((ref) async* {
  if (kIsWeb) {
    // No analysis on web
    return;
  }
  final detector = ref.watch(faceDetectorProvider);
  if (detector == null) return;
  final camStream = ref.watch(cameraImageStreamProvider.stream);
  ref.onDispose(() async {
    await detector.close();
  });
  await for (final image in camStream) {
    try {
      final plane = image.planes.first;
      final rotation = InputImageRotation.rotation0deg; // approximate; acceptable for alignment heuristic
      final format = InputImageFormatValue.fromRawValue(image.format.raw) ?? InputImageFormat.nv21;
      final input = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: format,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
      final faces = await detector.processImage(input);
      if (faces.isEmpty) {
        yield const FaceAlignmentState(aligned: false, score: 0);
        continue;
      }
      faces.sort((a, b) => b.boundingBox.size.longestSide.compareTo(a.boundingBox.size.longestSide));
      final f = faces.first;
      final center = Offset(image.width / 2, image.height * 0.42);
      final dx = (f.boundingBox.center.dx - center.dx).abs();
      final dy = (f.boundingBox.center.dy - center.dy).abs();
      final maxDx = image.width * 0.1;
      final maxDy = image.height * 0.12;
      final posScore = (1 - (dx / maxDx).clamp(0, 1)) * (1 - (dy / maxDy).clamp(0, 1));
      final targetW = image.width * 0.78;
      final targetH = image.height * 0.48;
      final sizeScore = (1 - (((f.boundingBox.width - targetW).abs() / targetW).clamp(0, 1) + ((f.boundingBox.height - targetH).abs() / targetH).clamp(0, 1)) / 2);
      final score = (posScore * 0.6 + sizeScore * 0.4).clamp(0, 1).toDouble();
      yield FaceAlignmentState(aligned: score > 0.7, score: score);
    } catch (_) {
      // ignore per-frame errors
    }
  }
});
