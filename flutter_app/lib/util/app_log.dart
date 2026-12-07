import 'package:flutter/foundation.dart';

/// Lightweight error logging for previously silent `catch (_)` blocks.
///
/// Behaviour is unchanged for callers (they still return their fallback
/// values); this only makes failures visible in debug logs / device logs
/// instead of vanishing, so backend or parsing outages can be diagnosed.
/// Swap the body for a remote reporter (e.g. Sentry/Crashlytics) later
/// without touching call sites.
/// Informational counterpart to [logError] for noteworthy but non-error
/// events (e.g. load-time data dedupe) that should be visible in device
/// logs without being reported as failures.
void logInfo(String context, String message) {
  debugPrint('[$context] $message');
}

void logError(String context, Object error, [StackTrace? stackTrace]) {
  debugPrint('[$context] $error');
  if (stackTrace != null) {
    debugPrintStack(stackTrace: stackTrace, label: context);
  }
}

/// Derives a notification ID that will not collide with another
/// notification fired in the same second (the previous scheme used
/// epoch-seconds alone, so two alerts in one second overwrote each other).
/// Millisecond resolution plus a content seed keeps IDs distinct and
/// within the positive 31-bit range notification plugins expect.
int notificationIdFor(String seed) {
  final ms = DateTime.now().millisecondsSinceEpoch;
  return ((ms % 2000000000) + (seed.hashCode & 0x3FF)) & 0x7fffffff;
}
