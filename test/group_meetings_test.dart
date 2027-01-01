import 'dart:async';

import 'package:catholic_habits/models/app_user.dart';
import 'package:catholic_habits/models/group.dart';
import 'package:catholic_habits/models/group_meeting.dart';
import 'package:catholic_habits/providers/auth_provider.dart';
import 'package:catholic_habits/providers/group_meeting_provider.dart';
import 'package:catholic_habits/services/group_meeting_service.dart';
import 'package:catholic_habits/widgets/group_meetings_card.dart';
import 'package:catholic_habits/widgets/home_meeting_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Service implements GroupMeetingService {
  final streams = <String, StreamController<List<GroupMeeting>>>{};
  final created = <MeetingDetails>[];
  final updated = <String, MeetingDetails>{};
  final cancelled = <String, bool>{};
  bool fail = false;

  @override
  Stream<List<GroupMeeting>> watchMeetings(Group group) {
    return (streams[group.id] = StreamController()).stream;
  }

  void _maybeFail() {
    if (fail) throw StateError('refused');
  }

  @override
  Future<void> createMeeting({
    required String groupId,
    required MeetingDetails details,
  }) async {
    _maybeFail();
    created.add(details);
  }

  @override
  Future<void> updateMeeting({
    required String groupId,
    required String meetingId,
    required MeetingDetails details,
  }) async {
    _maybeFail();
    updated[meetingId] = details;
  }

  @override
  Future<void> setCancelled({
    required String groupId,
    required String meetingId,
    required bool cancelled,
  }) async {
    _maybeFail();
    this.cancelled[meetingId] = cancelled;
  }
}

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  AppUser? get user => const AppUser(uid: 'user', email: 'user@example.com');

  @override
  int sessionVersion = 1;

  @override
  bool get isLoading => false;

  void changeSession() {
    sessionVersion++;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

Group _group(String id, {GroupRole role = GroupRole.member}) {
  return Group(
    id: id,
    name: 'Group $id',
    description: '',
    ownerUid: 'owner',
    role: role,
  );
}

void main() {
  late _Service service;
  late _Auth auth;
  late DateTime now;
  late GroupMeetingProvider provider;

  setUp(() {
    service = _Service();
    auth = _Auth();
    now = DateTime.now();
  });

  GroupMeeting meeting(
    String id, {
    required Duration startsIn,
    bool cancelled = false,
  }) {
    return GroupMeeting(
      id: id,
      title: 'Topic $id',
      startsAt: now.add(startsIn),
      location: 'Place $id',
      isCancelled: cancelled,
    );
  }

  Future<void> mount(
    WidgetTester tester,
    Widget child,
    List<Group> groups,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => auth),
          ChangeNotifierProvider<GroupMeetingProvider>(
            lazy: false,
            create: (_) =>
                provider = GroupMeetingProvider(service, clock: () => now)
                  ..sync(uid: 'user', groups: groups),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> emit(
    WidgetTester tester,
    String groupId,
    List<GroupMeeting> meetings,
  ) async {
    service.streams[groupId]!.add(meetings);
    await tester.pumpAndSettle();
  }

  final homeCard = find.byKey(const ValueKey('home-next-meeting'));

  group('Home card', () {
    testWidgets('is hidden when nothing is scheduled', (tester) async {
      await mount(tester, const HomeMeetingCard(), [_group('a')]);
      expect(homeCard, findsNothing);

      await emit(tester, 'a', []);
      expect(homeCard, findsNothing);
    });

    testWidgets('shows the soonest meeting that is still on', (tester) async {
      await mount(tester, const HomeMeetingCard(), [_group('a'), _group('b')]);
      await emit(tester, 'a', [meeting('late', startsIn: Duration(days: 9))]);
      await emit(tester, 'b', [
        meeting('off', startsIn: const Duration(days: 1), cancelled: true),
        meeting('soon', startsIn: const Duration(days: 5)),
      ]);

      expect(find.text('Next meeting · Group b'), findsOneWidget);
      expect(find.text('Topic soon'), findsOneWidget);
      expect(find.text('Place soon'), findsOneWidget);
      expect(find.text('Topic late'), findsNothing);
    });

    testWidgets('disappears two hours after the start', (tester) async {
      await mount(tester, const HomeMeetingCard(), [_group('a')]);
      await emit(tester, 'a', [
        meeting('a', startsIn: const Duration(minutes: 1)),
      ]);

      now = now.add(const Duration(hours: 2));
      await tester.pump(const Duration(minutes: 1));
      expect(homeCard, findsOneWidget);

      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(homeCard, findsNothing);
    });

    testWidgets('changes from Tomorrow to Today at midnight', (tester) async {
      now = DateTime(2026, 6, 10, 23, 59);
      await mount(tester, const HomeMeetingCard(), [_group('a')]);
      await emit(tester, 'a', [
        GroupMeeting(id: 'a', title: 'A', startsAt: DateTime(2026, 6, 11, 19)),
      ]);
      expect(find.text('Tomorrow · 7:00 PM'), findsOneWidget);

      now = DateTime(2026, 6, 11, 0, 0, 30);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Today · 7:00 PM'), findsOneWidget);
    });

    testWidgets('includes the year for a meeting next year', (tester) async {
      now = DateTime(2026, 12, 20);
      await mount(tester, const HomeMeetingCard(), [_group('a')]);
      await emit(tester, 'a', [
        GroupMeeting(id: 'a', title: 'A', startsAt: DateTime(2027, 1, 8, 19)),
      ]);

      expect(find.text('Fri, Jan 8, 2027 · 7:00 PM'), findsOneWidget);
    });

    testWidgets('says when meetings could not be loaded', (tester) async {
      await mount(tester, const HomeMeetingCard(), [_group('a')]);
      service.streams['a']!.addError(StateError('denied'));
      await tester.pumpAndSettle();

      expect(find.textContaining('could not be loaded'), findsOneWidget);
    });
  });

  group('Group card', () {
    final owned = _group('a', role: GroupRole.owner);

    Future<void> mountCard(WidgetTester tester, Group group) {
      return mount(tester, GroupMeetingsCard(group: group), [group]);
    }

    testWidgets('members see meetings but no controls', (tester) async {
      await mountCard(tester, _group('a'));
      await emit(tester, 'a', [
        meeting('on', startsIn: const Duration(days: 3)),
        meeting('off', startsIn: const Duration(days: 4), cancelled: true),
      ]);

      expect(find.text('Topic on'), findsOneWidget);
      expect(find.text('Topic off'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.byKey(const ValueKey('schedule-meeting')), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    });

    testWidgets('owner schedules a meeting', (tester) async {
      await mountCard(tester, owned);
      await emit(tester, 'a', []);

      await tester.tap(find.byKey(const ValueKey('schedule-meeting')));
      await tester.pumpAndSettle();

      final save = find.byKey(const ValueKey('save-meeting'));
      await tester.tap(save);
      await tester.pump();
      expect(find.text('Enter a meeting topic.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('meeting-title')),
        ' Formation night ',
      );
      await tester.tap(save);
      await tester.pump();
      expect(find.text('Choose a date and time.'), findsOneWidget);

      // Next month's 15th is always in the future.
      await tester.tap(find.byKey(const ValueKey('meeting-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('15'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('meeting-time')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.tap(save);
      await tester.pumpAndSettle();

      final today = DateTime.now();
      final details = service.created.single;
      expect(details.title, 'Formation night');
      expect(details.startsAt, DateTime(today.year, today.month + 1, 15, 19));
      expect(details.location, isNull);
      expect(save, findsNothing);
    });

    Future<void> openEdit(WidgetTester tester) async {
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
    }

    testWidgets('a failed edit keeps the details for another try', (
      tester,
    ) async {
      await mountCard(tester, owned);
      await emit(tester, 'a', [
        GroupMeeting(
          id: 'm',
          title: 'Dinner',
          startsAt: DateTime(now.year + 1, 1, 15, 19),
        ),
      ]);
      await openEdit(tester);

      final location = find.byKey(const ValueKey('meeting-location'));
      await tester.enterText(location, 'Hall');
      service.fail = true;
      await tester.tap(find.byKey(const ValueKey('save-meeting')));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be saved'), findsOneWidget);
      expect(find.text('Hall'), findsOneWidget);

      service.fail = false;
      await tester.tap(find.byKey(const ValueKey('save-meeting')));
      await tester.pumpAndSettle();
      expect(service.updated['m']!.location, 'Hall');
      expect(service.updated['m']!.title, 'Dinner');
      expect(location, findsNothing);
    });

    testWidgets('an account change closes off the form', (tester) async {
      await mountCard(tester, owned);
      await emit(tester, 'a', []);
      await tester.tap(find.byKey(const ValueKey('schedule-meeting')));
      await tester.pumpAndSettle();

      auth.changeSession();
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('save-meeting')), findsNothing);
      expect(find.textContaining('session changed'), findsOneWidget);
    });

    testWidgets('owner cancels and restores a meeting', (tester) async {
      await mountCard(tester, owned);

      for (final (action, result) in [
        ('Cancel meeting', true),
        ('Restore', false),
      ]) {
        await emit(tester, 'a', [
          meeting('m', startsIn: const Duration(days: 3), cancelled: !result),
        ]);
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();

        expect(service.cancelled['m'], result);
      }
    });
  });

  testWidgets('members cannot save, even by calling the provider', (
    tester,
  ) async {
    await mount(tester, const SizedBox(), [_group('a')]);

    final saved = await provider.addMeeting(
      groupId: 'a',
      details: (title: 'A', startsAt: now, location: null, notes: null),
    );

    expect(saved, isFalse);
    expect(service.created, isEmpty);
  });
}
