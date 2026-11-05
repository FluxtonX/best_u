import 'package:best_u/models/fasting_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime(2026, 10, 5, 0);
  final target = DateTime(2026, 10, 5, 14);

  FastingSession session(DateTime end, {String status = 'completed'}) =>
      FastingSession(
        id: 'test',
        startedAt: start,
        endsAt: target,
        endedAt: end,
        status: status,
        dayComplete: true,
        level: 1,
      );

  test(
      '11 AM stop does not achieve the 2 PM goal, even with legacy completion flags',
      () {
    final stopped = session(DateTime(2026, 10, 5, 11));
    expect(stopped.goalAchieved, isFalse);
    expect(stopped.hasEnded, isTrue);
    expect(stopped.progressPct(), closeTo(11 / 14, 0.0001));
  });

  test('cancelled fast stays at its actual progress after the deadline', () {
    final stopped = session(DateTime(2026, 10, 5, 11), status: 'cancelled');
    expect(stopped.progressPct(), lessThan(1));
    expect(stopped.goalAchieved, isFalse);
  });

  test('reaching the target or later achieves the fast', () {
    expect(session(target).goalAchieved, isTrue);
    expect(
        session(target.add(const Duration(minutes: 10))).goalAchieved, isTrue);
    expect(session(target).progressPct(), 1);
  });
}
