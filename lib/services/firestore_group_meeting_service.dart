import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../models/group.dart';
import '../models/group_meeting.dart';
import 'group_meeting_service.dart';

/// Reads group meetings from Firestore. Every change goes through a Cloud
/// Function, which verifies that the caller owns the group.
class FirestoreGroupMeetingService implements GroupMeetingService {
  FirestoreGroupMeetingService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _functions;

  @override
  Stream<List<GroupMeeting>> watchMeetings(Group group) {
    final earliestStart = DateTime.now().subtract(
      GroupMeeting.visibleAfterStart,
    );

    return _firestore
        .collection('groups')
        .doc(group.id)
        .collection('meetings')
        .where('startsAt', isGreaterThan: Timestamp.fromDate(earliestStart))
        .orderBy('startsAt')
        .snapshots()
        .map(
          (snapshot) => [
            for (final document in snapshot.docs)
              _parse(document.id, document.data()),
          ],
        );
  }

  static GroupMeeting _parse(String id, Map<String, dynamic> data) {
    return GroupMeeting(
      id: id,
      title: data['title'] as String,
      startsAt: (data['startsAt'] as Timestamp).toDate(),
      location: data['location'] as String?,
      notes: data['notes'] as String?,
      isCancelled: data['isCancelled'] as bool,
    );
  }

  @override
  Future<void> createMeeting({
    required String groupId,
    required MeetingDetails details,
  }) {
    return _call('createGroupMeeting', {
      'groupId': groupId,
      ..._arguments(details),
    });
  }

  @override
  Future<void> updateMeeting({
    required String groupId,
    required String meetingId,
    required MeetingDetails details,
  }) {
    return _call('updateGroupMeeting', {
      'groupId': groupId,
      'meetingId': meetingId,
      ..._arguments(details),
    });
  }

  @override
  Future<void> setCancelled({
    required String groupId,
    required String meetingId,
    required bool cancelled,
  }) {
    return _call('setGroupMeetingCancelled', {
      'groupId': groupId,
      'meetingId': meetingId,
      'cancelled': cancelled,
    });
  }

  static Map<String, dynamic> _arguments(MeetingDetails details) => {
    'title': details.title,
    'startsAt': details.startsAt.toUtc().toIso8601String(),
    'location': details.location,
    'notes': details.notes,
  };

  Future<void> _call(String name, Map<String, dynamic> arguments) async {
    final functions = _functions ?? FirebaseFunctions.instance;
    await functions.httpsCallable(name).call<dynamic>(arguments);
  }
}
