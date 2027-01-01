import 'package:flutter/material.dart';

import '../colors.dart';
import '../providers/reminder_provider.dart';

/// Turns the daily reminder on or off and picks its time.
class DailyReminderSettings extends StatefulWidget {
  const DailyReminderSettings({super.key, required this.reminder});

  final ReminderProvider reminder;

  @override
  State<DailyReminderSettings> createState() => _DailyReminderSettingsState();
}

class _DailyReminderSettingsState extends State<DailyReminderSettings> {
  bool _busy = false;

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);

    final message = await action();

    if (!mounted) return;
    setState(() => _busy = false);

    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<String?> _turnOn() async {
    if (!await widget.reminder.requestPermission()) {
      return 'Notifications are off for Ora Forma. Allow them in your '
          'phone’s settings, then try again.';
    }

    return _pickTime(ReminderProvider.defaultTime);
  }

  Future<String?> _pickTime(TimeOfDay initialTime) async {
    if (!mounted) return null;

    final time = await showTimePicker(
      context: context,
      initialTime: initialTime,
      helpText: 'Remind me every day at',
    );

    if (time == null || await widget.reminder.turnOn(time)) return null;
    return 'Could not set the reminder. Please try again.';
  }

  Future<String?> _turnOff() async {
    if (await widget.reminder.turnOff()) return null;
    return 'Could not turn off the reminder. Please try again.';
  }

  @override
  Widget build(BuildContext context) {
    final time = widget.reminder.time;

    return Column(
      children: [
        SwitchListTile.adaptive(
          value: time != null,
          onChanged: _busy
              ? null
              : (enabled) => _run(enabled ? _turnOn : _turnOff),
          title: const Text('Daily Reminder'),
          subtitle: const Text('Stay consistent with your daily check-in'),
          secondary: const Icon(Icons.alarm_rounded, color: OraColors.gold),
        ),
        if (time != null) ...[
          const Divider(height: 1),
          ListTile(
            enabled: !_busy,
            leading: const Icon(
              Icons.schedule_rounded,
              color: OraColors.primary,
            ),
            title: const Text('Reminder Time'),
            subtitle: Text('Every day around ${time.format(context)}'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _run(() => _pickTime(time)),
          ),
        ],
      ],
    );
  }
}
