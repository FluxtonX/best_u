import 'package:best_u/services/pro_access_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 10, 8);
  test('verified and lifetime promotion users are eligible', () {
    expect(
        eligiblePro(verified: true, active: false, lifetime: false, now: now),
        true);
    expect(eligiblePro(verified: false, active: true, lifetime: true, now: now),
        true);
  });
  test(
      'active trial and canceled-but-unexpired access; expired and free denied',
      () {
    expect(
        eligiblePro(
            verified: false,
            active: true,
            lifetime: false,
            expiresAt: now.add(const Duration(days: 1)),
            now: now),
        true);
    expect(
        eligiblePro(
            verified: false,
            active: true,
            lifetime: false,
            expiresAt: now,
            now: now),
        false);
    expect(
        eligiblePro(verified: false, active: false, lifetime: false, now: now),
        false);
  });
}
