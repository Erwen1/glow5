import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

class QualityMetrics {
  final double brightness; // 0..1
  final double blur; // variance
  final double yaw;
  final double pitch;
  final double eyesOpen;
  QualityMetrics({required this.brightness, required this.blur, required this.yaw, required this.pitch, required this.eyesOpen});
}

class QualityResult {
  final bool pass;
  final List<String> reasons;
  final QualityMetrics metrics;
  QualityResult({required this.pass, required this.reasons, required this.metrics});
}

class QualityService {
  double brightnessScore(CameraImage image) {
    // Approx luminance from Y plane
    if (image.planes.isEmpty) return 0;
    final y = image.planes.first.bytes;
    double sum = 0;
    for (int i = 0; i < y.length; i += 10) { // subsample for speed
      sum += y[i];
    }
    final avg = sum / (y.length / 10);
    return (avg / 255.0).clamp(0, 1).toDouble();
  }

  double blurScore(CameraImage image) {
    // Simple gradient magnitude variance proxy (not true Laplacian, but correlated)
    final yPlane = image.planes.first;
    final w = yPlane.width ?? image.width;
    final h = yPlane.height ?? image.height;
    final bytes = yPlane.bytes;
    double acc = 0;
    double acc2 = 0;
    int count = 0;
    for (int y = 1; y < h - 1; y += 4) {
      for (int x = 1; x < w - 1; x += 4) {
        final i = y * yPlane.bytesPerRow + x;
        final gx = bytes[i + 1] - bytes[i - 1];
        final gy = bytes[i + yPlane.bytesPerRow] - bytes[i - yPlane.bytesPerRow];
        final g2 = (gx * gx + gy * gy).toDouble();
        acc += g2;
        acc2 += g2 * g2;
        count++;
      }
    }
    if (count == 0) return 0;
    final mean = acc / count;
    final varg = acc2 / count - mean * mean;
    return varg; // higher is sharper
  }

  double eyesOpenRatio(List<Offset> landmarks) {
  // EAR proxy: vertical spread relative to horizontal spread
  if (landmarks.length < 2) return 0.5;
  final xs = landmarks.map((e) => e.dx).toList()..sort();
  final ys = landmarks.map((e) => e.dy).toList()..sort();
  final spreadX = xs.last - xs.first;
  final spreadY = ys.last - ys.first;
  if (spreadX.abs() < 1e-6) return 0.5;
  return (spreadY / spreadX).clamp(0.0, 1.0);
  }

  QualityResult passGate({
    required double minBrightness,
    required double minBlur,
    required double maxYaw,
    required double maxPitch,
    required double eyesOpenMin,
    required CameraImage image,
    required double yaw,
    required double pitch,
    required List<Offset> landmarks,
  }) {
    final b = brightnessScore(image);
    final blur = blurScore(image);
    final ear = eyesOpenRatio(landmarks);
    final reasons = <String>[];
    if (b < minBrightness) reasons.add('Lighting too low');
    if (blur < minBlur) reasons.add('Image too blurry');
    if (yaw.abs() > maxYaw) reasons.add('Turn to face forward');
    if (pitch.abs() > maxPitch) reasons.add('Keep your head level');
    if (ear < eyesOpenMin) reasons.add('Open your eyes');
    final ok = reasons.isEmpty;
    return QualityResult(
      pass: ok,
      reasons: reasons,
      metrics: QualityMetrics(brightness: b, blur: blur, yaw: yaw, pitch: pitch, eyesOpen: ear),
    );
  }
}
