// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:glow_face/main.dart';

void main() {
  testWidgets('App builds and shows consent page', (WidgetTester tester) async {
    await tester.pumpWidget(const GlowFaceApp());
  // Expect key texts from consent page when no permissions granted yet.
  expect(find.text('Camera Access Needed'), findsOneWidget);
  expect(find.text('Allow Camera Access'), findsOneWidget);
  });
}
