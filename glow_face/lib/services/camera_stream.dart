import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../camera_service.dart';

final cameraImageStreamProvider = StreamProvider.autoDispose<CameraImage>((ref) async* {
  final controller = await ref.watch(cameraServiceProvider.future);
  if (controller == null || !controller.value.isInitialized) return;
  final stream = StreamController<CameraImage>();
  // If already streaming, don't call start again
  bool isStreaming = false;
  try {
    controller.startImageStream((image) {
      if (!stream.isClosed) {
        stream.add(image);
      }
    });
    isStreaming = true;
  } catch (_) {
    // ignore; startImageStream throws if already started
  }
  ref.onDispose(() async {
    if (isStreaming) {
      await controller.stopImageStream().catchError((_) {});
    }
    await stream.close();
  });
  yield* stream.stream;
});
