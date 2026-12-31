import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../models/group.dart';
import '../models/group_habit.dart';
import '../models/habit.dart';
import 'group_habit_service.dart';

/// Reads group habits from Firestore. Every change goes through a Cloud
/// Function, which verifies that the caller owns the group.
class FirestoreGroupHabitService implements GroupHabitService {
  FirestoreGroupHabitService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _functions;

  @override
  Stream<List<GroupHabit>> watchHabits(Group group) {
    return _firestore
        .collection('groups')
        .doc(group.id)
        .collection('habits')
        .orderBy('sortOrder')
        .snapshots()
        .map(
          (snapshot) => [
            for (final document in snapshot.docs)
              _parse(group, document.id, document.data()),
          ],
        );
  }

  static GroupHabit _parse(Group group, String id, Map<String, dynamic> data) {
    final periods = data['activePeriods'] as List<dynamic>;

    return GroupHabit(
      groupId: group.id,
      habit: Habit(
        id: id,
        title: data['title'] as String,
        description: data['description'] as String?,
        sortOrder: (data['sortOrder'] as num).toInt(),
        isArchived: data['isArchived'] as bool,
      ),
      activePeriods: [
        for (final period in periods.cast<Map<dynamic, dynamic>>())
          ActivePeriod(
            from: (period['from'] as Timestamp).toDate(),
            to: (period['to'] as Timestamp?)?.toDate(),
          ),
      ],
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      memberSince: group.joinedAt,
    );
  }

  @override
  Future<void> createHabit({
    required String groupId,
    required String title,
    String? description,
  }) {
    return _call('createGroupHabit', {
      'groupId': groupId,
      'title': title,
      'description': description,
    });
  }

  @override
  Future<void> updateHabit({
    required String groupId,
    required String habitId,
    required String title,
    String? description,
  }) {
    return _call('updateGroupHabit', {
      'groupId': groupId,
      'habitId': habitId,
      'title': title,
      'description': description,
    });
  }

  @override
  Future<void> setArchived({
    required String groupId,
    required String habitId,
    required bool archived,
  }) {
    return _call('setGroupHabitArchived', {
      'groupId': groupId,
      'habitId': habitId,
      'archived': archived,
    });
  }

  @override
  Future<void> deleteHabit({required String groupId, required String habitId}) {
    return _call('deleteGroupHabit', {'groupId': groupId, 'habitId': habitId});
  }

  Future<void> _call(String name, Map<String, dynamic> arguments) async {
    final functions = _functions ?? FirebaseFunctions.instance;
    await functions.httpsCallable(name).call<dynamic>(arguments);
  }
}
