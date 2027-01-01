import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/reminder_service.dart';

/// The daily reminder for the signed-in user, stored only on this device.
class ReminderProvider extends ChangeNotifier {
  ReminderProvider(this._service) {
    if (isSupported) {
      // Permission or time zone may have changed while the app was away.
      _lifecycle = AppLifecycleListener(
        onResume: () => unawaited(_enqueue(_restore)),
      );
    }
  }

  static const defaultTime = TimeOfDay(hour: 20, minute: 0);

  static const _uidKey = 'daily_reminder_uid';
  static const _minutesKey = 'daily_reminder_minutes';

  final ReminderService _service;
  AppLifecycleListener? _lifecycle;

  /// Runs changes one at a time, so a sign-out cannot be undone by an earlier
  /// change that finishes late.
  Future<void> _queue = Future.value();

  String? _uid;
  bool _synced = false;
  bool _disposed = false;
  TimeOfDay? _time;

  bool get isSupported => _service.isSupported;

  /// When the reminder appears, or null while it is off or not permitted.
  TimeOfDay? get time => _time;

  /// Turns the reminder off once its owner is no longer signed in.
  void syncAccount({required String? uid, required bool isLoading}) {
    if (!isSupported) return;
    // Until sign-in is known, "no user" does not mean signed out.
    if (uid == null && isLoading) return;
    if (_synced && uid == _uid) return;

    _synced = true;
    _uid = uid;
    unawaited(_enqueue(_restore));
  }

  Future<bool> requestPermission() async {
    try {
      return await _service.requestPermission();
    } catch (error) {
      debugPrint('Reminder permission request failed: $error');
      return false;
    }
  }

  /// Returns whether the reminder was scheduled.
  Future<bool> turnOn(TimeOfDay time) {
    final uid = _uid;

    return _enqueue(() async {
      if (uid == null || uid != _uid) throw StateError('Account changed.');

      await _service.schedule(time);

      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(_minutesKey, time.hour * 60 + time.minute);
      await preferences.setString(_uidKey, uid);
      _setTime(time);
    });
  }

  /// Returns whether the reminder was turned off.
  Future<bool> turnOff() => _enqueue(_clear);

  Future<void> _clear() async {
    await _service.cancel();

    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_uidKey);
    await preferences.remove(_minutesKey);
    _setTime(null);
  }

  Future<void> _restore() async {
    if (!_synced) return;

    final uid = _uid;
    final preferences = await SharedPreferences.getInstance();
    final minutes = preferences.getInt(_minutesKey);

    if (uid == null ||
        minutes == null ||
        preferences.getString(_uidKey) != uid) {
      return _clear();
    }

    if (!await _service.hasPermission()) {
      // Keep the saved time, so allowing notifications again restores it.
      _setTime(null);
      return;
    }

    final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    await _service.schedule(time);
    _setTime(time);
  }

  void _setTime(TimeOfDay? time) {
    if (_disposed || time == _time) return;
    _time = time;
    notifyListeners();
  }

  Future<bool> _enqueue(Future<void> Function() change) {
    final result = _queue.then((_) async {
      try {
        await change();
        return true;
      } catch (error) {
        debugPrint('Daily reminder update failed: $error');
        return false;
      }
    });

    _queue = result;
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    super.dispose();
  }
}
