import 'package:flutter/foundation.dart';

import '../models/daily_progress.dart';
import '../models/group_habit.dart';
import '../models/habit.dart';
import '../services/firestore_progress_service.dart';

class ProgressProvider extends ChangeNotifier {
  ProgressProvider(this._storage);

  final FirestoreProgressService _storage;

  String? _uid;
  bool _isLoading = false;
  bool _habitsReady = false;
  bool _isDisposed = false;
  int _sessionVersion = 0;
  String? _loadError;

  bool get isLoading => _isLoading;
  String? get loadError => _loadError;

  // ---------------------------------------------------------------------------
  // Active habit list — injected by HabitProvider via updateActiveHabits().
  // Replaces the old hardcoded const list.
  // ProgressProvider no longer owns the habit catalog; it only owns completion
  // state and history.
  // ---------------------------------------------------------------------------
  List<Habit> _activeHabits = [];

  /// Habits set by the user's groups, archived ones included. Archived habits
  /// still matter for days when they were active.
  List<GroupHabit> _groupHabits = [];

  /// The user's whole active routine: personal habits, then group habits.
  List<Habit> get habits => List.unmodifiable([
    ..._activeHabits,
    for (final groupHabit in _groupHabits)
      if (!groupHabit.isArchived) groupHabit.habit,
  ]);

  /// Called by the ChangeNotifierProxyProvider in main.dart whenever
  /// HabitProvider notifies. Updates the active habit list and triggers a
  /// progress reload if this is the first time habits arrive.

  /// Receives account identity and habit-catalog readiness together.
  ///
  /// An empty active list is valid once the catalog has finished loading.
  void syncAccount({
    required String? uid,
    required List<Habit> activeHabits,
    required bool habitsReady,
    List<GroupHabit> groupHabits = const [],
  }) {
    if (_isDisposed) return;

    final accountChanged = _uid != uid;
    final nextHabits = uid == null ? <Habit>[] : List<Habit>.from(activeHabits);
    final nextGroupHabits = uid == null
        ? <GroupHabit>[]
        : List<GroupHabit>.from(groupHabits);
    final nextReady = uid != null && habitsReady;

    final inputsChanged =
        accountChanged ||
        _habitsReady != nextReady ||
        !listEquals(_activeHabits, nextHabits) ||
        !listEquals(_groupHabits, nextGroupHabits);

    if (accountChanged) {
      _sessionVersion++;
      _uid = uid;
      _completedHabitIds = [];
      _historyByDate = {};
      _isLoaded = false;
      _isLoading = false;
      _loadError = null;
    }

    _activeHabits = nextHabits;
    _groupHabits = nextGroupHabits;
    _habitsReady = nextReady;

    if (_isLoaded) {
      _refreshActiveCompletions();
    }

    final version = _sessionVersion;

    // Defer notifications and loading until after this synchronous proxy update.
    Future.microtask(() async {
      if (!_isCurrentSession(version, uid)) return;

      if (inputsChanged) {
        notifyListeners();
      }

      if (_uid != null &&
          _habitsReady &&
          !_isLoaded &&
          !_isLoading &&
          _loadError == null) {
        await loadTodayProgress();
      }
    });
  }

  void clear() {
    syncAccount(uid: null, activeHabits: const [], habitsReady: false);
  }

  bool _isCurrentSession(int version, String? uid) {
    return !_isDisposed && version == _sessionVersion && uid == _uid;
  }

  /// Derives selectable completions without changing stored history.
  void _refreshActiveCompletions() {
    final activeIds = habits.map((habit) => habit.id).toSet();
    final savedIds =
        _historyByDate[todayKey]?.completedHabitIds ?? const <String>[];

    _completedHabitIds = savedIds.where(activeIds.contains).toSet().toList();
  }

  List<String> _completedHabitIds = [];
  Map<String, DailyProgress> _historyByDate = {};
  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;
  List<String> get completedHabitIds => List.unmodifiable(_completedHabitIds);
  Map<String, DailyProgress> get historyByDate =>
      Map.unmodifiable(_historyByDate);

  int get completedCount => _completedHabitIds.length;
  int get totalCount => habits.length;
  double get completionPercent =>
      totalCount == 0 ? 0 : completedCount / totalCount;

