import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:go_router/go_router.dart';

class ConsentPage extends StatelessWidget {
  const ConsentPage({super.key});

  Future<void> _requestCameraPermission(BuildContext context) async {
    // First check current status to avoid repeated request loops
    var status = await Permission.camera.status;
    if (status.isPermanentlyDenied) {
      if (context.mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Camera Permission'),
            content: const Text('Camera access is permanently denied. Open Settings to enable it.'),
            actions: [
              TextButton(onPressed: () => openAppSettings(), child: const Text('Open Settings')),
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            ],
          ),
        );
      }
      return;
    }
    status = await Permission.camera.request();
    if (status.isGranted) {
      if (context.mounted) context.go('/scan');
    } else if (status.isPermanentlyDenied) {
      if (context.mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Camera Permission'),
            content: const Text('Camera access is required. Please enable it in settings.'),
            actions: [
              TextButton(
                onPressed: () => openAppSettings(),
                child: const Text('Open Settings'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.camera_alt, size: 80, color: Colors.deepPurple),
              const SizedBox(height: 24),
              const Text(
                'Camera Access Needed',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              const Text(
                'To scan your face, we need access to your camera. Your video never leaves your device.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: () => _requestCameraPermission(context),
                child: const Text('Allow Camera Access'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
