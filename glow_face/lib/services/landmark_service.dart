import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'camera_stream.dart';
import '../camera_service.dart';

class LandmarksFrame {
  final DateTime timestamp;
  final List<Offset> landmarks; // normalized 0..1
  final Rect bbox; // normalized 0..1
  final double confidence;
  final double yaw; // rotY
  final double pitch; // rotX
  final double roll; // rotZ
  LandmarksFrame({
    required this.timestamp,
    required this.landmarks,
    required this.bbox,
    required this.confidence,
    required this.yaw,
    required this.pitch,
    required this.roll,
  });
}

final faceDetectorProvider = Provider<FaceDetector?>((ref) {
  if (kIsWeb) return null;
  return FaceDetector(options: FaceDetectorOptions(
    performanceMode: FaceDetectorMode.accurate,
    enableLandmarks: true,
    enableContours: true,
    enableClassification: true,
  ));
});

final landmarkStreamProvider = StreamProvider.autoDispose<LandmarksFrame?>((ref) async* {
  if (kIsWeb) {
    yield* const Stream<LandmarksFrame?>.empty();
    return;
  }
  final detector = ref.watch(faceDetectorProvider);
  if (detector == null) return;
  int frameIdx = 0;
  final camStream = ref.watch(cameraImageStreamProvider.stream);
  // Emit once to exit loading state in UI
  yield null;
  var busy = false;
  // Determine rotation once from camera description
  final camCtrl = await ref.read(cameraServiceProvider.future);
  final sensor = camCtrl?.description.sensorOrientation ?? 0;
  final rotationFixed = InputImageRotationValue.fromRawValue(sensor) ?? InputImageRotation.rotation0deg;
  await for (final image in camStream) {
  frameIdx++;
    if (frameIdx % 3 != 0) continue; // throttle: process 1 out of 3 frames
    if (busy) continue; // drop frame if still processing previous
    busy = true;
    try {
      final rotation = rotationFixed;
      final format = InputImageFormatValue.fromRawValue(image.format.raw) ?? InputImageFormat.nv21;
      final plane = image.planes.first;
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
        yield null;
        busy = false;
        continue;
      }
      faces.sort((a, b) => b.boundingBox.size.longestSide.compareTo(a.boundingBox.size.longestSide));
      final f = faces.first;
      final w = image.width.toDouble();
      final h = image.height.toDouble();
      List<Offset> points = [];
      for (final lm in f.landmarks.values) {
        final pos = lm?.position;
        if (pos != null) {
          points.add(Offset(pos.x / w, pos.y / h));
        }
      }
      final bbox = Rect.fromLTWH(
        f.boundingBox.left / w,
        f.boundingBox.top / h,
        f.boundingBox.width / w,
        f.boundingBox.height / h,
      );
      final conf = (f.trackingId != null) ? 0.9 : 0.6;
  yield LandmarksFrame(
        timestamp: DateTime.now(),
        landmarks: points,
        bbox: bbox,
        confidence: conf,
        yaw: f.headEulerAngleY ?? 0,
        pitch: f.headEulerAngleX ?? 0,
        roll: f.headEulerAngleZ ?? 0,
      );
  busy = false;
    } catch (_) {
      // ignore per-frame errors
  busy = false;
    }
  }
});
