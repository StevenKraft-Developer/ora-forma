import 'dart:async';

import 'package:catholic_habits/providers/reminder_provider.dart';
import 'package:catholic_habits/services/reminder_service.dart';
import 'package:catholic_habits/widgets/daily_reminder_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class _FakeReminderService implements ReminderService {
  bool permitted = true;
  bool fails = false;
  TimeOfDay? scheduled;
  int scheduleCalls = 0;
  Completer<void>? gate;

  @override
  bool isSupported = true;

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<bool> requestPermission() async => permitted;

  @override
  Future<void> schedule(TimeOfDay time) async {
    await gate?.future;
    if (fails) throw Exception('no alarms');
    scheduleCalls++;
    scheduled = time;
  }

  @override
  Future<void> cancel() async {
    if (fails) throw Exception('no alarms');
    scheduled = null;
  }
}

const _seven = TimeOfDay(hour: 7, minute: 5);

Map<String, Object> _saved(String uid) => {
  'daily_reminder_uid': uid,
  'daily_reminder_minutes': 7 * 60 + 5,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeReminderService service;

  setUp(() {
    service = _FakeReminderService();
    SharedPreferences.setMockInitialValues({});
  });

  ReminderProvider create() {
    final provider = ReminderProvider(service);
    addTearDown(provider.dispose);
    return provider;
  }

  Future<void> settle() => pumpEventQueue();

  group('nextReminder', () {
    setUpAll(tz_data.initializeTimeZones);

    test('uses today until the time has passed, then tomorrow', () {
      final place = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(place, 2027, 1, 31, 7, 5);

      expect(
        nextReminder(now, const TimeOfDay(hour: 7, minute: 6)),
        tz.TZDateTime(place, 2027, 1, 31, 7, 6),
      );
      expect(nextReminder(now, _seven), tz.TZDateTime(place, 2027, 2, 1, 7, 5));
    });

    test('keeps the same clock time when daylight saving starts', () {
      final place = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(place, 2027, 3, 13, 20);
      final next = nextReminder(now, _seven);

      expect((next.day, next.hour, next.minute), (14, 7, 5));
    });
  });

  group('ReminderProvider', () {
    test('is off for a new user', () async {
      final provider = create()..syncAccount(uid: 'a', isLoading: false);
      await settle();

      expect(provider.time, isNull);
      expect(service.scheduled, isNull);
    });

    test('remembers the time after a restart', () async {
      final first = create()..syncAccount(uid: 'a', isLoading: false);
      expect(await first.turnOn(_seven), isTrue);

      final second = create()..syncAccount(uid: 'a', isLoading: false);
      await settle();

      expect(second.time, _seven);
      expect(service.scheduleCalls, 2);
    });

    test('waits for sign-in before treating the user as signed out', () async {
      SharedPreferences.setMockInitialValues(_saved('a'));
      service.scheduled = _seven;
      final provider = create()..syncAccount(uid: null, isLoading: true);
      await settle();
      expect(service.scheduled, _seven);

      provider.syncAccount(uid: 'a', isLoading: false);
      await settle();
      expect(provider.time, _seven);
    });

    test('signing out turns it off for good', () async {
      final provider = create()..syncAccount(uid: 'a', isLoading: false);
      await provider.turnOn(_seven);

      provider.syncAccount(uid: null, isLoading: false);
      await settle();
      expect(service.scheduled, isNull);

      provider.syncAccount(uid: 'a', isLoading: false);
      await settle();
      expect(provider.time, isNull);
    });

    test('another account does not inherit it', () async {
      SharedPreferences.setMockInitialValues(_saved('a'));
      service.scheduled = _seven;
      final provider = create()..syncAccount(uid: 'b', isLoading: false);
      await settle();

      expect(provider.time, isNull);
      expect(service.scheduled, isNull);
    });

    test('signing out during a change still turns it off', () async {
      final provider = create()..syncAccount(uid: 'a', isLoading: false);
      await settle();
      final gate = service.gate = Completer<void>();
      final change = provider.turnOn(_seven);
      await settle();

      provider.syncAccount(uid: null, isLoading: false);
      gate.complete();
      await change;
      await settle();

      expect(service.scheduled, isNull);
      expect(provider.time, isNull);
    });

    test('follows permission changes when the app returns', () async {
      final provider = create()..syncAccount(uid: 'a', isLoading: false);
      await provider.turnOn(_seven);

      Future<void> returnToApp() async {
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
            state,
          );
        }
        await settle();
      }

      service.permitted = false;
      await returnToApp();
      expect(provider.time, isNull);

      service.permitted = true;
      await returnToApp();
      expect(provider.time, _seven);
    });

    test('reports failures and keeps the earlier state', () async {
      final provider = create()..syncAccount(uid: 'a', isLoading: false);
      await settle();
      service.fails = true;
      expect(await provider.turnOn(_seven), isFalse);
      expect(provider.time, isNull);

      service.fails = false;
      await provider.turnOn(_seven);
      service.fails = true;
      expect(await provider.turnOff(), isFalse);
      expect(provider.time, _seven);
    });

    test('does nothing where reminders are unsupported', () async {
      service.isSupported = false;
      service.scheduled = _seven;
      create().syncAccount(uid: null, isLoading: false);
      await settle();

      expect(service.scheduled, _seven);
    });
  });

  group('DailyReminderSettings', () {
    Future<ReminderProvider> pump(WidgetTester tester) async {
      final provider = create()..syncAccount(uid: 'a', isLoading: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListenableBuilder(
              listenable: provider,
              builder: (_, _) => DailyReminderSettings(reminder: provider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return provider;
    }

    testWidgets('turns on at the chosen time, then off', (tester) async {
      await pump(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Remind me every day at'), findsOneWidget);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(service.scheduled, ReminderProvider.defaultTime);
      expect(find.text('Every day around 8:00 PM'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(service.scheduled, isNull);
      expect(find.text('Reminder Time'), findsNothing);
    });

    testWidgets('stays off when the time picker is cancelled', (tester) async {
      await pump(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(service.scheduled, isNull);
    });

    testWidgets('explains a denied permission', (tester) async {
      service.permitted = false;
      await pump(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.textContaining('Allow them in your'), findsOneWidget);
      expect(find.text('Remind me every day at'), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('changing the time starts from the current one', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(_saved('a'));
      await pump(tester);
      await tester.tap(find.text('Reminder Time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PM'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(service.scheduled, const TimeOfDay(hour: 19, minute: 5));
    });
  });
}
