import 'dart:async';

import 'package:catholic_habits/home_screen.dart';
import 'package:catholic_habits/models/group.dart';
import 'package:catholic_habits/models/group_habit.dart';
import 'package:catholic_habits/models/habit.dart';
import 'package:catholic_habits/providers/group_habit_provider.dart';
import 'package:catholic_habits/providers/habit_provider.dart';
import 'package:catholic_habits/providers/progress_provider.dart';
import 'package:catholic_habits/services/group_habit_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FakeService implements GroupHabitService {
  final controllers = <StreamController<List<GroupHabit>>>[];
  final created = <String>[];
  bool failChanges = false;

  @override
  Stream<List<GroupHabit>> watchHabits(Group group) {
    final controller = StreamController<List<GroupHabit>>();
    controllers.add(controller);
    return controller.stream;
  }

  @override
  Future<void> createHabit({
    required String groupId,
    required String title,
    String? description,
  }) async {
    if (failChanges) throw StateError('refused');
    created.add(title);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

class _Habits extends ChangeNotifier implements HabitProvider {
  @override
  bool get isLoaded => true;

  @override
  List<Habit> get activeHabits => const [Habit(id: 'mine', title: 'My Examen')];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

class _Progress extends ChangeNotifier implements ProgressProvider {
  final toggled = <String>[];

  @override
  bool get isLoaded => true;

  @override
  int get completedCount => 0;

  @override
  int get totalCount => 2;

  @override
  int get currentStreak => 0;

  @override
  bool isHabitCompleted(String habitId) => false;

  @override
  Future<void> toggleHabit(String habitId) async => toggled.add(habitId);

  @override
  ({int activeDays, int checkIns, int activeHabits}) weeklyRoutineSummary({
    DateTime? asOf,
  }) {
    return (activeDays: 0, checkIns: 0, activeHabits: 2);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

Group _group(GroupRole role) {
  return Group(
    id: 'friday',
    name: 'Friday Fraternity',
    description: '',
    ownerUid: 'owner',
    role: role,
  );
}

GroupHabit _habit(String id, {bool archived = false}) {
  return GroupHabit(
    groupId: 'friday',
    habit: Habit(id: id, title: 'Title $id', isArchived: archived),
    activePeriods: const [],
  );
}

void main() {
  late _FakeService service;
  late GroupHabitProvider provider;

  setUp(() {
    service = _FakeService();
    provider = GroupHabitProvider(service);
  });

  tearDown(() => provider.dispose());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('separates active and archived habits, and keeps both', () async {
    provider.sync(uid: 'user', groups: [_group(GroupRole.member)]);
    service.controllers.single.add([
      _habit('rosary'),
      _habit('fasting', archived: true),
    ]);
    await settle();

    expect(provider.activeHabits('friday').single.id, 'rosary');
    expect(provider.archivedHabits('friday').single.id, 'fasting');
    expect(provider.allHabits, hasLength(2));
  });

  test('leaving a group drops its habits', () async {
    provider.sync(uid: 'user', groups: [_group(GroupRole.member)]);
    service.controllers.single.add([_habit('rosary')]);
    await settle();

    provider.sync(uid: 'user', groups: const []);

    expect(provider.allHabits, isEmpty);
    expect(service.controllers.single.hasListener, isFalse);
  });

  test('switching accounts clears habits and starts a new watch', () async {
    provider.sync(uid: 'user-a', groups: [_group(GroupRole.member)]);
    service.controllers.single.add([_habit('rosary')]);
    await settle();

    provider.sync(uid: 'user-b', groups: [_group(GroupRole.member)]);

    expect(provider.allHabits, isEmpty);
    expect(service.controllers, hasLength(2));
  });

  test('a failed watch is reported and can be retried', () async {
    provider.sync(uid: 'user', groups: [_group(GroupRole.member)]);
    service.controllers.single.addError(StateError('denied'));
    await settle();

    expect(provider.hasLoadError, isTrue);

    provider.retry('friday');
    service.controllers.last.add([_habit('rosary')]);
    await settle();

    expect(provider.hasLoadError, isFalse);
    expect(provider.allHabits, hasLength(1));
  });

  test('only an owner can save, and failures are reported', () async {
    provider.sync(uid: 'user', groups: [_group(GroupRole.member)]);
    expect(await provider.addHabit(groupId: 'friday', title: 'A'), isFalse);

    provider.sync(uid: 'user', groups: [_group(GroupRole.owner)]);
    expect(await provider.addHabit(groupId: 'friday', title: 'B'), isTrue);
    expect(service.created, ['B']);

    service.failChanges = true;
    expect(await provider.addHabit(groupId: 'friday', title: 'C'), isFalse);
    expect(provider.isSaving, isFalse);
  });

  testWidgets('Home shows Group and Personal sections', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final habits = _Habits();
    final progress = _Progress();
    addTearDown(habits.dispose);
    addTearDown(progress.dispose);

    provider.sync(uid: 'user', groups: [_group(GroupRole.member)]);
    service.controllers.single.add([
      _habit('rosary'),
      _habit('fasting', archived: true),
    ]);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<HabitProvider>.value(value: habits),
          ChangeNotifierProvider<ProgressProvider>.value(value: progress),
          // Home looks this up as nullable, which also finds this type.
          ChangeNotifierProvider<GroupHabitProvider>.value(value: provider),
        ],
        child: const MaterialApp(home: Scaffold(body: HomeScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Group · Friday Fraternity'), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);
    expect(find.text('Title rosary'), findsOneWidget);
    expect(find.text('Title fasting'), findsNothing);
    expect(find.text('My Examen'), findsOneWidget);

    final card = find.byKey(const ValueKey('home-habit-rosary'));
    await tester.ensureVisible(card);
    await tester.tap(card);

    expect(progress.toggled, ['rosary']);
  });
}
