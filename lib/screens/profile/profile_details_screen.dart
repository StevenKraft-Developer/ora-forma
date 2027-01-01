import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../colors.dart';
import '../../providers/auth_provider.dart';
import '../../providers/user_profile_provider.dart';

class ProfileDetailsScreen extends StatefulWidget {
  const ProfileDetailsScreen({super.key});

  @override
  State<ProfileDetailsScreen> createState() => _ProfileDetailsScreenState();
}

class _ProfileDetailsScreenState extends State<ProfileDetailsScreen> {
  static const int _maxNameLength = 80;

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  String? _syncedUid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<UserProfileProvider>().profile;
    if (profile != null && profile.uid != _syncedUid) {
      _syncedUid = profile.uid;
      _nameController.text = profile.displayName;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String? _validateName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Enter your display name.';
    if (name.length > _maxNameLength) {
      return 'Use $_maxNameLength characters or fewer.';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<UserProfileProvider>();

    try {
      await provider.updateDisplayName(_nameController.text);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Display name updated.')),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not update your name. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<UserProfileProvider>();
    final authUser = context.watch<AuthProvider>().user;
    final profile = provider.profile;

    final email = (profile?.email.isNotEmpty ?? false)
        ? profile!.email
        : (authUser?.email ?? '');

    final unchanged =
        profile != null && _nameController.text.trim() == profile.displayName;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile Details')),
      body: SafeArea(
        child: provider.isLoading && profile == null
            ? const Center(child: CircularProgressIndicator())
            : profile == null
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Your profile is not available right now. '
                    'Please go back and try again.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _nameController,
                          enabled: !provider.isSaving,
                          textInputAction: TextInputAction.done,
                          maxLength: _maxNameLength,
                          decoration: const InputDecoration(
                            labelText: 'Display name',
                            helperText:
                                'Other members of your groups will see this name.',
                            helperMaxLines: 2,
                          ),
                          validator: _validateName,
                          onChanged: (_) => setState(() {}),
                          onFieldSubmitted: (_) {
                            if (!provider.isSaving && !unchanged) _save();
                          },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: ValueKey('email-$email'),
                          initialValue: email,
                          readOnly: true,
                          enabled: false,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            helperText: 'Your email cannot be changed here.',
                            suffixIcon: Icon(
                              Icons.lock_outline_rounded,
                              color: OraColors.muted,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        ElevatedButton(
                          onPressed: provider.isSaving || unchanged
                              ? null
                              : _save,
                          child: provider.isSaving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Save changes'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
