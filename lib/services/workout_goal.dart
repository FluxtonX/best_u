/// Calculates the next goal for a workout set.
///
/// Set 1 is the warm-up and always keeps its plan instruction. Set 2 is the
/// progressive/heavy set: 3 -> 4 -> 5 -> 6 reps, then suggest the next
/// available weight level and restart at the bottom of the range. The user
/// can enter the actual weight available to them, and that entered value is
/// used by the next workout.
Map<String, dynamic> workoutGoal({
  required Map<String, dynamic> currentSet,
  required Map<String, dynamic>? last,
  required bool isTimed,
  int? weekNumber,
}) {
  final isWorkingSet = (currentSet['set'] as num?)?.toInt() == 2;
  final hasWeight = currentSet['hasWeightTarget'] == true;

  if (!isWorkingSet) {
    final lastWeight = (last?['weight'] as num?)?.toDouble() ??
        (last?['bestWeight'] as num?)?.toDouble() ??
        0.0;
    final warmupInstruction = _planInstruction(currentSet);
    return {
      'reps': null,
      'weight': hasWeight && lastWeight > 0 ? lastWeight : null,
      'displayText': hasWeight && lastWeight > 0
          ? _carryWeightIntoWarmup(warmupInstruction, lastWeight)
          : warmupInstruction,
      'isOverload': false,
    };
  }

  final range = _repRange(currentSet, weekNumber: weekNumber);
  final defaultDisplay = range == null
      ? _planInstruction(currentSet)
      : '${range.min}-${range.max} reps';

  if (last == null) {
    return {
      'reps': null,
      'weight': null,
      'displayText': defaultDisplay,
      'isOverload': false,
    };
  }

  // Use the latest entered result. bestReps/bestWeight are for PB reporting;
  // using them here could skip a rep step.
  final lastReps = (last['reps'] as num?)?.toInt() ??
      (last['bestReps'] as num?)?.toInt() ??
      0;
  final lastWeight = (last['weight'] as num?)?.toDouble() ??
      (last['bestWeight'] as num?)?.toDouble() ??
      0.0;

  final minReps = range?.min ?? 1;
  final maxReps = range?.max ?? (isTimed ? lastReps + 1 : 6);
  var goalReps = (lastReps + 1).clamp(minReps, maxReps);
  var goalWeight = lastWeight;

  final week5Reps = (last['week5Reps'] as num?)?.toInt() ?? 0;
  final week5Weight = (last['week5Weight'] as num?)?.toDouble() ?? 0.0;
  final hasWeek8Result = last['week8Reps'] != null;
  final week8Progression = weekNumber == 8 &&
      !hasWeek8Result &&
      week5Reps >= 10 &&
      (week5Weight > 0 || lastWeight > 0);

  if (hasWeight &&
      range != null &&
      (lastReps >= maxReps || week8Progression) &&
      (week8Progression
              ? (week5Weight > 0 ? week5Weight : lastWeight)
              : lastWeight) >
          0) {
    goalReps = minReps;
    final baseWeight =
        week8Progression && week5Weight > 0 ? week5Weight : lastWeight;
    goalWeight = _nextWeight(baseWeight);
    return {
      'reps': goalReps,
      'weight': goalWeight,
      'displayText': '$goalReps reps x ${_formatWeight(goalWeight)}kg',
      'isOverload': true,
    };
  }

  final display = hasWeight && goalWeight > 0
      ? '$goalReps x ${_formatWeight(goalWeight)}kg'
      : '$goalReps ${isTimed ? 'seconds' : 'reps'}';
  return {
    'reps': goalReps,
    'weight': goalWeight,
    'displayText': display,
    'isOverload': false,
  };
}

String _planInstruction(Map<String, dynamic> currentSet) {
  final goal = currentSet['goal']?.toString().trim();
  if (goal != null && goal.isNotEmpty) return goal;
  final instruction = currentSet['instruction']?.toString().trim();
  return instruction == null || instruction.isEmpty ? '--' : instruction;
}

String _carryWeightIntoWarmup(String instruction, double weight) {
  final weightText = '${_formatWeight(weight)}kg';
  final kgRange = RegExp(
    r'\d+(?:\.\d+)?(?:\s*-\s*\d+(?:\.\d+)?)?\s*kg',
    caseSensitive: false,
  );
  if (kgRange.hasMatch(instruction)) {
    return instruction.replaceFirst(kgRange, weightText);
  }
  return '$instruction x $weightText';
}

({int min, int max})? _repRange(
  Map<String, dynamic> currentSet, {
  int? weekNumber,
}) {
  if (currentSet['hasWeightTarget'] != true) return null;

  // Weeks 5 and 8 are the hypertrophy phases requested by the client.
  if (weekNumber == 5 || weekNumber == 8) return (min: 8, max: 10);

  final source = currentSet['targetReps']?.toString() ??
      currentSet['instruction']?.toString() ??
      currentSet['goal']?.toString() ??
      '';
  final match = RegExp(
    r'(\d+)\s*(?:-\s*(\d+))?\s*(?:reps?|repetitions?)',
    caseSensitive: false,
  ).firstMatch(source);
  final rangeMatch =
      match ?? RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+))?\s*$').firstMatch(source);
  if (rangeMatch == null) return null;
  final min = int.tryParse(rangeMatch.group(1) ?? '');
  final max = int.tryParse(rangeMatch.group(2) ?? '') ?? min;
  if (min == null || max == null) return null;
  return (min: min, max: max);
}

double _nextWeight(double weight) => weight + 2.5;

String _formatWeight(double weight) => weight == weight.roundToDouble()
    ? weight.round().toString()
    : weight.toStringAsFixed(1);
