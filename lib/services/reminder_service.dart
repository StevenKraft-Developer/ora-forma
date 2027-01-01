import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Schedules the daily check-in reminder on this device.
abstract class ReminderService {
  /// Browsers and desktops cannot deliver these reliably.
  bool get isSupported;

  Future<bool> hasPermission();

  /// Asks for permission when the system allows asking again.
  Future<bool> requestPermission();

  /// Replaces any reminder that is already scheduled.
  Future<void> schedule(TimeOfDay time);

  Future<void> cancel();
}

/// The next moment, strictly after [now], when the clock shows [time].
tz.TZDateTime nextReminder(tz.TZDateTime now, TimeOfDay time) {
  tz.TZDateTime onDay(int day) => tz.TZDateTime(
    now.location,
    now.year,
    now.month,
    day,
    time.hour,
    time.minute,
  );

  final today = onDay(now.day);
  return today.isAfter(now) ? today : onDay(now.day + 1);
}

class LocalReminderService implements ReminderService {
  static const _id = 1;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'daily_reminder',
      'Daily reminder',
      channelDescription: 'A daily reminder to check in',
    ),
    iOS: DarwinNotificationDetails(),
  );

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  @override
  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  Future<void> _initialize() async {
    if (_initialized) return;

    tz_data.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_reminder'),
        // Permission is requested only when the user turns the reminder on.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _initialized = true;
  }

  @override
  Future<bool> hasPermission() async {
    await _initialize();

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return (await _ios?.checkPermissions())?.isEnabled ?? false;
    }

    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    await _initialize();

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return await _ios?.requestPermissions(alert: true, sound: true) ?? false;
    }

    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> schedule(TimeOfDay time) async {
    await _initialize();

    // Looked up every time, because the user may have travelled.
    final zone = await FlutterTimezone.getLocalTimezone();
    final now = tz.TZDateTime.now(tz.getLocation(zone.identifier));

    await _plugin.zonedSchedule(
      id: _id,
      title: 'Time for your daily check-in',
      scheduledDate: nextReminder(now, time),
      notificationDetails: _details,
      // Exact alarms need an extra permission that a reminder does not justify.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> cancel() async {
    await _initialize();
    await _plugin.cancel(id: _id);
  }
}
