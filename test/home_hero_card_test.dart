import 'package:catholic_habits/utils/daily_verses.dart';
import 'package:catholic_habits/widgets/home_hero_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> mount(WidgetTester tester, DateTime Function() clock) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: HomeHeroCard(clock: clock)),
        ),
      ),
    );
  }

  testWidgets('shows the date, season, and verse', (tester) async {
    final now = DateTime(2026, 4, 3, 9);
    await mount(tester, () => now);

    expect(find.text('Friday, April 3 · Good Friday'), findsOneWidget);
    expect(find.textContaining(verseFor(now).text), findsOneWidget);
    expect(find.textContaining(verseFor(now).reference), findsOneWidget);
  });

  for (final (hour, greeting) in [
    (3, 'evening'),
    (4, 'morning'),
    (11, 'morning'),
    (12, 'afternoon'),
    (16, 'afternoon'),
    (17, 'evening'),
    (23, 'evening'),
  ]) {
    testWidgets('greets with good $greeting at $hour:00', (tester) async {
      await mount(tester, () => DateTime(2026, 6, 10, hour));

      expect(find.text('Good $greeting, brothers.'), findsOneWidget);
    });
  }

  testWidgets('updates at midnight while open', (tester) async {
    var now = DateTime(2026, 12, 24, 23, 59);
    await mount(tester, () => now);
    expect(find.text('Thursday, December 24 · Advent'), findsOneWidget);

    now = DateTime(2026, 12, 25, 0, 0, 1);
    await tester.pump(const Duration(seconds: 61));

    expect(find.text('Friday, December 25 · Christmas Day'), findsOneWidget);
  });

  testWidgets('updates when the app is reopened', (tester) async {
    var now = DateTime(2026, 6, 10, 9);
    await mount(tester, () => now);

    now = DateTime(2026, 6, 11, 13);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();

    expect(find.text('Good afternoon, brothers.'), findsOneWidget);
    expect(find.text('Thursday, June 11 · Ordinary Time'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await mount(tester, () => DateTime(2026, 9, 30, 13));

    expect(tester.takeException(), isNull);
  });

  test('shows every verse once before repeating', () {
    final verses = {
      for (var day = 0; day < dailyVerses.length; day++)
        verseFor(DateTime(2026, 3, 1 + day, 23)),
    };

    expect(verses, hasLength(dailyVerses.length));
  });
}
