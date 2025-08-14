import 'dart:math' as math;
import 'dart:io';
import 'package:image/image.dart' as img;
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'offline_analyzer.dart';

class FaceMetrics {
  final double facialThirds; // 0..100
  final double canthalTiltDeg; // degrees
  final double canthalTiltScore; // 0..100
  final double eyebrowThickness; // normalized (eye widths)
  final double eyebrowThicknessScore; // 0..100
  final double eyeSpacingRatio; // inter-pupil / avg eye width
  final double eyeSpacingScore; // 0..100
  final double interPupilPx; // pixels
  final double ipdFaceRatio; // inter-pupil / face width
  final double midfaceScore; // 0..100
  final double jawlineScore; // 0..100
  final double lipsScore; // 0..100
  final double cheekbonesScore; // 0..100
  final double noseScore; // 0..100
  final double goldenRatioScore; // 0..100
  final double masculinity; // 0..100
  final double harmony; // 0..100
  final double overall; // 0..100

  const FaceMetrics({
    required this.facialThirds,
    required this.canthalTiltDeg,
    required this.canthalTiltScore,
    required this.eyebrowThickness,
    required this.eyebrowThicknessScore,
    required this.eyeSpacingRatio,
    required this.eyeSpacingScore,
  required this.interPupilPx,
  required this.ipdFaceRatio,
    required this.midfaceScore,
    required this.jawlineScore,
    required this.lipsScore,
    required this.cheekbonesScore,
    required this.noseScore,
    required this.goldenRatioScore,
    required this.masculinity,
    required this.harmony,
    required this.overall,
  });
}

class FaceMetricsService {
  FaceMetrics compute(OfflineAnalysisResult r) {
    final lm = r.namedLandmarksPx;
    final ct = r.contoursPx;
    final faceBox = r.bbox ?? Rect.fromLTWH(0, 0, r.imageWidth.toDouble(), r.imageHeight.toDouble());

    double _dist(Offset a, Offset b) => (a - b).distance;
    Offset? _lm(FaceLandmarkType t) => lm[t];
    List<Offset> _cont(FaceContourType t) => ct[t] ?? const [];

    final leyeC = _lm(FaceLandmarkType.leftEye) ?? _avg(_cont(FaceContourType.leftEye));
    final reyeC = _lm(FaceLandmarkType.rightEye) ?? _avg(_cont(FaceContourType.rightEye));
    double leyeWidth = _spanX(_cont(FaceContourType.leftEye));
    double reyeWidth = _spanX(_cont(FaceContourType.rightEye));
    double eyeWidth = _safeAvg([leyeWidth, reyeWidth]);
    double interPupil = (leyeC != null && reyeC != null) ? _dist(leyeC, reyeC) : 0.0;
    // Fallbacks when contours/landmarks are missing
    if (eyeWidth <= 0) {
      // Approximate average eye width as ~1/5.5 of face width
      eyeWidth = faceBox.width / 5.5;
    }
    if (interPupil <= 0) {
      // Approximate IPD as ~0.35 of face width
      interPupil = faceBox.width * 0.35;
    }

  final eyeSpacingRatio = eyeWidth > 0 ? interPupil / eyeWidth : 0.0;
  // Score using eye-width normalization (ideal ~1.0)
  final scoreEyeWidth = _ratioScore(eyeSpacingRatio, target: 1.0, tol: 0.5);
  // Backup scoring using face-width normalization (classic five-eye rule: IPD ~ 0.3–0.35 of face width)
  final ipdFaceRatio = faceBox.width == 0 ? 0.0 : interPupil / faceBox.width;
  final scoreFaceWidth = _ratioScore(ipdFaceRatio, target: 0.32, tol: 0.18);
  final eyeSpacingScore = math.max(scoreEyeWidth, scoreFaceWidth);

    final leftEyePts = _cont(FaceContourType.leftEye);
    final innerLeft = _maxX(leftEyePts);
    final outerLeft = _minX(leftEyePts);
    double canthalDeg = 0;
    if (innerLeft != null && outerLeft != null) {
      final dx = (innerLeft.dx - outerLeft.dx);
      final dy = (innerLeft.dy - outerLeft.dy);
      canthalDeg = math.atan2(dy, dx) * 180 / math.pi;
    }
    final canthalTiltScore = _ratioScore(canthalDeg, target: 5, tol: 10);

    double browThickPx = _browThicknessPx(ct);
    final eyebrowThickness = eyeWidth > 0 ? (browThickPx / eyeWidth) : 0.0;
    final eyebrowThicknessScore = _ratioScore(eyebrowThickness, target: 0.2, tol: 0.2);

    final thirdsScore = _thirdsScore(ct, faceBox);
    final midfaceScore = _midfaceScore(ct, faceBox);
    final jawlineScore = _jawlineScore(ct);
    final lipsScore = _lipsScore(ct, faceBox.width);
    final cheekbonesScore = _cheekbonesScore(ct);
    final noseScore = _noseScore(lm, ct, eyeWidth, faceBox.height);

    final hw = faceBox.height / (faceBox.width == 0 ? 1 : faceBox.width);
    final mouthWidth = _spanX(_cont(FaceContourType.upperLipTop) + _cont(FaceContourType.lowerLipBottom));
    final phi1 = _phiScore(hw);
    final phi2 = mouthWidth > 0 ? _phiScore(faceBox.width / mouthWidth) : 0.0;
    final golden = (phi1 + phi2) * 50;

    final canthalNeutral = _ratioScore(canthalDeg, target: 0, tol: 8);
    // Favor thicker brows for masculinity (monotonic). Normalize 0.10..0.35 eye-widths
    final browThickFavor = ((eyebrowThickness - 0.10) / (0.35 - 0.10)).clamp(0.0, 1.0);
    // Beard boost based on darkness in the lower face band
    final beardBoost = _beardDarknessScore(r);
    final masculinity = _weighted([
      (jawlineScore, 0.45),
      (canthalNeutral * 100, 0.2),
      (browThickFavor * 100, 0.2),
      (beardBoost * 100, 0.15),
    ]);

    final harmony = _weighted([
      (thirdsScore, 0.25),
      (eyeSpacingScore * 100, 0.15),
      (midfaceScore, 0.15),
      (noseScore, 0.15),
      (lipsScore, 0.1),
      (cheekbonesScore, 0.1),
      (golden, 0.1),
    ]);

    final overall = _weighted([
      (harmony, 0.6),
      (masculinity, 0.2),
      (golden, 0.2),
    ]);

    return FaceMetrics(
      facialThirds: thirdsScore,
      canthalTiltDeg: canthalDeg,
      canthalTiltScore: canthalTiltScore * 100,
      eyebrowThickness: eyebrowThickness,
      eyebrowThicknessScore: eyebrowThicknessScore * 100,
      eyeSpacingRatio: eyeSpacingRatio,
  eyeSpacingScore: eyeSpacingScore * 100,
  interPupilPx: interPupil,
  ipdFaceRatio: ipdFaceRatio,
      midfaceScore: midfaceScore,
      jawlineScore: jawlineScore,
      lipsScore: lipsScore,
      cheekbonesScore: cheekbonesScore,
      noseScore: noseScore,
      goldenRatioScore: golden,
      masculinity: masculinity,
      harmony: harmony,
      overall: overall,
    );
  }

