import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/group.dart';
import '../models/group_habit.dart';
import '../services/group_habit_service.dart';

/// Keeps the habits of every group the signed-in user belongs to up to date.
class GroupHabitProvider extends ChangeNotifier {
  GroupHabitProvider(this._service);

  final GroupHabitService _service;

  final Map<String, StreamSubscription<List<GroupHabit>>> _subscriptions = {};
  final Map<String, List<GroupHabit>> _habitsByGroup = {};
  final Set<String> _failedGroupIds = {};

  String? _uid;
  List<Group> _groups = [];
  bool _groupsFailed = false;
  bool _isSaving = false;
  bool _isDisposed = false;
  int _sessionVersion = 0;

  List<Group> get groups => List.unmodifiable(_groups);
  bool get isSaving => _isSaving;

  /// True when some group habits may be missing from the user's routine.
  bool get hasLoadError => _groupsFailed || _failedGroupIds.isNotEmpty;

  /// Every known habit, archived ones included, for streak calculations.
  List<GroupHabit> get allHabits => [
    for (final group in _groups) ...?_habitsByGroup[group.id],
  ];

  bool isLoaded(String groupId) => _habitsByGroup.containsKey(groupId);
  bool hasFailed(String groupId) => _failedGroupIds.contains(groupId);

  List<GroupHabit> activeHabits(String groupId) => [
    for (final habit in _habitsByGroup[groupId] ?? const <GroupHabit>[])
      if (!habit.isArchived) habit,
  ];

  List<GroupHabit> archivedHabits(String groupId) => [
    for (final habit in _habitsByGroup[groupId] ?? const <GroupHabit>[])
      if (habit.isArchived) habit,
  ];

  /// Follows the account and its groups from a ProxyProvider update.
  ///
  /// Notifications are deferred until that synchronous update has finished.
  void sync({
    required String? uid,
    required List<Group> groups,
    bool groupsFailed = false,
  }) {
    if (_isDisposed) return;

    final accountChanged = uid != _uid;
    final nextGroups = uid == null ? const <Group>[] : groups;

    if (!accountChanged &&
        _groupsFailed == groupsFailed &&
        _sameGroups(_groups, nextGroups)) {
      return;
    }

    if (accountChanged) {
      _sessionVersion++;
      _isSaving = false;
      _subscriptions.keys.toList().forEach(_stopWatching);
    }

    _uid = uid;
    _groups = List<Group>.of(nextGroups);
    _groupsFailed = groupsFailed;

    final currentIds = {for (final group in _groups) group.id};

    for (final groupId in _subscriptions.keys.toList()) {
      if (!currentIds.contains(groupId)) _stopWatching(groupId);
    }

    for (final group in _groups) {
      if (!_subscriptions.containsKey(group.id)) _watch(group);
    }

    final version = _sessionVersion;

    unawaited(
      Future<void>.microtask(() {
        if (!_isDisposed && version == _sessionVersion) notifyListeners();
      }),
    );
  }

  static bool _sameGroups(List<Group> a, List<Group> b) {
    if (a.length != b.length) return false;

    for (var index = 0; index < a.length; index++) {
      if (a[index].id != b[index].id ||
          a[index].name != b[index].name ||
          a[index].role != b[index].role) {
        return false;
      }
    }

    return true;
  }

  void _watch(Group group) {
    late final StreamSubscription<List<GroupHabit>> subscription;

    bool isCurrent() =>
        !_isDisposed && identical(_subscriptions[group.id], subscription);

    subscription = _service
        .watchHabits(group)
        .listen(
          (habits) {
            if (!isCurrent()) return;

            _habitsByGroup[group.id] = habits;
            _failedGroupIds.remove(group.id);
            notifyListeners();
          },
          onError: (Object error) {
            if (!isCurrent()) return;

            // Access may have been lost, so do not keep showing old habits.
            debugPrint('Group habits failed to load: $error');
            _habitsByGroup.remove(group.id);
            _failedGroupIds.add(group.id);
            notifyListeners();
          },
        );

    _subscriptions[group.id] = subscription;
  }

  void _stopWatching(String groupId) {
    final subscription = _subscriptions.remove(groupId);
    if (subscription != null) unawaited(subscription.cancel());

    _habitsByGroup.remove(groupId);
    _failedGroupIds.remove(groupId);
  }

  void retry(String groupId) {
    if (_isDisposed) return;

    for (final group in _groups) {
      if (group.id != groupId) continue;

      _stopWatching(groupId);
      _watch(group);
      notifyListeners();
      return;
    }
  }

  Future<bool> addHabit({
    required String groupId,
    required String title,
    String? description,
  }) {
    return _save(
      groupId,
      () => _service.createHabit(
        groupId: groupId,
        title: title,
        description: description,
      ),
    );
  }

  Future<bool> updateHabit({
    required String groupId,
    required String habitId,
    required String title,
    String? description,
  }) {
    return _save(
      groupId,
      () => _service.updateHabit(
        groupId: groupId,
        habitId: habitId,
        title: title,
        description: description,
      ),
    );
  }

  Future<bool> setArchived({
    required String groupId,
    required String habitId,
    required bool archived,
  }) {
    return _save(
      groupId,
      () => _service.setArchived(
        groupId: groupId,
        habitId: habitId,
        archived: archived,
      ),
    );
  }

  Future<bool> deleteHabit({required String groupId, required String habitId}) {
    return _save(
      groupId,
      () => _service.deleteHabit(groupId: groupId, habitId: habitId),
    );
  }

  /// Saves a change to a group the user owns. The updated list arrives through
  /// the group's stream.
  Future<bool> _save(String groupId, Future<void> Function() change) async {
    final ownsGroup = _groups.any(
      (group) => group.id == groupId && group.isOwner,
    );

    if (_isDisposed || _isSaving || !ownsGroup) return false;

    final version = _sessionVersion;

    _isSaving = true;
    notifyListeners();

    try {
      await change();
      return !_isDisposed && version == _sessionVersion;
    } catch (error) {
      debugPrint('Group habit change failed: $error');
      return false;
    } finally {
      if (!_isDisposed && version == _sessionVersion) {
        _isSaving = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _subscriptions.keys.toList().forEach(_stopWatching);
    super.dispose();
  }
}
