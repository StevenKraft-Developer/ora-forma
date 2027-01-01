import '../models/group.dart';
import '../models/group_meeting.dart';

abstract interface class GroupMeetingService {
  /// Emits the group's current and upcoming meetings, soonest first.
  Stream<List<GroupMeeting>> watchMeetings(Group group);

  Future<void> createMeeting({
    required String groupId,
    required MeetingDetails details,
  });

  Future<void> updateMeeting({
    required String groupId,
    required String meetingId,
    required MeetingDetails details,
  });

  Future<void> setCancelled({
    required String groupId,
    required String meetingId,
    required bool cancelled,
  });
}
