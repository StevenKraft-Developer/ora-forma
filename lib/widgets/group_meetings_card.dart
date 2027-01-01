import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../colors.dart';
import '../models/group.dart';
import '../models/group_meeting.dart';
import '../providers/auth_provider.dart';
import '../providers/group_meeting_provider.dart';
import '../utils/meeting_time.dart';
import 'meeting_form_sheet.dart';

/// Shows a group's upcoming meetings, which its owner can also manage here.
class GroupMeetingsCard extends StatelessWidget {
  const GroupMeetingsCard({super.key, required this.group});

  final Group group;

  Future<void> _openForm(BuildContext context, [GroupMeeting? meeting]) async {
    final auth = context.read<AuthProvider>();
    final uid = auth.user?.uid;

    if (uid == null || auth.isLoading) return;

    final version = auth.sessionVersion;
    final provider = context.read<GroupMeetingProvider>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => MeetingFormSheet(
        uid: uid,
        sessionVersion: version,
        meeting: meeting,
        onSave: (details) => meeting == null
            ? provider.addMeeting(groupId: group.id, details: details)
            : provider.updateMeeting(
                groupId: group.id,
                meetingId: meeting.id,
                details: details,
              ),
      ),
    );
  }

  Future<void> _setCancelled(
    BuildContext context,
    GroupMeeting meeting,
    bool cancelled,
  ) async {
    final auth = context.read<AuthProvider>();
    final version = auth.sessionVersion;
    final messenger = ScaffoldMessenger.of(context);

    final saved = await context.read<GroupMeetingProvider>().setCancelled(
      groupId: group.id,
      meetingId: meeting.id,
      cancelled: cancelled,
    );

    if (!context.mounted || auth.sessionVersion != version) return;

    final String message;
    if (!saved) {
      message = 'The meeting could not be changed. Please try again.';
    } else {
      message = cancelled ? 'Meeting cancelled.' : 'Meeting restored.';
    }

    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _meetingTile(
    BuildContext context,
    GroupMeeting meeting,
    GroupMeetingProvider provider,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final cancelled = meeting.isCancelled;
    final detailStyle = textTheme.bodyMedium?.copyWith(color: OraColors.muted);

    return Padding(
      key: ValueKey('group-meeting-${meeting.id}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (cancelled)
                  Text(
                    'Cancelled',
                    style: textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                Text(
                  meetingTimeLabel(
                    context,
                    meeting.startsAt,
                    now: provider.now,
                  ),
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cancelled ? OraColors.muted : OraColors.primary,
                    decoration: cancelled ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(meeting.title, style: textTheme.bodyLarge),
                if (meeting.location != null)
                  Text(meeting.location!, style: detailStyle),
                if (meeting.notes != null)
                  Text(meeting.notes!, style: detailStyle),
              ],
            ),
          ),
          if (group.isOwner)
            PopupMenuButton<String>(
              tooltip: 'Actions for ${meeting.title}',
              enabled: !provider.isSaving,
              onSelected: (action) {
                if (action == 'edit') {
                  _openForm(context, meeting);
                } else {
                  _setCancelled(context, meeting, !cancelled);
                }
              },
              itemBuilder: (_) => [
                if (!cancelled)
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(
                  value: 'cancel',
                  child: Text(cancelled ? 'Restore' : 'Cancel meeting'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Nullable so screens can be tested without group meetings.
    final provider = context.watch<GroupMeetingProvider?>();
    if (provider == null) return const SizedBox.shrink();

    final failed = provider.hasFailed(group.id);
    final loaded = provider.isLoaded(group.id);
    final meetings = provider.upcoming(group.id);

    return Card(
      color: OraColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Upcoming meetings',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: OraColors.text,
              ),
            ),
            const SizedBox(height: 8),
            if (failed) ...[
              const Text('Group meetings could not be loaded.'),
              TextButton(
                onPressed: () => provider.retry(group.id),
                child: const Text('Try again'),
              ),
            ] else if (!loaded)
              const Text('Loading meetings…')
            else if (meetings.isEmpty)
              const Text('No meetings are scheduled.')
            else
              for (final meeting in meetings)
                _meetingTile(context, meeting, provider),
            if (group.isOwner) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('schedule-meeting'),
                onPressed: loaded && !provider.isSaving
                    ? () => _openForm(context)
                    : null,
                icon: const Icon(Icons.event_outlined),
                label: const Text('Schedule meeting'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
