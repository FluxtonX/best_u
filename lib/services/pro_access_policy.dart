/// Only trusted server-owned entitlement documents can grant paid/promotional
/// access. Cancellation keeps access until expiry; expired trials do not.
bool eligiblePro(
        {required bool verified,
        required bool active,
        required bool lifetime,
        DateTime? expiresAt,
        required DateTime now}) =>
    verified ||
    (active && (lifetime || (expiresAt != null && expiresAt.isAfter(now))));
