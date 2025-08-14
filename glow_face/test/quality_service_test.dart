import 'package:flutter_test/flutter_test.dart';
import 'package:glow_face/services/quality_service.dart';
import 'dart:ui';

void main() {
  group('QualityService.eyesOpenRatio', () {
    test('returns higher ratio for open eye vs closed', () {
      final qs = QualityService();
      // Simulate a roughly open eye: wider horizontally than vertically
      final openEye = <Offset>[
        const Offset(0.40, 0.50), // left corner
        const Offset(0.60, 0.50), // right corner
        const Offset(0.50, 0.48), // upper lid
        const Offset(0.50, 0.52), // lower lid
      ];
      // Simulate a closed eye: points nearly collapsed vertically
      final closedEye = <Offset>[
        const Offset(0.40, 0.50),
        const Offset(0.60, 0.50),
        const Offset(0.50, 0.499),
        const Offset(0.50, 0.501),
      ];
      final open = qs.eyesOpenRatio(openEye);
      final closed = qs.eyesOpenRatio(closedEye);
      expect(open, greaterThan(closed));
      // Sanity bounds
      expect(open, inExclusiveRange(0, 1));
      expect(closed, inExclusiveRange(0, 1));
    });
  });
}
