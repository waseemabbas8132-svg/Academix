import 'package:academix/features/authentication/screens/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('active app splash screen renders the AcademiX brand', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: SplashScreen(onComplete: () {})),
    );

    expect(find.text('AcademiX'), findsOneWidget);
    expect(find.text('AI-Powered Academic Platform'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