  // Helpers
  double _safeAvg(List<double> v) => v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  double _spanX(List<Offset> pts) {
    if (pts.isEmpty) return 0;
    double minX = double.infinity, maxX = -double.infinity;
    for (final p in pts) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
    }
    return (maxX - minX).abs();
  }
  Offset? _minX(List<Offset> pts) => pts.isEmpty ? null : pts.reduce((a, b) => a.dx < b.dx ? a : b);
  Offset? _maxX(List<Offset> pts) => pts.isEmpty ? null : pts.reduce((a, b) => a.dx > b.dx ? a : b);
  Offset? _avg(List<Offset> pts) => pts.isEmpty
      ? null
      : Offset(
          pts.map((e) => e.dx).reduce((a, b) => a + b) / pts.length,
          pts.map((e) => e.dy).reduce((a, b) => a + b) / pts.length,
        );

  double _ratioScore(double value, {required double target, required double tol}) {
    final d = (value - target).abs();
    final s = (1 - (d / tol)).clamp(0.0, 1.0);
    return s;
  }
  double _phiScore(double ratio) {
    const phi = 1.61803398875;
    return _ratioScore(ratio, target: phi, tol: phi * 0.5);
  }
  double _weighted(List<(double, double)> pairs) {
    double wsum = 0, vsum = 0;
    for (final (v, w) in pairs) {
      vsum += v * w;
      wsum += w;
    }
    return wsum == 0 ? 0 : vsum / wsum;
  }

  double _thirdsScore(Map<FaceContourType, List<Offset>> ct, Rect face) {
    final facePts = ct[FaceContourType.face] ?? const [];
    if (facePts.isEmpty) return 0;
    double minY = double.infinity, maxY = -double.infinity;
    for (final p in facePts) {
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    final eyebrows = [
      ...?ct[FaceContourType.leftEyebrowBottom],
      ...?ct[FaceContourType.rightEyebrowBottom],
    ];
    final browY = eyebrows.isNotEmpty
        ? eyebrows.map((e) => e.dy).reduce((a, b) => a + b) / eyebrows.length
        : minY + (maxY - minY) * 0.27;
    final nb = ct[FaceContourType.noseBottom] ?? const [];
    final noseBaseY = nb.isNotEmpty ? nb.map((e) => e.dy).reduce((a, b) => a + b) / nb.length : minY + (maxY - minY) * 0.63;
    final chinY = maxY;
    final a = (browY - minY).abs();
    final b = (noseBaseY - browY).abs();
    final c = (chinY - noseBaseY).abs();
    final avg = (a + b + c) / 3.0;
    final dev = (a - avg).abs() + (b - avg).abs() + (c - avg).abs();
    final norm = (dev / (3 * (avg == 0 ? 1 : avg))).clamp(0.0, 1.0);
    return (1 - norm) * 100;
  }

  double _midfaceScore(Map<FaceContourType, List<Offset>> ct, Rect face) {
    final facePts = ct[FaceContourType.face] ?? const [];
    if (facePts.isEmpty) return 0;
    final minY = facePts.map((e) => e.dy).reduce(math.min);
    final maxY = facePts.map((e) => e.dy).reduce(math.max);
    final height = (maxY - minY).abs();
    final eyebrows = [
      ...?ct[FaceContourType.leftEyebrowBottom],
      ...?ct[FaceContourType.rightEyebrowBottom],
    ];
    final browY = eyebrows.isNotEmpty
        ? eyebrows.map((e) => e.dy).reduce((a, b) => a + b) / eyebrows.length
        : minY + height * 0.27;
    final noseBase = ct[FaceContourType.noseBottom] ?? const [];
    final noseBaseY = noseBase.isNotEmpty
        ? noseBase.map((e) => e.dy).reduce((a, b) => a + b) / noseBase.length
        : minY + height * 0.63;
    final mid = (noseBaseY - browY).abs() / (height == 0 ? 1 : height);
    return _ratioScore(mid, target: 1 / 3, tol: 0.15) * 100;
  }

  double _jawlineScore(Map<FaceContourType, List<Offset>> ct) {
    final face = ct[FaceContourType.face] ?? const [];
    if (face.length < 8) return 0;
    final lower = face.skip((face.length * 0.55).floor()).toList();
    if (lower.length < 4) return 0;
    double total = 0, changes = 0;
    for (int i = 2; i < lower.length; i++) {
      final a = lower[i - 2];
      final b = lower[i - 1];
      final c = lower[i];
      final ang1 = math.atan2(b.dy - a.dy, b.dx - a.dx);
      final ang2 = math.atan2(c.dy - b.dy, c.dx - b.dx);
      double d = (ang2 - ang1).abs();
      d = d > math.pi ? (2 * math.pi - d) : d;
      total += d;
      changes++;
    }
    if (changes == 0) return 0;
    final avgTurn = total / changes;
    return (1 - (avgTurn / (math.pi / 3))).clamp(0.0, 1.0) * 100;
  }

  double _lipsScore(Map<FaceContourType, List<Offset>> ct, double faceWidth) {
    final upper = ct[FaceContourType.upperLipTop] ?? const [];
    final lower = ct[FaceContourType.lowerLipBottom] ?? const [];
    if (upper.isEmpty || lower.isEmpty) return 0;
    final all = [...upper, ...lower];
    final minX = all.map((e) => e.dx).reduce(math.min);
    final maxX = all.map((e) => e.dx).reduce(math.max);
    final midX = (minX + maxX) / 2;
    Offset _closest(List<Offset> pts) => pts.reduce((a, b) => (a.dx - midX).abs() < (b.dx - midX).abs() ? a : b);
    final ut = _closest(upper);
    final lb = _closest(lower);
    final thick = (lb.dy - ut.dy).abs();
    final ratioUL = thick > 1 ? ((lb.dy - ut.dy).abs() / thick) : 1.0;
    final width = (maxX - minX).abs();
    final widthRatio = faceWidth == 0 ? 0.0 : width / faceWidth;
    final scoreWidth = _ratioScore(widthRatio, target: 0.4, tol: 0.2);
    final scoreUL = _ratioScore(ratioUL, target: 1.6, tol: 1.0);
    return _weighted([
      (scoreWidth * 100, 0.6),
      (scoreUL * 100, 0.4),
    ]);
  }

  double _cheekbonesScore(Map<FaceContourType, List<Offset>> ct) {
    final face = ct[FaceContourType.face] ?? const [];
    if (face.isEmpty) return 0;
    final minY = face.map((e) => e.dy).reduce(math.min);
    final maxY = face.map((e) => e.dy).reduce(math.max);
    final h = (maxY - minY).abs();
    final cheekY = minY + h * 0.45;
    final jawY = minY + h * 0.85;
    double lCheek = double.infinity, rCheek = -double.infinity;
    double lJaw = double.infinity, rJaw = -double.infinity;
    for (final p in face) {
      if ((p.dy - cheekY).abs() < h * 0.07) {
        if (p.dx < lCheek) lCheek = p.dx;
        if (p.dx > rCheek) rCheek = p.dx;
      }
      if ((p.dy - jawY).abs() < h * 0.07) {
        if (p.dx < lJaw) lJaw = p.dx;
        if (p.dx > rJaw) rJaw = p.dx;
      }
    }
    if (!lCheek.isFinite || !lJaw.isFinite) return 0;
    final cheekW = (rCheek - lCheek).abs();
    final jawW = (rJaw - lJaw).abs();
    if (jawW <= 0) return 0;
    final ratio = cheekW / jawW;
    return _ratioScore(ratio, target: 1.1, tol: 0.4) * 100;
  }

  double _noseScore(Map<FaceLandmarkType, Offset> lm, Map<FaceContourType, List<Offset>> ct, double eyeWidth, double faceHeight) {
    final nb = lm[FaceLandmarkType.noseBase];
    final nosePts = ct[FaceContourType.noseBottom] ?? const [];
    final bridge = ct[FaceContourType.noseBridge] ?? const [];
    if (nosePts.isEmpty || bridge.isEmpty || nb == null) return 0;
    final noseWidth = _spanX(nosePts);
    final noseLen = (nb.dy - bridge.first.dy).abs();
    final scoreW = eyeWidth == 0 ? 0 : _ratioScore(noseWidth / eyeWidth, target: 1.0, tol: 0.6);
    final scoreL = faceHeight == 0 ? 0 : _ratioScore(noseLen / faceHeight, target: 1 / 3, tol: 0.2);
    return _weighted([(scoreW * 100, 0.5), (scoreL * 100, 0.5)]);
  }

  double _browThicknessPx(Map<FaceContourType, List<Offset>> ct) {
    final lt = ct[FaceContourType.leftEyebrowTop] ?? const [];
    final lb = ct[FaceContourType.leftEyebrowBottom] ?? const [];
    final rt = ct[FaceContourType.rightEyebrowTop] ?? const [];
    final rb = ct[FaceContourType.rightEyebrowBottom] ?? const [];
    double _avgDist(List<Offset> a, List<Offset> b) {
      if (a.isEmpty || b.isEmpty) return 0;
      final n = math.min(a.length, b.length);
      double sum = 0;
      for (int i = 0; i < n; i++) {
        sum += (a[i] - b[i]).distance;
      }
      return sum / n;
    }
    return _safeAvg([
      _avgDist(lt, lb),
      _avgDist(rt, rb),
    ]);
  }
}

