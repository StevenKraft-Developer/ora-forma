import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/habit.dart';
import '../providers/auth_provider.dart';

/// Title and description form used for both personal and group habits.
class HabitFormSheet extends StatefulWidget {
  const HabitFormSheet({
    super.key,
    required this.uid,
    required this.sessionVersion,
    required this.habit,
    required this.onSave,
  });

  final String uid;
  final int sessionVersion;
  final Habit? habit;
  final Future<bool> Function(String title, String? description) onSave;

  @override
  State<HabitFormSheet> createState() => _HabitFormSheetState();
}

class _HabitFormSheetState extends State<HabitFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _title;
  late final TextEditingController _description;

  bool _saving = false;
  String? _error;

  bool _matchesSession(AuthProvider auth) {
    return auth.user?.uid == widget.uid &&
        auth.sessionVersion == widget.sessionVersion;
  }

  bool get _isCurrentSession {
    return mounted && _matchesSession(context.read<AuthProvider>());
  }

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.habit?.title ?? '');
    _description = TextEditingController(text: widget.habit?.description ?? '');
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_isCurrentSession) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final description = _description.text.trim();

      final saved = await widget.onSave(
        _title.text.trim(),
        description.isEmpty ? null : description,
      );

      if (!mounted) return;
      if (!_isCurrentSession) return;

      if (saved) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _error = 'The habit could not be saved. Please try again.';
        });
      }
    } catch (_) {
      if (!_isCurrentSession) return;

      setState(() {
        _error = 'The habit could not be saved. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    if (!_matchesSession(auth)) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Your account session changed. Close this form and try again.',
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        8,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.habit == null ? 'Add habit' : 'Edit habit',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const ValueKey('habit-title'),
              controller: _title,
              enabled: !_saving,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Title'),
              validator: (value) {
                final title = value?.trim() ?? '';

                if (title.isEmpty) return 'Enter a habit title.';
                if (title.length > 100) {
                  return 'Use no more than 100 characters.';
                }

                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('habit-description'),
              controller: _description,
              enabled: !_saving,
              maxLength: 300,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
              ),
              validator: (value) {
                if ((value?.trim().length ?? 0) > 300) {
                  return 'Use no more than 300 characters.';
                }

                return null;
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('save-habit'),
              onPressed: _saving ? null : _submit,
              child: Text(_saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
