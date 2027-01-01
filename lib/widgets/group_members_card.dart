import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../colors.dart';
import '../models/group.dart';
import '../models/group_member.dart';
import '../providers/auth_provider.dart';
import '../providers/group_provider.dart';
import '../services/group_admin_service.dart';

/// Shows who is in a group. Its owner can remove members or hand it over.
///
/// Give this a key per group, so each group loads its own members.
class GroupMembersCard extends StatefulWidget {
  const GroupMembersCard({super.key, required this.group});

  final Group group;

  @override
  State<GroupMembersCard> createState() => _GroupMembersCardState();
}

class _GroupMembersCardState extends State<GroupMembersCard> {
  // Nullable so screens can be tested without group management.
  late final GroupAdminService? _service = context.read<GroupAdminService?>();

  List<GroupMember>? _members;
  bool _failed = false;
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(GroupMembersCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Each reload of the user's groups creates new Group objects.
    if (!identical(oldWidget.group, widget.group)) _load();
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null) return;

    final version = ++_loadVersion;

    List<GroupMember>? members;
    try {
      members = await service.listMembers(groupId: widget.group.id);
    } catch (error) {
      debugPrint('Group members failed to load: $error');
    }

    if (!mounted || version != _loadVersion) return;
    setState(() {
      _members = members;
      _failed = members == null;
    });
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  Future<void> _confirmAndRun({
    required String title,
    required String message,
    required String action,
    required Future<void> Function() change,
    required String successMessage,
    required String failureMessage,
  }) async {
    final auth = context.read<AuthProvider>();
    final groups = context.read<GroupProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final version = auth.sessionVersion;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-member-change'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );

    if (confirmed != true || auth.sessionVersion != version) return;

    final changed = await groups.manageGroup(
      change,
      failureMessage: failureMessage,
    );

    if (changed && auth.sessionVersion == version) {
      messenger.showSnackBar(SnackBar(content: Text(successMessage)));
    }
  }

  Future<void> _remove(GroupMember member) {
    return _confirmAndRun(
      title: 'Remove ${member.label}?',
      message:
          'They will lose access to ${widget.group.name}. To come back, they '
          'will need a new invitation from you.',
      action: 'Remove',
      change: () => _service!.removeMember(
        groupId: widget.group.id,
        memberUid: member.uid,
      ),
      successMessage: '${member.label} was removed.',
      failureMessage: 'The member could not be removed. Please try again.',
    );
  }

  Future<void> _transfer(GroupMember member) {
    return _confirmAndRun(
      title: 'Make ${member.label} the owner?',
      message:
          'They will manage ${widget.group.name}, and you will become a '
          'member. Only they can make you the owner again.',
      action: 'Make owner',
      change: () => _service!.transferOwnership(
        groupId: widget.group.id,
        memberUid: member.uid,
      ),
      successMessage: '${member.label} is now the owner.',
      failureMessage: 'The owner could not be changed. Please try again.',
    );
  }

  Widget _memberTile(GroupMember member, String? uid, bool busy) {
    final isYou = member.uid == uid;
    final details = [if (isYou) 'You', if (member.isOwner) 'Owner'];

    return ListTile(
      key: ValueKey('group-member-${member.uid}'),
      contentPadding: EdgeInsets.zero,
      leading: const Icon(
        Icons.person_outline_rounded,
        color: OraColors.primary,
      ),
      title: Text(member.label),
      subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      trailing: !widget.group.isOwner || isYou
          ? null
          : PopupMenuButton<Future<void> Function(GroupMember)>(
              tooltip: 'Actions for ${member.label}',
              enabled: !busy,
              onSelected: (action) => action(member),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _transfer,
                  child: const Text('Make owner'),
                ),
                PopupMenuItem(
                  value: _remove,
                  child: const Text('Remove from group'),
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_service == null) return const SizedBox.shrink();

    final uid = context.watch<AuthProvider>().user?.uid;
    final groups = context.watch<GroupProvider>();
    final busy = groups.isLoading || groups.isSubmitting;
    final members = _members;

    return Card(
      color: OraColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              members == null ? 'Members' : 'Members (${members.length})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: OraColors.text,
              ),
            ),
            const SizedBox(height: 8),
            if (_failed) ...[
              const Text('Members could not be loaded.'),
              TextButton(onPressed: _retry, child: const Text('Try again')),
            ] else if (members == null)
              const Text('Loading members…')
            else
              for (final member in members) _memberTile(member, uid, busy),
          ],
        ),
      ),
    );
  }
}
