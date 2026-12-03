import 'package:flutter_test/flutter_test.dart';
import 'package:best_u/services/local_workout_plan_service.dart';
import 'package:best_u/services/workout_goal.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalWorkoutPlanService Tests', () {
    final service = LocalWorkoutPlanService();

    test('Loads beginner 8-week workout plan correctly', () async {
      final program = await service.loadActiveProgram(level: 'beginner');
      expect(program['weeks'], isNotNull);
      final weeks = program['weeks'] as List;
      expect(weeks.length, 8);

      final workout = await service.loadWorkout('local_w1_d1', level: 'beginner');
      expect(workout, isNotNull);
      expect(workout!['exercises'], isNotEmpty);
    });

    test('Loads advanced 8-week workout plan correctly', () async {
      final program = await service.loadActiveProgram(level: 'advanced');
      expect(program['weeks'], isNotNull);
      final weeks = program['weeks'] as List;
      expect(weeks.length, 8);
      expect(program['programName'], contains('Advanced'));

      final workout = await service.loadWorkout('local_w1_d1', level: 'advanced');
      expect(workout, isNotNull);
      expect(workout!['exercises'], isNotEmpty);

      final exercises = workout['exercises'] as List;
      expect(exercises.first['name'], 'Bench Press');
    });

    test('Advanced Week 2 Day 1 Set 2 goal shows reps and weight', () async {
      final workout =
          await service.loadWorkout('local_w2_d1', level: 'advanced');
      final exercises = (workout!['exercises'] as List).cast<Map>();
      String set2Goal(String name) {
        final exercise = exercises.firstWhere((e) => e['name'] == name);
        final set2 = Map<String, dynamic>.from(
            (exercise['setDetails'] as List)[1] as Map);
        return workoutGoal(
          currentSet: set2,
          last: null,
          isTimed: false,
          weekNumber: 2,
        )['displayText'] as String;
      }

      expect(set2Goal('Bench Press'), '3-6 Reps x 80% max/kg x 3 sec');
      expect(set2Goal('Sit Ups'), '3-6 Reps x 5-10kg x 3 sec');
    });

    test('Advanced hypertrophy weeks use 10-12 reps', () async {
      for (final id in ['local_w5_d1', 'local_w8_d1']) {
        final workout = await service.loadWorkout(id, level: 'advanced');
        final bench = (workout!['exercises'] as List).cast<Map>().first;
        expect((bench['setInstructions'] as List)[1],
            '80% Max weight x 10-12 Reps');
      }
    });
  });
}
