import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:catholic_habits/config/app_config.dart';
import 'package:catholic_habits/screens/profile/about_ora_forma_sheet.dart';
import 'package:catholic_habits/screens/profile/help_support_screen.dart';

void main() {
  group('HelpSupportScreen', () {
    testWidgets('shows the support address and FAQ questions', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HelpSupportScreen()));

      expect(find.textContaining(AppConfig.supportEmail), findsOneWidget);
      expect(find.text('What does Reset Progress do?'), findsOneWidget);
    });

    testWidgets('expands an FAQ answer when tapped', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HelpSupportScreen()));

      await tester.tap(find.text('How do I sign out?'));
      await tester.pumpAndSettle();

      expect(find.textContaining('tap Sign out'), findsOneWidget);
    });

    testWidgets('email button launches a mailto link', (tester) async {
      Uri? launched;
      await tester.pumpWidget(
        MaterialApp(
          home: HelpSupportScreen(
            launcher: (uri) async {
              launched = uri;
              return true;
            },
          ),
        ),
      );

      await tester.tap(find.text('Email support'));
      await tester.pump();

      expect(launched?.scheme, 'mailto');
      expect(launched?.path, AppConfig.supportEmail);
      expect(launched?.queryParameters['subject'], 'Ora Forma support');
    });

    testWidgets('shows a fallback message when no mail app opens', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(home: HelpSupportScreen(launcher: (_) async => false)),
      );

      await tester.tap(find.text('Email support'));
      await tester.pumpAndSettle();

      expect(find.textContaining('No email app found'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
    });
  });

  group('AboutOraFormaContent', () {
    testWidgets('shows the app version and build number', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AboutOraFormaContent(
              loader: () async => PackageInfo(
                appName: 'Ora Forma',
                packageName: 'test.package',
                version: '1.2.3',
                buildNumber: '45',
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
    });

    testWidgets('shows a fallback when the version cannot load', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AboutOraFormaContent(
              loader: () async => throw Exception('unavailable'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Version unavailable'), findsOneWidget);
    });
  });
}
