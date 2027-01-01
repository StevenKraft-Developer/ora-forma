import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/group_meeting.dart';
import '../providers/auth_provider.dart';

/// Form for scheduling or editing a group meeting.
class MeetingFormSheet extends StatefulWidget {
  const MeetingFormSheet({
    super.key,
    required this.uid,
    required this.sessionVersion,
    required this.meeting,
    required this.onSave,
  });

  final String uid;
  final int sessionVersion;
  final GroupMeeting? meeting;
  final Future<bool> Function(MeetingDetails details) onSave;

  @override
  State<MeetingFormSheet> createState() => _MeetingFormSheetState();
}

class _MeetingFormSheetState extends State<MeetingFormSheet> {
  static const _saveError = 'The meeting could not be saved. Please try again.';

  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _title;
  late final TextEditingController _location;
  late final TextEditingController _notes;

  DateTime? _date;
  TimeOfDay? _time;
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
    final meeting = widget.meeting;
    final startsAt = meeting?.startsAt.toLocal();

    _title = TextEditingController(text: meeting?.title);
    _location = TextEditingController(text: meeting?.location);
    _notes = TextEditingController(text: meeting?.notes);

    if (startsAt != null) {
      _date = DateUtils.dateOnly(startsAt);
      _time = TimeOfDay.fromDateTime(startsAt);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final current = _date;

    final picked = await showDatePicker(
      context: context,
      // A meeting that began before midnight may be dated yesterday.
      initialDate: current == null || current.isBefore(today) ? today : current,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
    );

    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _error = null;
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 19, minute: 0),
    );

    if (picked == null || !mounted) return;
    setState(() {
      _time = picked;
      _error = null;
    });
  }

  static String? _optional(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _submit() async {
    if (_saving || !_isCurrentSession) return;
    if (!_formKey.currentState!.validate()) return;

    final date = _date;
    final time = _time;

    if (date == null || time == null) {
      setState(() => _error = 'Choose a date and time.');
      return;
    }

    final startsAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    final previousStart = widget.meeting?.startsAt;
    final timeChanged =
        previousStart == null || !startsAt.isAtSameMomentAs(previousStart);

    if (timeChanged && !startsAt.isAfter(DateTime.now())) {
      setState(() => _error = 'Choose a time in the future.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    var saved = false;
    try {
      saved = await widget.onSave((
        title: _title.text.trim(),
        startsAt: startsAt,
        location: _optional(_location),
        notes: _optional(_notes),
      ));
    } catch (_) {
      // Reported below, with the entered details kept for another try.
    }

    if (!mounted) return;

    if (saved && _isCurrentSession) {
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _saving = false;
      _error = _saveError;
    });
  }

  Widget _textField({
    required String keyName,
    required TextEditingController controller,
    required String label,
    required int maxLength,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextFormField(
        key: ValueKey(keyName),
        controller: controller,
        enabled: !_saving,
        maxLength: maxLength,
        minLines: 1,
        maxLines: maxLines,
        decoration: InputDecoration(labelText: label),
        validator: validator,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_matchesSession(context.watch<AuthProvider>())) {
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

    final date = _date;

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
              widget.meeting == null ? 'Schedule meeting' : 'Edit meeting',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            _textField(
              keyName: 'meeting-title',
              controller: _title,
              label: 'Topic',
              maxLength: 100,
              validator: (value) => (value?.trim() ?? '').isEmpty
                  ? 'Enter a meeting topic.'
                  : null,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('meeting-date'),
                  onPressed: _saving ? null : _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    date == null
                        ? 'Choose date'
                        : MaterialLocalizations.of(
                            context,
                          ).formatFullDate(date),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('meeting-time'),
                  onPressed: _saving ? null : _pickTime,
                  icon: const Icon(Icons.schedule_rounded),
                  label: Text(_time?.format(context) ?? 'Choose time'),
                ),
              ],
            ),
            _textField(
              keyName: 'meeting-location',
              controller: _location,
              label: 'Place (optional)',
              maxLength: 200,
            ),
            _textField(
              keyName: 'meeting-notes',
              controller: _notes,
              label: 'Notes (optional)',
              maxLength: 1000,
              maxLines: 4,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('save-meeting'),
              onPressed: _saving ? null : _submit,
              child: Text(_saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
