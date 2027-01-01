import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/group.dart';

/// Keeps one kind of content up to date for every group the signed-in user
/// belongs to, and lets group owners change it.
abstract class GroupContentProvider<T> extends ChangeNotifier {
  final Map<String, StreamSubscription<List<T>>> _subscriptions = {};
  final Map<String, List<T>> _itemsByGroup = {};
  final Set<String> _failedGroupIds = {};

  String? _uid;
  List<Group> _groups = [];
  bool _groupsFailed = false;
  bool _isSaving = false;
  bool _isDisposed = false;
  int _sessionVersion = 0;

  List<Group> get groups => List.unmodifiable(_groups);
  bool get isSaving => _isSaving;

  /// True when the user's list of groups could not be loaded.
  bool get groupsFailed => _groupsFailed;

  /// True when some group content may be missing.
  bool get hasLoadError => _groupsFailed || _failedGroupIds.isNotEmpty;

  bool isLoaded(String groupId) => _itemsByGroup.containsKey(groupId);
  bool hasFailed(String groupId) => _failedGroupIds.contains(groupId);

  /// Emits the group's content whenever it changes.
  @protected
  Stream<List<T>> watchGroup(Group group);

  @protected
  List<T> itemsFor(String groupId) => _itemsByGroup[groupId] ?? const [];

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
    late final StreamSubscription<List<T>> subscription;

    bool isCurrent() =>
        !_isDisposed && identical(_subscriptions[group.id], subscription);

    subscription = watchGroup(group).listen(
      (items) {
        if (!isCurrent()) return;

        _itemsByGroup[group.id] = items;
        _failedGroupIds.remove(group.id);
        notifyListeners();
      },
      onError: (Object error) {
        if (!isCurrent()) return;

        // Access may have been lost, so do not keep showing old content.
        debugPrint('$runtimeType failed to load: $error');
        _itemsByGroup.remove(group.id);
        _failedGroupIds.add(group.id);
        notifyListeners();
      },
    );

    _subscriptions[group.id] = subscription;
  }

  void _stopWatching(String groupId) {
    final subscription = _subscriptions.remove(groupId);
    if (subscription != null) unawaited(subscription.cancel());

    _itemsByGroup.remove(groupId);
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

  /// Saves a change to a group the user owns. The updated list arrives through
  /// the group's stream.
  @protected
  Future<bool> save(String groupId, Future<void> Function() change) async {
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
      debugPrint('$runtimeType change failed: $error');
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