  int currentStreakForHabit(String habitId) {
    final now = DateTime.now();
    int streak = 0;

    for (int i = 0; i < 365; i++) {
      final date = DateTime(now.year, now.month, now.day - i);
      final key = _dateKeyFor(date);
      final progress = _historyByDate[key];

      final completed = progress?.completedHabitIds.contains(habitId) ?? false;

      if (completed) {
        streak++;
      } else {
        break;
      }
    }

    return streak;
  }

  int longestStreakForHabit(String habitId) {
    return _longestRun(
      (progress) => progress.completedHabitIds.contains(habitId),
    );
  }

  /// Consecutive days, up to today, on which the whole routine was completed.
  int get currentRuleStreak {
    final now = DateTime.now();
    int streak = 0;

    for (int i = 0; i < 365; i++) {
      final date = DateTime(now.year, now.month, now.day - i);

      if (!_isRuleCompleteOn(date)) break;
      streak++;
    }

    return streak;
  }

  int get longestRuleStreak {
    return _longestRun(
      (progress) => _isRuleCompleteOn(DateTime.parse(progress.dateKey)),
    );
  }

  /// Personal habits use today's active list. Group habits count only on days
  /// they were required, so the owner's changes never rewrite past streaks.
  bool _isRuleCompleteOn(DateTime date) {
    final completed = _completedIdsOn(date);

    return completed.any(_trackedIdsOn(date).contains) &&
        _requiredIdsOn(date).every(completed.contains);
  }

  Set<String> _completedIdsOn(DateTime date) {
    return {...?_historyByDate[_dateKeyFor(date)]?.completedHabitIds};
  }

  Set<String> _requiredIdsOn(DateTime date) => {
    for (final habit in _activeHabits) habit.id,
    for (final groupHabit in _groupHabits)
      if (groupHabit.isRequiredOn(date)) groupHabit.id,
  };

  /// Required habits, plus optional group habits the user completed anyway.
  Set<String> _trackedIdsOn(DateTime date) {
    final completed = _completedIdsOn(date);

    return {
      ..._requiredIdsOn(date),
      for (final groupHabit in _groupHabits)
        if (completed.contains(groupHabit.id)) groupHabit.id,
    };
  }

  /// The most consecutive days in the loaded history that match [test].
  int _longestRun(bool Function(DailyProgress progress) test) {
    // UTC days are always 24 hours, so clock changes cannot hide a day.
    final dates = [
      for (final progress in _historyByDate.values)
        if (test(progress)) DateTime.parse('${progress.dateKey}T00:00:00Z'),
    ]..sort();

    int longest = 0;
    int current = 0;
    DateTime? previous;

    for (final date in dates) {
      final isNextDay =
          previous != null && date.difference(previous).inDays == 1;

      current = isNextDay ? current + 1 : 1;
      if (current > longest) longest = current;
      previous = date;
    }

    return longest;
  }

  String get todayKey => _dateKeyFor(DateTime.now());
  DateTime _startOfWeekSunday(DateTime date) {
    final daysFromSunday = date.weekday % 7;
    return DateTime(date.year, date.month, date.day - daysFromSunday);
  }

  bool isHabitCompleted(String habitId) {
    return _completedHabitIds.contains(habitId);
  }

  List<bool> get thisWeekCompletion {
    final startOfWeek = _startOfWeekSunday(DateTime.now());

    return List.generate(7, (index) {
      final date = DateTime(
        startOfWeek.year,
        startOfWeek.month,
        startOfWeek.day + index,
      );
      final key = _dateKeyFor(date);
      final progress = _historyByDate[key];
      return (progress?.completedHabitIds.length ?? 0) > 0;
    });
  }

  /// Summarizes the currently active routine from Sunday through [asOf].
  ///
  /// Archived/orphaned IDs and future dates are excluded.
  /// Historical records are read without modification.
  ({int activeDays, int checkIns, int activeHabits}) weeklyRoutineSummary({
    DateTime? asOf,
  }) {
    final now = asOf ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysFromSunday = today.weekday % 7;

    final start = DateTime(today.year, today.month, today.day - daysFromSunday);

    final activeIds = habits.map((habit) => habit.id).toSet();

    var activeDays = 0;
    var checkIns = 0;

    for (var offset = 0; offset <= daysFromSunday; offset++) {
      final date = DateTime(start.year, start.month, start.day + offset);

      final completedIds =
          _historyByDate[_dateKeyFor(date)]?.completedHabitIds ??
          const <String>[];

      final count = completedIds.where(activeIds.contains).toSet().length;

      if (count > 0) activeDays++;
      checkIns += count;
    }

    return (
      activeDays: activeDays,
      checkIns: checkIns,
      activeHabits: activeIds.length,
    );
  }

