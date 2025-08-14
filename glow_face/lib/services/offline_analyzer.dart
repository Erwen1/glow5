import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'quality_service.dart';

class OfflineAnalysisResult {
  final bool pass;
  final List<String> reasons;
  final Rect? bbox; // in pixels
  final List<Offset> landmarksPx; // in pixels
  final int imageWidth;
  final int imageHeight;
  final Map<FaceLandmarkType, Offset> namedLandmarksPx; // in pixels
  final Map<FaceContourType, List<Offset>> contoursPx; // in pixels
  final double yaw; // head rotation around the vertical axis
  final double pitch; // head rotation around the horizontal axis
  final double eyesOpen; // ratio of eyes open
  final String imagePath; // path of analyzed image (file or temp)
  OfflineAnalysisResult({
    required this.pass,
    required this.reasons,
    required this.bbox,
    required this.landmarksPx,
    required this.imageWidth,
    required this.imageHeight,
    required this.namedLandmarksPx,
    required this.contoursPx,
    required this.yaw,
    required this.pitch,
    required this.eyesOpen,
    required this.imagePath,
  });
}

class OfflineAnalyzer {
  final _detector = FaceDetector(options: FaceDetectorOptions(
    performanceMode: FaceDetectorMode.accurate,
    enableContours: true,
    enableLandmarks: true,
    enableClassification: true,
  ));
  final _quality = QualityService();

  Future<OfflineAnalysisResult> analyzeFile(String path) async {
    final bytes = await File(path).readAsBytes();
    final decoded = img.decodeImage(bytes);
    final iw = decoded?.width ?? 0;
    final ih = decoded?.height ?? 0;
    final input = InputImage.fromFilePath(path);
    return _analyze(input, imageWidth: iw, imageHeight: ih, imagePath: path);
  }

  Future<OfflineAnalysisResult> analyzeBytes(Uint8List bytes) async {
    final decoded = img.decodeImage(bytes);
    final iw = decoded?.width ?? 0;
    final ih = decoded?.height ?? 0;
    final tmp = await _writeTemp(bytes);
    final input = InputImage.fromFilePath(tmp);
    return _analyze(input, imageWidth: iw, imageHeight: ih, imagePath: tmp);
  }

  Future<OfflineAnalysisResult> _analyze(InputImage input, {required int imageWidth, required int imageHeight, required String imagePath}) async {
    final faces = await _detector.processImage(input);
    if (faces.isEmpty) {
      return OfflineAnalysisResult(
        pass: false,
        reasons: const ['No face found'],
        bbox: null,
        landmarksPx: const [],
        imageWidth: imageWidth,
        imageHeight: imageHeight,
        namedLandmarksPx: const {},
        contoursPx: const {},
        yaw: 0,
        pitch: 0,
        eyesOpen: 0.0,
        imagePath: imagePath,
      );
    }
    faces.sort((a, b) => b.boundingBox.size.longestSide.compareTo(a.boundingBox.size.longestSide));
    final f = faces.first;

    final pts = <Offset>[];
    final namedLms = <FaceLandmarkType, Offset>{};
    final contoursPx = <FaceContourType, List<Offset>>{};
    for (final lm in f.landmarks.values) {
      final p = lm?.position;
      if (p != null) pts.add(Offset(p.x.toDouble(), p.y.toDouble()));
    }
    // Copy typed landmarks
    for (final type in FaceLandmarkType.values) {
      final lm = f.landmarks[type];
      final p = lm?.position;
      if (p != null) namedLms[type] = Offset(p.x.toDouble(), p.y.toDouble());
    }
    // Copy contours
    for (final type in FaceContourType.values) {
      final c = f.contours[type];
      if (c != null) {
        contoursPx[type] = [for (final p in c.points) Offset(p.x.toDouble(), p.y.toDouble())];
      }
    }

    final ear = _quality.eyesOpenRatio(pts);
    final reasons = <String>[];
    if ((f.headEulerAngleY ?? 0).abs() > 15) reasons.add('Turn to face forward');
    if ((f.headEulerAngleX ?? 0).abs() > 15) reasons.add('Keep your head level');
    if (ear < 0.23) reasons.add('Open your eyes');
    final pass = reasons.isEmpty;

    return OfflineAnalysisResult(
      pass: pass,
      reasons: reasons,
      bbox: f.boundingBox,
      landmarksPx: pts,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      namedLandmarksPx: namedLms,
      contoursPx: contoursPx,
      yaw: f.headEulerAngleY ?? 0,
      pitch: f.headEulerAngleX ?? 0,
      eyesOpen: ear,
      imagePath: imagePath,
    );
  }
}

Future<String> _writeTemp(Uint8List bytes) async {
  final dir = Directory.systemTemp.createTempSync('glow_face');
  final file = File('${dir.path}/offline.jpg');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
