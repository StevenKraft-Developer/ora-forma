import '../models/group.dart';
import '../models/group_habit.dart';
import '../services/group_habit_service.dart';
import 'group_content_provider.dart';

/// Keeps the habits of every group the signed-in user belongs to up to date.
class GroupHabitProvider extends GroupContentProvider<GroupHabit> {
  GroupHabitProvider(this._service);

  final GroupHabitService _service;

  @override
  Stream<List<GroupHabit>> watchGroup(Group group) {
    return _service.watchHabits(group);
  }

  /// Every known habit, archived ones included, for streak calculations.
  List<GroupHabit> get allHabits => [
    for (final group in groups) ...itemsFor(group.id),
  ];

  List<GroupHabit> activeHabits(String groupId) => [
    for (final habit in itemsFor(groupId))
      if (!habit.isArchived) habit,
  ];

  List<GroupHabit> archivedHabits(String groupId) => [
    for (final habit in itemsFor(groupId))
      if (habit.isArchived) habit,
  ];

  Future<bool> addHabit({
    required String groupId,
    required String title,
    String? description,
  }) {
    return save(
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
    return save(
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
    return save(
      groupId,
      () => _service.setArchived(
        groupId: groupId,
        habitId: habitId,
        archived: archived,
      ),
    );
  }

  Future<bool> deleteHabit({required String groupId, required String habitId}) {
    return save(
      groupId,
      () => _service.deleteHabit(groupId: groupId, habitId: habitId),
    );
  }
}
