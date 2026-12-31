import 'package:flutter/foundation.dart';

import 'habit.dart';

/// A span during which a group habit was active. [to] is null while it is.
@immutable
class ActivePeriod {
  const ActivePeriod({required this.from, this.to});

  final DateTime from;
  final DateTime? to;

  @override
  bool operator ==(Object other) =>
      other is ActivePeriod && from == other.from && to == other.to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// A habit the group owner set for every member.
@immutable
class GroupHabit {
  const GroupHabit({
    required this.groupId,
    required this.habit,
    required this.activePeriods,
    this.createdAt,
    this.memberSince,
  });

  /// The server refuses to delete habits older than this.
  static const deleteWindow = Duration(hours: 24);

  final String groupId;
  final Habit habit;
  final List<ActivePeriod> activePeriods;
  final DateTime? createdAt;

  /// When the signed-in user joined the group.
  final DateTime? memberSince;

  String get id => habit.id;
  bool get isArchived => habit.isArchived;

  bool canDelete(DateTime now) {
    final created = createdAt;
    return created != null && now.difference(created) < deleteWindow;
  }

  /// Whether missing this habit on [day] breaks the user's full-routine streak.
  ///
  /// The days it was added, restored, or archived, and the day the user joined,
  /// are optional. A late change by the owner must not cost anyone a streak.
  bool isRequiredOn(DateTime day) {
    final date = _dateOnly(day);
    final joined = memberSince;

    if (joined != null && !_dateOnly(joined).isBefore(date)) return false;

    return activePeriods.any((period) {
      final to = period.to;

      return _dateOnly(period.from).isBefore(date) &&
          (to == null || date.isBefore(_dateOnly(to)));
    });
  }

  static DateTime _dateOnly(DateTime value) {
    final local = value.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  @override
  bool operator ==(Object other) =>
      other is GroupHabit &&
      groupId == other.groupId &&
      habit == other.habit &&
      createdAt == other.createdAt &&
      memberSince == other.memberSince &&
      listEquals(activePeriods, other.activePeriods);

  @override
  int get hashCode => Object.hash(
    groupId,
    habit,
    createdAt,
    memberSince,
    Object.hashAll(activePeriods),
  );
}
