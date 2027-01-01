import 'package:flutter/foundation.dart';

/// What a group owner enters when scheduling a meeting.
typedef MeetingDetails = ({
  String title,
  DateTime startsAt,
  String? location,
  String? notes,
});

@immutable
class GroupMeeting {
  const GroupMeeting({
    required this.id,
    required this.title,
    required this.startsAt,
    this.location,
    this.notes,
    this.isCancelled = false,
  });

  /// Meetings have no end time, so they stay visible this long after starting
  /// for anyone running late.
  static const visibleAfterStart = Duration(hours: 2);

  final String id;
  final String title;
  final DateTime startsAt;
  final String? location;
  final String? notes;
  final bool isCancelled;

  bool isVisibleAt(DateTime now) {
    return now.isBefore(startsAt.add(visibleAfterStart));
  }
}
