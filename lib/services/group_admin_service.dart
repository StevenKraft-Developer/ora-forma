import '../models/group_member.dart';

/// Lists a group's members, and lets its owner manage the group.
abstract interface class GroupAdminService {
  /// Any member may list the group. The owner comes first, then by name.
  Future<List<GroupMember>> listMembers({required String groupId});

  Future<void> removeMember({
    required String groupId,
    required String memberUid,
  });

  Future<void> transferOwnership({
    required String groupId,
    required String memberUid,
  });

  Future<void> deleteGroup({
    required String groupId,
    required String groupName,
  });
}
