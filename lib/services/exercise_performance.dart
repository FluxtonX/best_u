/// Comparable working-set performance. Weighted sets use Epley estimated 1RM
/// (kg × (1 + repetitions / 30)); unweighted sets use repetitions or seconds.
/// The two measurement categories cannot be compared with each other.
double? performanceMetric(num reps, num weight) {
  if (!reps.isFinite || !weight.isFinite || reps <= 0 || weight < 0) {
    return null;
  }
  return weight > 0 ? weight * (1 + reps / 30) : reps.toDouble();
}

bool beatsPerformance(
    num reps, num weight, num previousReps, num previousWeight) {
  if ((weight > 0) != (previousWeight > 0)) return false;
  final current = performanceMetric(reps, weight);
  final previous = performanceMetric(previousReps, previousWeight);
  return current != null && previous != null && current > previous;
}

double? performanceIncrease(
    num reps, num weight, num baselineReps, num baselineWeight) {
  if ((weight > 0) != (baselineWeight > 0)) return null;
  final current = performanceMetric(reps, weight);
  final baseline = performanceMetric(baselineReps, baselineWeight);
  if (current == null || baseline == null || baseline <= 0) return null;
  return (current - baseline) / baseline * 100;
}

/// This program progresses on Set 2. Warm-ups and invalid measurements do not
/// establish a baseline or contribute to progress and record comparisons.
List<Map<String, dynamic>> workingSetHistory(
        Iterable<Map<String, dynamic>> logs) =>
    logs
        .where((log) =>
            (log['setNumber'] as num?)?.toInt() == 2 &&
            performanceMetric(
                    log['reps'] as num? ?? 0, log['weight'] as num? ?? 0) !=
                null)
        .toList();
