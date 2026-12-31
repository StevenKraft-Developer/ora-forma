import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/habit.dart';
import '../../providers/auth_provider.dart';
import '../../providers/habit_provider.dart';
import '../../widgets/habit_form_sheet.dart';

class ManageHabitsScreen extends StatefulWidget {
  const ManageHabitsScreen({
    super.key,
    required this.uid,
    required this.sessionVersion,
  });

  final String uid;
  final int sessionVersion;

  @override
  State<ManageHabitsScreen> createState() => _ManageHabitsScreenState();
}

class _ManageHabitsScreenState extends State<ManageHabitsScreen> {
  bool _matchesSession(AuthProvider auth) {
    return auth.user?.uid == widget.uid &&
        auth.sessionVersion == widget.sessionVersion;
  }

  bool get _isCurrentSession {
    return mounted && _matchesSession(context.read<AuthProvider>());
  }

  Future<void> _openForm([Habit? habit]) async {
    if (!_isCurrentSession) return;

    final provider = context.read<HabitProvider>();
    if (!provider.isLoaded || provider.isSaving) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => HabitFormSheet(
        uid: widget.uid,
        sessionVersion: widget.sessionVersion,
        habit: habit,
        onSave: (title, description) {
          if (!_isCurrentSession) return Future.value(false);

          if (habit == null) {
            return provider.addHabit(
              uid: widget.uid,
              title: title,
              description: description,
            );
          }

          return provider.updateHabit(
            uid: widget.uid,
            habitId: habit.id,
            title: title,
            description: description,
          );
        },
      ),
    );
  }

  Future<void> _setArchived(Habit habit) async {
    if (!_isCurrentSession) return;

    final provider = context.read<HabitProvider>();
    if (!provider.isLoaded || provider.isSaving) return;

    try {
      final saved = habit.isArchived
          ? await provider.unarchiveHabit(habit.id, uid: widget.uid)
          : await provider.archiveHabit(habit.id, uid: widget.uid);

      if (!mounted) return;
      if (!_isCurrentSession) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? habit.isArchived
                      ? 'Habit restored.'
                      : 'Habit archived. Progress history was preserved.'
                : 'The habit could not be changed. Please try again.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      if (!_isCurrentSession) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The habit could not be saved. Please try again.'),
        ),
      );
    }
  }

  Widget _habitTile(Habit habit, bool busy) {
    return ListTile(
      key: ValueKey('manage-habit-${habit.id}'),
      title: Text(habit.title),
      subtitle: habit.description == null ? null : Text(habit.description!),
      trailing: PopupMenuButton<String>(
        tooltip: 'Actions for ${habit.title}',
        enabled: !busy,
        onSelected: (action) {
          if (action == 'edit') {
            _openForm(habit);
          } else {
            _setArchived(habit);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'edit', child: Text('Edit')),
          PopupMenuItem(
            value: 'archive',
            child: Text(habit.isArchived ? 'Restore' : 'Archive'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    if (!_matchesSession(auth)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Manage Habits')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Your account session changed. '
              'Close this screen and reopen Manage Habits.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final provider = context.watch<HabitProvider>();

    if (provider.loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Manage Habits')),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(provider.loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const ValueKey('retry-habit-load'),
                    onPressed: () {
                      if (!_isCurrentSession) return;

                      context.read<HabitProvider>().retryLoadHabits(widget.uid);
                    },
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final ready = provider.isLoaded && !provider.isLoading;
    final busy = provider.isSaving;
    final active = provider.activeHabits;
    final archived = provider.archivedHabits;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Habits'),
        actions: [
          IconButton(
            key: const ValueKey('add-habit'),
            tooltip: 'Add habit',
            onPressed: ready && !busy ? () => _openForm() : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: !ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                if (busy) const LinearProgressIndicator(),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Active',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
                if (active.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'No active habits. Add a habit or restore one below.',
                    ),
                  )
                else
                  for (final habit in active) _habitTile(habit, busy),
                if (archived.isNotEmpty) ...[
                  const Divider(height: 32),
                  const Text(
                    'Archived',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Archived habits stay out of your daily routine. '
                    'Their progress history is preserved.',
                  ),
                  const SizedBox(height: 8),
                  for (final habit in archived) _habitTile(habit, busy),
                ],
              ],
            ),
    );
  }
}
