import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final cameraServiceProvider = FutureProvider<CameraController?>((ref) async {
  // Guard unsupported platforms early to avoid hanging UI
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
    throw UnsupportedError('Camera is only supported on Android and iOS for this app.');
  }
  final cameras = await availableCameras();
  if (cameras.isEmpty) {
    throw StateError('No cameras available.');
  }
  final front = cameras.firstWhere(
    (c) => c.lensDirection == CameraLensDirection.front,
    orElse: () => cameras.first,
  );
  final controller = CameraController(
    front,
  ResolutionPreset.low, // 640x480 is sufficient and lighter for emulator
    enableAudio: false,
  imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
  );
  try {
    await controller.initialize();
  } catch (e) {
    await controller.dispose();
    rethrow;
  }
  ref.onDispose(() {
    controller.dispose();
  });
  return controller;
});
