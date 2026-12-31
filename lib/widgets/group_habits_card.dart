import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../colors.dart';
import '../models/group.dart';
import '../providers/auth_provider.dart';
import '../providers/group_habit_provider.dart';
import '../screens/groups/manage_group_habits_screen.dart';

/// Shows a group's active habits, with a manage button for its owner.
class GroupHabitsCard extends StatelessWidget {
  const GroupHabitsCard({super.key, required this.group});

  final Group group;

  void _openManage(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final uid = auth.user?.uid;

    if (uid == null || auth.isLoading) return;

    final version = auth.sessionVersion;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ManageGroupHabitsScreen(
          uid: uid,
          sessionVersion: version,
          groupId: group.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Nullable so screens can be tested without group habits.
    final provider = context.watch<GroupHabitProvider?>();
    if (provider == null) return const SizedBox.shrink();

    final textTheme = Theme.of(context).textTheme;
    final failed = provider.hasFailed(group.id);
    final loaded = provider.isLoaded(group.id);
    final habits = provider.activeHabits(group.id);

    return Card(
      color: OraColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Group habits',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: OraColors.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Only you can see your own check-ins and streaks.',
              style: textTheme.bodySmall?.copyWith(color: OraColors.muted),
            ),
            const SizedBox(height: 12),
            if (failed) ...[
              const Text('Group habits could not be loaded.'),
              TextButton(
                onPressed: () => provider.retry(group.id),
                child: const Text('Try again'),
              ),
            ] else if (!loaded)
              const Text('Loading group habits…')
            else if (habits.isEmpty)
              const Text('No group habits have been set yet.')
            else
              for (final groupHabit in habits)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('• ${groupHabit.habit.title}'),
                ),
            if (group.isOwner) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('manage-group-habits'),
                onPressed: () => _openManage(context),
                icon: const Icon(Icons.checklist_rounded),
                label: const Text('Manage group habits'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
