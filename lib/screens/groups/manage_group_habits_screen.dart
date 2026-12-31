import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/group.dart';
import '../../models/group_habit.dart';
import '../../providers/auth_provider.dart';
import '../../providers/group_habit_provider.dart';
import '../../widgets/habit_form_sheet.dart';

/// Lets a group owner set the habits every member practices.
class ManageGroupHabitsScreen extends StatefulWidget {
  const ManageGroupHabitsScreen({
    super.key,
    required this.uid,
    required this.sessionVersion,
    required this.groupId,
  });

  final String uid;
  final int sessionVersion;
  final String groupId;

  @override
  State<ManageGroupHabitsScreen> createState() =>
      _ManageGroupHabitsScreenState();
}

class _ManageGroupHabitsScreenState extends State<ManageGroupHabitsScreen> {
  bool _matchesSession(AuthProvider auth) {
    return auth.user?.uid == widget.uid &&
        auth.sessionVersion == widget.sessionVersion;
  }

  bool get _isCurrentSession {
    return mounted && _matchesSession(context.read<AuthProvider>());
  }

  Group? _ownedGroup(GroupHabitProvider provider) {
    for (final group in provider.groups) {
      if (group.id == widget.groupId && group.isOwner) return group;
    }

    return null;
  }

  Future<void> _openForm([GroupHabit? groupHabit]) async {
    if (!_isCurrentSession) return;

    final provider = context.read<GroupHabitProvider>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => HabitFormSheet(
        uid: widget.uid,
        sessionVersion: widget.sessionVersion,
        habit: groupHabit?.habit,
        onSave: (title, description) {
          if (!_isCurrentSession) return Future.value(false);

          if (groupHabit == null) {
            return provider.addHabit(
              groupId: widget.groupId,
              title: title,
              description: description,
            );
          }

          return provider.updateHabit(
            groupId: widget.groupId,
            habitId: groupHabit.id,
            title: title,
            description: description,
          );
        },
      ),
    );
  }

  Future<void> _setArchived(GroupHabit habit) {
    return _change(
      (provider) => provider.setArchived(
        groupId: widget.groupId,
        habitId: habit.id,
        archived: !habit.isArchived,
      ),
      successMessage: habit.isArchived
          ? 'Habit restored for the group.'
          : 'Habit archived for the group. Members keep their history.',
    );
  }

  Future<void> _delete(GroupHabit habit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete group habit?'),
        content: Text(
          '"${habit.habit.title}" will be permanently removed for everyone in '
          'the group. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-group-habit'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _change(
      (provider) =>
          provider.deleteHabit(groupId: widget.groupId, habitId: habit.id),
      successMessage: 'Group habit deleted.',
    );
  }

  Future<void> _change(
    Future<bool> Function(GroupHabitProvider provider) change, {
    required String successMessage,
  }) async {
    if (!_isCurrentSession) return;

    final saved = await change(context.read<GroupHabitProvider>());

    if (!mounted || !_isCurrentSession) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? successMessage
              : 'The group habit could not be changed. Please try again.',
        ),
      ),
    );
  }

  Widget _habitTile(GroupHabit groupHabit, bool busy) {
    final habit = groupHabit.habit;

    return ListTile(
      key: ValueKey('manage-group-habit-${habit.id}'),
      title: Text(habit.title),
      subtitle: habit.description == null ? null : Text(habit.description!),
      trailing: PopupMenuButton<String>(
        tooltip: 'Actions for ${habit.title}',
        enabled: !busy,
        onSelected: (action) {
          switch (action) {
            case 'edit':
              _openForm(groupHabit);
            case 'archive':
              _setArchived(groupHabit);
            case 'delete':
              _delete(groupHabit);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'edit', child: Text('Edit')),
          PopupMenuItem(
            value: 'archive',
            child: Text(habit.isArchived ? 'Restore' : 'Archive'),
          ),
          if (groupHabit.canDelete(DateTime.now()))
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final provider = context.watch<GroupHabitProvider>();
    final group = _ownedGroup(provider);

    if (!_matchesSession(auth) || group == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Group Habits')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Your account or group changed. '
              'Close this screen and reopen it from your group.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final loaded = provider.isLoaded(group.id);
    final busy = provider.isSaving;
    final active = provider.activeHabits(group.id);
    final archived = provider.archivedHabits(group.id);

    const headingStyle = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);

    final Widget body;

    if (provider.hasFailed(group.id)) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Group habits could not be loaded.'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => provider.retry(group.id),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    } else if (!loaded) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (busy) const LinearProgressIndicator(),
          Text(group.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'Everyone in the group sees these habits. Each member checks them '
            'off privately, so you will not see their progress.',
          ),
          const SizedBox(height: 16),
          const Text('Active', style: headingStyle),
          if (active.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('No active group habits yet.'),
            ),
          for (final habit in active) _habitTile(habit, busy),
          if (archived.isNotEmpty) ...[
            const Divider(height: 32),
            const Text('Archived', style: headingStyle),
            for (final habit in archived) _habitTile(habit, busy),
          ],
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Group Habits'),
        actions: [
          IconButton(
            key: const ValueKey('add-group-habit'),
            tooltip: 'Add group habit',
            onPressed: loaded && !busy ? () => _openForm() : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: SafeArea(child: body),
    );
  }
}
