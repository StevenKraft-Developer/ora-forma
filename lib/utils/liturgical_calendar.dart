/// Names the Church season, or major day, for a calendar date.
///
/// Follows the General Roman Calendar as observed in the United States, where
/// Epiphany is celebrated on the Sunday from January 2 to January 8.
String liturgicalDayName(DateTime date) {
  // UTC days are always 24 hours, so clock changes cannot shift a date.
  final day = DateTime.utc(date.year, date.month, date.day);
  final daysFromEaster = day.difference(easterSunday(date.year)).inDays;

  switch (daysFromEaster) {
    case -46:
      return 'Ash Wednesday';
    case -7:
      return 'Palm Sunday';
    case -3:
      return 'Holy Thursday';
    case -2:
      return 'Good Friday';
    case -1:
      return 'Holy Saturday';
    case 0:
      return 'Easter Sunday';
    case 49:
      return 'Pentecost';
  }

  if (daysFromEaster > -46 && daysFromEaster < 0) return 'Lent';
  if (daysFromEaster > 0 && daysFromEaster < 49) return 'Easter Season';

  final christmas = DateTime.utc(date.year, 12, 25);
  if (day == christmas) return 'Christmas Day';

  if (day.isAfter(christmas) || !day.isAfter(_baptismOfTheLord(date.year))) {
    return 'Christmas Season';
  }

  // Advent starts on the fourth Sunday before Christmas.
  final adventStart = _sundayOnOrAfter(DateTime.utc(date.year, 11, 27));
  if (!day.isBefore(adventStart)) return 'Advent';

  return 'Ordinary Time';
}

/// Easter Sunday for [year] (anonymous Gregorian algorithm), as a UTC date.
DateTime easterSunday(int year) {
  final a = year % 19;
  final b = year ~/ 100;
  final c = year % 100;
  final d = b ~/ 4;
  final e = b % 4;
  final f = (b + 8) ~/ 25;
  final g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4;
  final k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final n = h + l - 7 * m + 114;

  return DateTime.utc(year, n ~/ 31, n % 31 + 1);
}

/// The last day of the Christmas season.
DateTime _baptismOfTheLord(int year) {
  final epiphany = _sundayOnOrAfter(DateTime.utc(year, 1, 2));

  // A late Epiphany moves the Baptism of the Lord to the next day.
  return epiphany.add(Duration(days: epiphany.day >= 7 ? 1 : 7));
}

DateTime _sundayOnOrAfter(DateTime day) {
  return day.add(Duration(days: DateTime.sunday - day.weekday));
}
