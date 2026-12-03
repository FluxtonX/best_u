import 'package:best_u/services/workout_goal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const plan = {
    'set': 2,
    'goal': '5 reps',
    'targetReps': '3-6',
    'hasWeightTarget': true
  };
  test('round one remains a warmup despite previous improvement', () {
    final goal = workoutGoal(
        currentSet: {...plan, 'set': 1},
        last: {'reps': 8, 'weight': 20},
        isTimed: false);
    expect(goal['displayText'], '5 reps x 20kg');
    expect(goal['isOverload'], isFalse);
  });
  test('progresses from the latest entered reps at the entered weight', () {
    final goal = workoutGoal(
        currentSet: plan,
        last: {'reps': 4, 'weight': 20, 'bestReps': 5, 'bestWeight': 20},
        isTimed: false);
    expect(goal['reps'], 5);
    expect(goal['weight'], 20);
  });
  test('reaching six reps suggests the next 2.5kg level and resets to three',
      () {
    final goal = workoutGoal(
        currentSet: plan, last: {'reps': 6, 'weight': 20}, isTimed: false);
    expect(goal['weight'], 22.5);
    expect(goal['reps'], 3);
    expect(goal['isOverload'], isTrue);
  });
  test('parses a rep range with units for overload progression', () {
    final goal = workoutGoal(
      currentSet: {...plan, 'targetReps': '5-8 reps'},
      last: {'reps': 8, 'weight': 20},
      isTimed: false,
    );
    expect(goal['weight'], 22.5);
    expect(goal['reps'], 5);
    expect(goal['isOverload'], isTrue);
  });
  test('weeks five and eight follow the plan 10-12 range; week eight moves up '
      'after twelve in week five', () {
    final weekFive = workoutGoal(
      currentSet: {...plan, 'targetReps': '10-12'},
      last: {'reps': 10, 'weight': 20},
      isTimed: false,
      weekNumber: 5,
    );
    expect(weekFive['reps'], 11);
    expect(weekFive['weight'], 20);

    final weekEight = workoutGoal(
      currentSet: {...plan, 'targetReps': '10-12'},
      last: {
        'reps': 6,
        'weight': 20,
        'week5Reps': 12,
        'week5Weight': 20,
      },
      isTimed: false,
      weekNumber: 8,
    );
    expect(weekEight['reps'], 10);
    expect(weekEight['weight'], 22.5);
    expect(weekEight['isOverload'], isTrue);

    final weekEightBelowTop = workoutGoal(
      currentSet: {...plan, 'targetReps': '10-12'},
      last: {
        'reps': 11,
        'weight': 20,
        'week5Reps': 11,
        'week5Weight': 20,
      },
      isTimed: false,
      weekNumber: 8,
    );
    expect(weekEightBelowTop['reps'], 12);
    expect(weekEightBelowTop['weight'], 20);
    expect(weekEightBelowTop['isOverload'], isFalse);

    final nextWeekEightWorkout = workoutGoal(
      currentSet: {...plan, 'targetReps': '10-12'},
      last: {
        'reps': 10,
        'weight': 22.5,
        'week5Reps': 12,
        'week5Weight': 20,
        'week8Reps': 10,
        'week8Weight': 22.5,
      },
      isTimed: false,
      weekNumber: 8,
    );
    expect(nextWeekEightWorkout['reps'], 11);
    expect(nextWeekEightWorkout['weight'], 22.5);
    expect(nextWeekEightWorkout['isOverload'], isFalse);
  });
  group('working-set goal keeps the plan wording', () {
    const bench = {
      'set': 2,
      'goal': '3-6 Reps x 80% max/kg x 3 sec',
      'instruction': '3-6 Reps x 80% max/kg x 3 sec',
      'targetReps': '3-6',
      'hasWeightTarget': true,
    };

    test('first workout shows the full plan instruction', () {
      final goal = workoutGoal(currentSet: bench, last: null, isTimed: false);
      expect(goal['displayText'], '3-6 Reps x 80% max/kg x 3 sec');
    });
    test('entered weight replaces the prescription and keeps the hold', () {
      final goal = workoutGoal(
          currentSet: bench, last: {'reps': 4, 'weight': 20}, isTimed: false);
      expect(goal['displayText'], '5 Reps x 20kg x 3 sec');
    });
    test('no entered weight keeps the weight prescription', () {
      final goal = workoutGoal(
          currentSet: bench, last: {'reps': 4, 'weight': 0}, isTimed: false);
      expect(goal['displayText'], '5 Reps x 80% max/kg x 3 sec');
    });
    test('overload shows the new weight with the hold', () {
      final goal = workoutGoal(
          currentSet: bench, last: {'reps': 6, 'weight': 20}, isTimed: false);
      expect(goal['displayText'], '3 Reps x 22.5kg x 3 sec');
    });
    test('hypertrophy instruction keeps its order', () {
      final goal = workoutGoal(
        currentSet: {
          'set': 2,
          'goal': '80% Max weight x 10-12 Reps',
          'targetReps': '10-12',
          'hasWeightTarget': true,
        },
        last: {'reps': 10, 'weight': 20},
        isTimed: false,
        weekNumber: 5,
      );
      expect(goal['displayText'], '20kg x 11 Reps');
    });
    test('bodyweight sets use the plan range and wording', () {
      final goal = workoutGoal(
        currentSet: {
          'set': 2,
          'goal': '5-20 Reps each side',
          'targetReps': '5-20',
          'hasWeightTarget': false,
        },
        last: {'reps': 12, 'weight': 0},
        isTimed: false,
      );
      expect(goal['reps'], 13);
      expect(goal['displayText'], '13 Reps each side');
    });
  });
  test('plank progression is displayed in seconds', () {
    final goal = workoutGoal(
        currentSet: {'set': 2, 'goal': '10-60 sec'},
        last: {'reps': 60, 'weight': 0},
        isTimed: true);
    expect(goal['displayText'], '61 seconds');
  });
}
