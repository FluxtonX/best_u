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
  test('week five uses eight to ten reps and week eight moves up after ten',
      () {
    final weekFive = workoutGoal(
      currentSet: {...plan, 'targetReps': '10-12'},
      last: {'reps': 8, 'weight': 20},
      isTimed: false,
      weekNumber: 5,
    );
    expect(weekFive['reps'], 9);
    expect(weekFive['weight'], 20);

    final weekEight = workoutGoal(
      currentSet: {...plan, 'targetReps': '10-12'},
      last: {
        'reps': 6,
        'weight': 20,
        'week5Reps': 10,
        'week5Weight': 20,
      },
      isTimed: false,
      weekNumber: 8,
    );
    expect(weekEight['reps'], 8);
    expect(weekEight['weight'], 22.5);
    expect(weekEight['isOverload'], isTrue);

    final nextWeekEightWorkout = workoutGoal(
      currentSet: {...plan, 'targetReps': '10-12'},
      last: {
        'reps': 8,
        'weight': 22.5,
        'week5Reps': 10,
        'week5Weight': 20,
        'week8Reps': 8,
        'week8Weight': 22.5,
      },
      isTimed: false,
      weekNumber: 8,
    );
    expect(nextWeekEightWorkout['reps'], 9);
    expect(nextWeekEightWorkout['weight'], 22.5);
    expect(nextWeekEightWorkout['isOverload'], isFalse);
  });
  test('plank progression is displayed in seconds', () {
    final goal = workoutGoal(
        currentSet: {'set': 2, 'goal': '10-60 sec'},
        last: {'reps': 60, 'weight': 0},
        isTimed: true);
    expect(goal['displayText'], '61 seconds');
  });
}