// Image-based beard darkness estimator
double _beardDarknessScore(OfflineAnalysisResult r) {
  try {
    final path = r.imagePath;
    if (path.isEmpty) return 0.0;
    final file = File(path);
    if (!file.existsSync()) return 0.0;
    final bytes = file.readAsBytesSync();
    final im = img.decodeImage(bytes);
    if (im == null) return 0.0;
    final box = r.bbox ?? Rect.fromLTWH(0, 0, r.imageWidth.toDouble(), r.imageHeight.toDouble());
    // Lower-face band: 65%..95% of face height
    final x0 = box.left.clamp(0.0, im.width.toDouble());
    final x1 = box.right.clamp(0.0, im.width.toDouble());
    final yStart = (box.top + box.height * 0.65).clamp(0.0, im.height.toDouble());
    final yEnd = (box.top + box.height * 0.95).clamp(0.0, im.height.toDouble());
    if (x1 - x0 < 4 || yEnd - yStart < 4) return 0.0;
    double sum = 0;
    int count = 0;
    final stepX = math.max(1, ((x1 - x0) / 80).floor());
    final stepY = math.max(1, ((yEnd - yStart) / 40).floor());
    for (int y = yStart.floor(); y < yEnd.floor(); y += stepY) {
      for (int x = x0.floor(); x < x1.floor(); x += stepX) {
  final p = im.getPixel(x, y);
  final rC = p.r.toDouble();
  final gC = p.g.toDouble();
  final bC = p.b.toDouble();
        final lum = (0.2126 * rC + 0.7152 * gC + 0.0722 * bC) / 255.0;
        sum += lum;
        count++;
      }
    }
    if (count == 0) return 0.0;
    final avgLum = sum / count; // 0 bright, 1 dark after invert
    final darkness = (1.0 - avgLum).clamp(0.0, 1.0);
    // Map 0.4..0.8 darkness to 0..1
    final score = ((darkness - 0.4) / 0.4).clamp(0.0, 1.0);
    return score;
  } catch (_) {
    return 0.0;
  }
}
