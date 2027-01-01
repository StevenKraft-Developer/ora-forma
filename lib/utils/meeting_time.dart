import 'package:flutter/material.dart';

/// Formats a meeting time for this device, such as "Tomorrow · 7:00 PM".
String meetingTimeLabel(
  BuildContext context,
  DateTime startsAt, {
  required DateTime now,
}) {
  final local = startsAt.toLocal();
  final localizations = MaterialLocalizations.of(context);

  final String day;
  if (DateUtils.isSameDay(local, now)) {
    day = 'Today';
  } else if (DateUtils.isSameDay(local, DateUtils.addDaysToDate(now, 1))) {
    day = 'Tomorrow';
  } else if (local.year == now.year) {
    day = localizations.formatMediumDate(local);
  } else {
    day = '${localizations.formatMediumDate(local)}, ${local.year}';
  }

  final time = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );

  return '$day · $time';
}
