import 'dart:async';

import 'package:flutter/material.dart';

import '../colors.dart';
import '../utils/daily_verses.dart';
import '../utils/liturgical_calendar.dart';

/// Home's header: today's date and season, a greeting, and a daily verse.
class HomeHeroCard extends StatefulWidget {
  const HomeHeroCard({super.key, this.clock = DateTime.now});

  final DateTime Function() clock;

  @override
  State<HomeHeroCard> createState() => _HomeHeroCardState();
}

class _HomeHeroCardState extends State<HomeHeroCard> {
  static const _morningStart = 4;
  static const _afternoonStart = 12;
  static const _eveningStart = 17;

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  late final AppLifecycleListener _lifecycle;
  late DateTime _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Timers may not run while the app is in the background.
    _lifecycle = AppLifecycleListener(onResume: () => setState(_refresh));
    _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Reads the clock, then waits for the next time the header should change.
  void _refresh() {
    _now = widget.clock();

    final next = [_morningStart, _afternoonStart, _eveningStart, 24]
        .map((hour) => DateTime(_now.year, _now.month, _now.day, hour))
        .firstWhere((time) => time.isAfter(_now));

    _timer?.cancel();
    _timer = Timer(
      next.difference(_now) + const Duration(seconds: 1),
      () => setState(_refresh),
    );
  }

  ({String greeting, String message}) get _greeting {
    final hour = _now.hour;

    if (hour >= _morningStart && hour < _afternoonStart) {
      return (
        greeting: 'Good morning, brothers.',
        message:
            'Begin with prayer, keep watch over your habits, and stay rooted '
            'in discipline.',
      );
    }

    if (hour >= _afternoonStart && hour < _eveningStart) {
      return (
        greeting: 'Good afternoon, brothers.',
        message:
            'Pause for prayer, keep watch over your habits, and stay the '
            'course.',
      );
    }

    return (
      greeting: 'Good evening, brothers.',
      message:
          'Look back on the day with gratitude, finish what remains, and end '
          'in prayer.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (:greeting, :message) = _greeting;
    final verse = verseFor(_now);
    final date =
        '${_weekdays[_now.weekday - 1]}, ${_months[_now.month - 1]} '
        '${_now.day}';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [OraColors.primary, OraColors.primaryDeep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$date · ${liturgicalDayName(_now)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: OraColors.gold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF4E7AB5), Color(0xFF3D6394)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                padding: const EdgeInsets.all(5),
                child: Image.asset(
                  'assets/logo_ora_forma.png',
                  fit: BoxFit.contain,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            greeting,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: TextStyle(
              fontSize: 15,
              color: Colors.white.withValues(alpha: 0.8),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text.rich(
              TextSpan(
                style: const TextStyle(
                  fontSize: 14,
                  fontStyle: FontStyle.italic,
                  color: OraColors.primary,
                  height: 1.5,
                ),
                children: [
                  TextSpan(
                    text: '“${verse.text}” ',
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  TextSpan(
                    text: '— ${verse.reference}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: OraColors.gold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
