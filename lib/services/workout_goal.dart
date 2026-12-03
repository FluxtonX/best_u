/// Calculates the next goal for a workout set.
///
/// Set 1 is the warm-up and always keeps its plan instruction. Set 2 is the
/// progressive/heavy set: it climbs one rep at a time through the plan's rep
/// range (e.g. 3 -> 4 -> 5 -> 6), then suggests the next available weight
/// level and restarts at the bottom of the range. The user can enter the
/// actual weight available to them, and that entered value is used by the
/// next workout.
///
/// The goal text keeps the plan's wording (weight prescription, hold time,
/// "each side", ...) and only swaps in the rep count and the entered weight,
/// so what the user sees always mirrors the workout plan.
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

  final range = _repRange(currentSet);
  final planInstruction = _planInstruction(currentSet);

  if (last == null) {
    return {
      'reps': null,
      'weight': null,
      'displayText': planInstruction,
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
      week5Reps >= maxReps &&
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
      'displayText': _workingSetText(
        planInstruction,
        reps: goalReps,
        weight: goalWeight,
        isTimed: isTimed,
      ),
      'isOverload': true,
    };
  }

  return {
    'reps': goalReps,
    'weight': goalWeight,
    'displayText': _workingSetText(
      planInstruction,
      reps: goalReps,
      weight: hasWeight && goalWeight > 0 ? goalWeight : null,
      isTimed: isTimed,
    ),
    'isOverload': false,
  };
}

/// Writes the working-set goal in the plan's own words, e.g.
/// "3-6 Reps x 80% max/kg x 3 sec" -> "4 Reps x 20kg x 3 sec", so the weight
/// prescription and hold time are never dropped from the goal.
String _workingSetText(
  String instruction, {
  required int reps,
  double? weight,
  required bool isTimed,
}) {
  final weightText = weight == null ? null : '${_formatWeight(weight)}kg';
  if (isTimed) return '$reps seconds';

  final repCount = RegExp(
    r'\d+(?:\s*[-\u2013\u2014]\s*\d+)?\s*(?:x\s*)?reps?\b',
    caseSensitive: false,
  );
  final leadingCount = RegExp(
    r'^\s*\d+(?:\s*[-\u2013\u2014]\s*\d+)?(?=\s*x\b)',
    caseSensitive: false,
  );
  final String text;
  if (repCount.hasMatch(instruction)) {
    text = instruction.replaceFirst(repCount, '$reps Reps');
  } else if (leadingCount.hasMatch(instruction)) {
    text = instruction.replaceFirst(leadingCount, '$reps Reps');
  } else {
    return weightText == null ? '$reps reps' : '$reps reps x $weightText';
  }
  if (weightText == null) return text;

  final weightPrescription = RegExp(
    r'\d+(?:\.\d+)?\s*%\s*max(?:\s*/\s*kg|\s+weight)?'
    r'|\d+(?:\.\d+)?(?:\s*-\s*\d+(?:\.\d+)?)?\s*kg',
    caseSensitive: false,
  );
  return weightPrescription.hasMatch(text)
      ? text.replaceFirst(weightPrescription, weightText)
      : '$text x $weightText';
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

/// The rep range comes straight from the plan instruction (e.g. "3-6 Reps",
/// "80% Max weight x 10-12 Reps", "5-20 Reps each side").
({int min, int max})? _repRange(Map<String, dynamic> currentSet) {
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