  /// Sunday through today.
  Iterable<DateTime> get _daysElapsedThisWeek {
    final now = DateTime.now();
    final start = _startOfWeekSunday(now);

    return [
      for (int i = 0; i <= now.weekday % 7; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
  }

  int get completedThisWeek {
    return _daysElapsedThisWeek.fold(
      0,
      (total, date) =>
          total +
          _completedIdsOn(date).intersection(_trackedIdsOn(date)).length,
    );
  }

  int get totalThisWeek {
    return _daysElapsedThisWeek.fold(
      0,
      (total, date) => total + _trackedIdsOn(date).length,
    );
  }

  double get weeklyCompletionPercent =>
      totalThisWeek == 0 ? 0 : completedThisWeek / totalThisWeek;

  int get currentStreak {
    final now = DateTime.now();
    int streak = 0;

    for (int i = 0; i < 365; i++) {
      final date = DateTime(now.year, now.month, now.day - i);
      final key = _dateKeyFor(date);
      final progress = _historyByDate[key];

      if (progress != null && progress.completedHabitIds.isNotEmpty) {
        streak++;
      } else {
        break;
      }
    }

    return streak;
  }

  int get longestStreak {
    return _longestRun((progress) => progress.completedHabitIds.isNotEmpty);
  }

  Future<void> loadTodayProgress() async {
    final uid = _uid;

    if (_isDisposed ||
        uid == null ||
        !_habitsReady ||
        _isLoading ||
        _isLoaded) {
      return;
    }

    final version = _sessionVersion;
    _isLoading = true;
    _loadError = null;
    notifyListeners();

    try {
      final history = await _storage.loadHistory(uid);

      if (!_isCurrentSession(version, uid)) return;

      _historyByDate = history;
      _refreshActiveCompletions();
      _isLoaded = true;
    } catch (error, stackTrace) {
      if (!_isCurrentSession(version, uid)) return;

      _loadError = 'Could not load your progress. Please try again.';
      debugPrint('Progress load failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      if (_isCurrentSession(version, uid)) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> retryLoad() async {
    if (_isDisposed || _uid == null || !_habitsReady || _isLoading) {
      return;
    }

    _loadError = null;
    await loadTodayProgress();
  }

  Future<void> toggleHabit(String habitId) async {
    final uid = _uid;

    if (uid == null) {
      throw StateError('Cannot save progress without an authenticated user.');
    }

    if (!_isLoaded || !_habitsReady) {
      throw StateError('Progress is not ready yet. Please try again shortly.');
    }

    if (!habits.any((habit) => habit.id == habitId)) {
      return;
    }

    final version = _sessionVersion;
    final dateKey = todayKey;

    final completedIds = {...?_historyByDate[dateKey]?.completedHabitIds};

    if (!completedIds.remove(habitId)) {
      completedIds.add(habitId);
    }

    final updated = DailyProgress(
      dateKey: dateKey,
      completedHabitIds: completedIds.toList(),
    );

    await _storage.saveTodayProgress(
      uid: uid,
      dateKey: dateKey,
      completedHabitIds: updated.completedHabitIds,
    );

    if (!_isCurrentSession(version, uid)) return;

    _historyByDate[dateKey] = updated;
    _refreshActiveCompletions();
    notifyListeners();
  }

  Future<void> clearAllProgress() async {
    final uid = _uid;

    if (uid == null) {
      throw StateError('Cannot clear progress without an authenticated user.');
    }

    if (!_isLoaded || _isLoading) {
      throw StateError('Wait for progress to finish loading before resetting.');
    }

    final version = _sessionVersion;

    await _storage.clearAllProgressHistory(uid);

    if (!_isCurrentSession(version, uid)) return;

    _completedHabitIds = [];
    _historyByDate = {};
    notifyListeners();
  }

  String _dateKeyFor(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');

    return '${date.year}-$month-$day';
  }

  @override
  void dispose() {
    _isDisposed = true;
    _sessionVersion++;
    super.dispose();
  }
}
