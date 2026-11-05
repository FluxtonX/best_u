import 'package:best_u/services/exercise_performance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('working-set history excludes warmups and invalid baseline measurements',
      () {
    final logs = workingSetHistory([
      {'setNumber': 1, 'reps': 20, 'weight': 100},
      {'setNumber': 2, 'reps': 8, 'weight': 50},
      {'setNumber': 2, 'reps': 0, 'weight': 50},
    ]);
    expect(logs.length, 1);
    expect(logs.first['weight'], 50);
    expect(performanceIncrease(8, 50, 8, 50), 0);
  });
  test('equal reps and doubled weight give 100 percent', () {
    expect(performanceIncrease(8, 100, 8, 50), closeTo(100, 0.00001));
  });
  test('heavier weight with many fewer reps need not beat a record', () {
    expect(beatsPerformance(1, 55, 12, 50), isFalse);
  });
  test('regression remains negative rather than being excluded', () {
    expect(performanceIncrease(8, 40, 8, 50), closeTo(-20, 0.00001));
  });
  test('zero and incompatible baselines cannot yield percentages', () {
    expect(performanceIncrease(10, 0, 0, 0), isNull);
    expect(performanceIncrease(10, 50, 10, 0), isNull);
    expect(performanceMetric(-1, 20), isNull);
  });
  test('bodyweight repetitions and plank seconds use same scalar rule', () {
    expect(performanceIncrease(45, 0, 30, 0), 50);
    expect(beatsPerformance(30, 0, 30, 0), isFalse);
  });
}
