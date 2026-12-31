import 'package:catholic_habits/utils/liturgical_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds Easter, including its earliest and latest dates', () {
    for (final easter in [
      DateTime.utc(1818, 3, 22),
      DateTime.utc(2024, 3, 31),
      DateTime.utc(2025, 4, 20),
      DateTime.utc(2026, 4, 5),
      DateTime.utc(2027, 3, 28),
      DateTime.utc(2038, 4, 25),
    ]) {
      expect(easterSunday(easter.year), easter);
    }
  });

  final expected = {
    // Epiphany January 4, so Christmas runs to Sunday, January 11.
    DateTime(2026, 1, 1): 'Christmas Season',
    DateTime(2026, 1, 11): 'Christmas Season',
    DateTime(2026, 1, 12): 'Ordinary Time',
    // Epiphany January 7, so Christmas ends the next day.
    DateTime(2024, 1, 8): 'Christmas Season',
    DateTime(2024, 1, 9): 'Ordinary Time',
    DateTime(2026, 2, 17): 'Ordinary Time',
    DateTime(2026, 2, 18): 'Ash Wednesday',
    DateTime(2026, 2, 19): 'Lent',
    DateTime(2026, 3, 29): 'Palm Sunday',
    DateTime(2026, 4, 1): 'Lent',
    DateTime(2026, 4, 2): 'Holy Thursday',
    DateTime(2026, 4, 3): 'Good Friday',
    DateTime(2026, 4, 4, 23, 59): 'Holy Saturday',
    DateTime(2026, 4, 5): 'Easter Sunday',
    DateTime(2026, 4, 6): 'Easter Season',
    DateTime(2026, 5, 23): 'Easter Season',
    DateTime(2026, 5, 24): 'Pentecost',
    DateTime(2026, 5, 25): 'Ordinary Time',
    DateTime(2026, 11, 28): 'Ordinary Time',
    DateTime(2026, 11, 29): 'Advent',
    DateTime(2026, 12, 24): 'Advent',
    DateTime(2026, 12, 25): 'Christmas Day',
    DateTime(2026, 12, 31): 'Christmas Season',
    // The earliest and latest possible starts of Advent.
    DateTime(2022, 11, 26): 'Ordinary Time',
    DateTime(2022, 11, 27): 'Advent',
    DateTime(2023, 12, 2): 'Ordinary Time',
    DateTime(2023, 12, 3): 'Advent',
  };

  for (final MapEntry(key: date, value: name) in expected.entries) {
    test('$date is $name', () => expect(liturgicalDayName(date), name));
  }
}
