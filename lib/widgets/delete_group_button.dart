import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/group.dart';
import '../providers/auth_provider.dart';
import '../providers/group_provider.dart';
import '../services/group_admin_service.dart';

/// Lets an owner permanently delete a group after typing its name.
class DeleteGroupButton extends StatelessWidget {
  const DeleteGroupButton({super.key, required this.group});

  final Group group;

  Future<void> _delete(BuildContext context, GroupAdminService service) async {
    final auth = context.read<AuthProvider>();
    final groups = context.read<GroupProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final version = auth.sessionVersion;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteGroupDialog(groupName: group.name),
    );

    if (confirmed != true || auth.sessionVersion != version) return;

    final deleted = await groups.manageGroup(
      () => service.deleteGroup(groupId: group.id, groupName: group.name),
      failureMessage: 'The group could not be deleted. Please try again.',
    );

    if (deleted && auth.sessionVersion == version) {
      messenger.showSnackBar(
        SnackBar(content: Text('${group.name} was deleted.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Nullable so screens can be tested without group management.
    final service = context.read<GroupAdminService?>();
    if (service == null) return const SizedBox.shrink();

    final groups = context.watch<GroupProvider>();
    final busy = groups.isLoading || groups.isSubmitting;

    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        key: const ValueKey('delete-group'),
        style: OutlinedButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: busy ? null : () => _delete(context, service),
        icon: const Icon(Icons.delete_outline_rounded),
        label: const Text('Delete group'),
      ),
    );
  }
}

class _DeleteGroupDialog extends StatefulWidget {
  const _DeleteGroupDialog({required this.groupName});

  final String groupName;

  @override
  State<_DeleteGroupDialog> createState() => _DeleteGroupDialogState();
}

class _DeleteGroupDialogState extends State<_DeleteGroupDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete group?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The group, its habits, meetings, and memberships will be '
              'permanently deleted for everyone. This cannot be undone.\n\n'
              'Members keep their own check-in history.',
            ),
            const SizedBox(height: 16),
            Text('To confirm, type: ${widget.groupName}'),
            TextField(
              key: const ValueKey('delete-group-name'),
              controller: _name,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Group name'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder(
          valueListenable: _name,
          builder: (context, value, _) => FilledButton(
            key: const ValueKey('confirm-delete-group'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: value.text.trim() == widget.groupName.trim()
                ? () => Navigator.of(context).pop(true)
                : null,
            child: const Text('Delete group'),
          ),
        ),
      ],
    );
  }
}
