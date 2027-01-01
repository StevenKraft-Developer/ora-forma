import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../colors.dart';
import '../providers/group_meeting_provider.dart';
import '../utils/meeting_time.dart';

/// Shows the user's next group meeting, or nothing when there is none.
class HomeMeetingCard extends StatelessWidget {
  const HomeMeetingCard({super.key});

  static const _bodyColor = Color(0xC8F8F4E8);

  @override
  Widget build(BuildContext context) {
    // Nullable so Home can be tested without group meetings.
    final provider = context.watch<GroupMeetingProvider?>();
    if (provider == null) return const SizedBox.shrink();

    final next = provider.next;
    // Home already reports when the groups themselves could not be loaded.
    final showError = provider.hasLoadError && !provider.groupsFailed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showError)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'Some group meetings could not be loaded. '
              'Open the Group tab to try again.',
            ),
          ),
        if (next != null)
          _buildCard(
            context,
            groupName: next.group.name,
            time: meetingTimeLabel(
              context,
              next.meeting.startsAt,
              now: provider.now,
            ),
            title: next.meeting.title,
            location: next.meeting.location,
          ),
      ],
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required String groupName,
    required String time,
    required String title,
    required String? location,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final bodyStyle = textTheme.bodySmall?.copyWith(
      fontSize: 13,
      height: 1.55,
      color: _bodyColor,
    );

    return Container(
      key: const ValueKey('home-next-meeting'),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [OraColors.primary, OraColors.primaryDeep],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color.fromRGBO(41, 68, 58, 0.22),
            blurRadius: 40,
            offset: Offset(0, 18),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              'Next meeting · $groupName',
              style: textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: const Color(0xFFF1E6BB),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            time,
            style: textTheme.titleMedium?.copyWith(
              fontSize: 20,
              color: const Color(0xFFF8F4E8),
            ),
          ),
          const SizedBox(height: 6),
          Text(title, style: bodyStyle),
          if (location != null) Text(location, style: bodyStyle),
        ],
      ),
    );
  }
}
