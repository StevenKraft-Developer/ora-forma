import 'dart:async';

import 'package:flutter/material.dart' show DateUtils;

import '../models/group.dart';
import '../models/group_meeting.dart';
import '../services/group_meeting_service.dart';
import 'group_content_provider.dart';

/// Keeps the meetings of every group the signed-in user belongs to up to date.
class GroupMeetingProvider extends GroupContentProvider<GroupMeeting> {
  GroupMeetingProvider(this._service, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    _lastTick = _clock();
    // Frequent wall-clock checks also catch up after the app was suspended.
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) => _onTick());
  }

  final GroupMeetingService _service;
  final DateTime Function() _clock;

  late final Timer _ticker;
  late DateTime _lastTick;

  DateTime get now => _clock();

  @override
  Stream<List<GroupMeeting>> watchGroup(Group group) {
    return _service.watchMeetings(group);
  }

  /// Current and upcoming meetings, soonest first, cancelled ones included.
  List<GroupMeeting> upcoming(String groupId) {
    final current = now;

    return [
      for (final meeting in itemsFor(groupId))
        if (meeting.isVisibleAt(current)) meeting,
    ];
  }

  /// The soonest meeting across all groups that has not been cancelled.
  ({Group group, GroupMeeting meeting})? get next {
    ({Group group, GroupMeeting meeting})? soonest;

    for (final group in groups) {
      for (final meeting in upcoming(group.id)) {
        if (meeting.isCancelled) continue;

        if (soonest == null ||
            meeting.startsAt.isBefore(soonest.meeting.startsAt)) {
          soonest = (group: group, meeting: meeting);
        }
      }
    }

    return soonest;
  }

  /// Refreshes screens when a meeting ends or "Tomorrow" becomes "Today".
  void _onTick() {
    final previous = _lastTick;
    final current = now;
    _lastTick = current;

    final meetingEnded = groups.any(
      (group) => itemsFor(group.id).any(
        (meeting) =>
            meeting.isVisibleAt(previous) && !meeting.isVisibleAt(current),
      ),
    );

    if (meetingEnded || !DateUtils.isSameDay(previous, current)) {
      notifyListeners();
    }
  }

  Future<bool> addMeeting({
    required String groupId,
    required MeetingDetails details,
  }) {
    return save(
      groupId,
      () => _service.createMeeting(groupId: groupId, details: details),
    );
  }

  Future<bool> updateMeeting({
    required String groupId,
    required String meetingId,
    required MeetingDetails details,
  }) {
    return save(
      groupId,
      () => _service.updateMeeting(
        groupId: groupId,
        meetingId: meetingId,
        details: details,
      ),
    );
  }

  Future<bool> setCancelled({
    required String groupId,
    required String meetingId,
    required bool cancelled,
  }) {
    return save(
      groupId,
      () => _service.setCancelled(
        groupId: groupId,
        meetingId: meetingId,
        cancelled: cancelled,
      ),
    );
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }
}
