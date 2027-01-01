import 'package:catholic_habits/screens/auth/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('content is centered on wide screens', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WelcomeScreen()));

    final screen = tester.getCenter(find.byType(Scaffold)).dx;
    expect(tester.getCenter(find.text('Ora Forma')).dx, screen);
    expect(tester.getCenter(find.text('Log in')).dx, screen);
  });
}
