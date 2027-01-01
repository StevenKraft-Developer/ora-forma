import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../colors.dart';
import '../../providers/auth_provider.dart';
import '../../providers/group_provider.dart';
import '../../services/account_service.dart';

/// Explains what deleting an account does, and asks for the password.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();

  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  static String _message(AccountDeletionFailure failure) => switch (failure) {
    AccountDeletionFailure.wrongPassword =>
      'That password is not correct. Please try again.',
    AccountDeletionFailure.tooManyAttempts =>
      'Too many attempts. Wait a few minutes, then try again.',
    AccountDeletionFailure.offline =>
      'Check your internet connection, then try again.',
    AccountDeletionFailure.ownsGroups =>
      'You still own a group. Transfer or delete it first.',
    AccountDeletionFailure.unknown =>
      'Your account could not be deleted. Please try again.',
  };

  Future<void> _delete() async {
    if (_deleting || _password.text.isEmpty) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    setState(() {
      _deleting = true;
      _error = null;
    });

    var failure = AccountDeletionFailure.unknown;
    try {
      await context.read<AccountService>().deleteAccount(
        password: _password.text,
      );

      // The welcome screen is now underneath this one.
      navigator.popUntil((route) => route.isFirst);
      messenger.showSnackBar(
        const SnackBar(content: Text('Your account was deleted.')),
      );
      return;
    } on AccountDeletionException catch (error) {
      failure = error.failure;
    } catch (error) {
      debugPrint('Account deletion failed: $error');
    }

    if (!mounted) return;

    setState(() {
      _deleting = false;
      _error = _message(failure);
    });

    if (failure == AccountDeletionFailure.ownsGroups) {
      await context.read<GroupProvider>().refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final email = context.watch<AuthProvider>().user?.email ?? '';
    final ownedGroups = [
      for (final group in context.watch<GroupProvider>().groups)
        if (group.isOwner) group,
    ];

    return PopScope(
      canPop: !_deleting,
      child: Scaffold(
        appBar: AppBar(title: const Text('Delete Account')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'This permanently deletes:',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '• Your sign-in and profile\n'
                '• Your habits, check-ins, and streaks\n'
                '• Your group memberships\n\n'
                'This cannot be undone.',
                style: TextStyle(height: 1.5),
              ),
              const SizedBox(height: 24),
              // Deleting changes the group list, so keep the form until done.
              if (ownedGroups.isNotEmpty && !_deleting) ...[
                Text(
                  'You own a group',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Before deleting your account, open the Group tab and '
                  'transfer or delete:',
                ),
                const SizedBox(height: 8),
                for (final group in ownedGroups) Text('• ${group.name}'),
              ] else ...[
                Text('Enter the password for $email to confirm.'),
                TextField(
                  key: const ValueKey('delete-account-password'),
                  controller: _password,
                  enabled: !_deleting,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: const TextStyle(color: OraColors.destructive),
                  ),
                ],
                const SizedBox(height: 24),
                ValueListenableBuilder(
                  valueListenable: _password,
                  builder: (context, value, _) => FilledButton(
                    key: const ValueKey('confirm-delete-account'),
                    style: FilledButton.styleFrom(
                      backgroundColor: OraColors.destructive,
                    ),
                    onPressed: _deleting || value.text.isEmpty ? null : _delete,
                    child: Text(
                      _deleting ? 'Deleting…' : 'Permanently delete account',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
