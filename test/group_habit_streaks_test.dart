import 'package:catholic_habits/models/daily_progress.dart';
import 'package:catholic_habits/models/group_habit.dart';
import 'package:catholic_habits/models/habit.dart';
import 'package:catholic_habits/providers/progress_provider.dart';
import 'package:catholic_habits/services/firestore_progress_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _HistoryService implements FirestoreProgressService {
  _HistoryService(this.history);

  final Map<String, DailyProgress> history;

  @override
  Future<Map<String, DailyProgress>> loadHistory(String uid) async {
    return Map<String, DailyProgress>.from(history);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnsupportedError('Unexpected call: ${invocation.memberName}');
  }
}

DateTime _daysAgo(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days, 12);
}

String _key(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

GroupHabit _rosary({
  required List<ActivePeriod> periods,
  bool archived = false,
  DateTime? memberSince,
}) {
  return GroupHabit(
    groupId: 'group',
    habit: Habit(id: 'rosary', title: 'Rosary', isArchived: archived),
    activePeriods: periods,
    memberSince: memberSince,
  );
}

/// [completed] maps days ago to the habit IDs completed that day.
Future<ProgressProvider> _provider({
  required Map<int, List<String>> completed,
  required List<GroupHabit> groupHabits,
}) async {
  final provider = ProgressProvider(
    _HistoryService({
      for (final entry in completed.entries)
        _key(_daysAgo(entry.key)): DailyProgress(
          dateKey: _key(_daysAgo(entry.key)),
          completedHabitIds: entry.value,
        ),
    }),
  );
  addTearDown(provider.dispose);

  provider.syncAccount(
    uid: 'user',
    activeHabits: const [Habit(id: 'prayer', title: 'Prayer')],
    habitsReady: true,
    groupHabits: groupHabits,
  );

  await Future<void>.delayed(Duration.zero);
  expect(provider.isLoaded, isTrue);

  return provider;
}

void main() {
  test('active group habits join today, archived ones do not', () async {
    final active = await _provider(
      completed: {
        0: ['rosary'],
      },
      groupHabits: [
        _rosary(periods: [ActivePeriod(from: _daysAgo(5))]),
      ],
    );

    expect(active.totalCount, 2);
    expect(active.completedCount, 1);

    final archived = await _provider(
      completed: {
        0: ['rosary'],
      },
      groupHabits: [
        _rosary(
          archived: true,
          periods: [ActivePeriod(from: _daysAgo(5), to: _daysAgo(0))],
        ),
      ],
    );

    expect(archived.totalCount, 1);
    expect(archived.completedCount, 0);
  });

  test('a habit added today does not break an existing streak', () async {
    final provider = await _provider(
      completed: {
        for (var day = 0; day < 4; day++) day: ['prayer'],
      },
      groupHabits: [
        _rosary(periods: [ActivePeriod(from: _daysAgo(0))]),
      ],
    );

    expect(provider.currentRuleStreak, 4);
    expect(provider.longestRuleStreak, 4);
  });

  test('a required group habit left undone breaks the streak', () async {
    final provider = await _provider(
      completed: {
        0: ['prayer', 'rosary'],
        1: ['prayer'],
        2: ['prayer', 'rosary'],
      },
      groupHabits: [
        _rosary(periods: [ActivePeriod(from: _daysAgo(10))]),
      ],
    );

    expect(provider.currentRuleStreak, 1);
  });

  test('an archived habit stops counting the day it is archived', () async {
    final provider = await _provider(
      completed: {
        0: ['prayer'],
        1: ['prayer'],
        2: ['prayer', 'rosary'],
        3: ['prayer'],
      },
      groupHabits: [
        _rosary(
          archived: true,
          periods: [ActivePeriod(from: _daysAgo(10), to: _daysAgo(1))],
        ),
      ],
    );

    // Day 3 still breaks it: the habit was required then and was missed.
    expect(provider.currentRuleStreak, 3);
  });

  test('group habits are not required before the user joined', () async {
    final provider = await _provider(
      completed: {
        0: ['prayer', 'rosary'],
        1: ['prayer'],
        2: ['prayer'],
      },
      groupHabits: [
        _rosary(
          periods: [ActivePeriod(from: _daysAgo(30))],
          memberSince: _daysAgo(1),
        ),
      ],
    );

    expect(provider.currentRuleStreak, 3);
  });

  test('weekly progress ignores archived personal habits', () async {
    final provider = await _provider(
      completed: {
        for (var day = 0; day < 7; day++) day: ['prayer', 'archived-habit'],
      },
      groupHabits: const [],
    );

    expect(provider.completedThisWeek, provider.totalThisWeek);
    expect(provider.weeklyCompletionPercent, 1);
  });

  test('best streak counts every day across the spring clock change', () async {
    final provider = ProgressProvider(
      _HistoryService({
        for (final key in ['2026-03-07', '2026-03-08', '2026-03-09'])
          key: DailyProgress(dateKey: key, completedHabitIds: const ['prayer']),
      }),
    );
    addTearDown(provider.dispose);

    provider.syncAccount(
      uid: 'user',
      activeHabits: const [Habit(id: 'prayer', title: 'Prayer')],
      habitsReady: true,
    );
    await Future<void>.delayed(Duration.zero);

    expect(provider.longestStreak, 3);
    expect(provider.longestStreakForHabit('prayer'), 3);
  });
}
