String nutritionDayKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// The next local-calendar occurrence of a configured daily check-in. Calendar
/// construction preserves wall-clock times across month/year and DST changes.
DateTime nextNutritionCheckIn(DateTime now, int minutes,
    {bool answeredToday = false}) {
  if (minutes < 0 || minutes >= 1440) {
    throw ArgumentError.value(minutes, 'minutes');
  }
  final today =
      DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60);
  if (!answeredToday && today.isAfter(now)) return today;
  return DateTime(
      now.year, now.month, now.day + 1, minutes ~/ 60, minutes % 60);
}
