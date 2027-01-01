import 'package:flutter/foundation.dart';

import 'group.dart';

@immutable
class GroupMember {
  const GroupMember({
    required this.uid,
    required this.name,
    required this.role,
  });

  final String uid;

  /// Empty when the member has not set a display name.
  final String name;
  final GroupRole role;

  bool get isOwner => role == GroupRole.owner;
  String get label => name.isEmpty ? 'Name not set' : name;
}
