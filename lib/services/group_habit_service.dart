import '../models/group.dart';
import '../models/group_habit.dart';

abstract interface class GroupHabitService {
  /// Emits the group's habits, archived ones included, whenever they change.
  Stream<List<GroupHabit>> watchHabits(Group group);

  Future<void> createHabit({
    required String groupId,
    required String title,
    String? description,
  });

  Future<void> updateHabit({
    required String groupId,
    required String habitId,
    required String title,
    String? description,
  });

  Future<void> setArchived({
    required String groupId,
    required String habitId,
    required bool archived,
  });

  Future<void> deleteHabit({required String groupId, required String habitId});
}
