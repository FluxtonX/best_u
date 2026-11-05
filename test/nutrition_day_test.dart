import 'package:best_u/services/nutrition_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('midnight and year transitions have independent calendar identities',
      () {
    expect(nutritionDayKey(DateTime(2026, 12, 31, 23, 59)), '2026-12-31');
    expect(nutritionDayKey(DateTime(2027, 1, 1)), '2027-01-01');
  });
  test('elapsed check-in schedules tomorrow, preserving clock time', () {
    expect(nextNutritionCheckIn(DateTime(2026, 10, 8, 11), 480),
        DateTime(2026, 10, 9, 8));
    expect(nextNutritionCheckIn(DateTime(2026, 10, 8, 11), 840),
        DateTime(2026, 10, 8, 14));
  });
  test('answered check-in waits until tomorrow and invalid times fail', () {
    expect(
        nextNutritionCheckIn(DateTime(2026, 12, 31, 7), 480,
            answeredToday: true),
        DateTime(2027, 1, 1, 8));
    expect(() => nextNutritionCheckIn(DateTime.now(), -1), throwsArgumentError);
  });
}
