import 'package:flutter/services.dart';
import 'nutrition_day.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/fasting_session.dart';
import 'notification_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// NOTIFICATION IDs
//   We reserve a block of IDs per session so we can cancel them individually.
//   Base = sessionId.hashCode & 0xFFFFF  (stay within int32)
//   +0  = 100% completion
//   +1  = 25% milestone
//   +2  = 50% milestone
//   +3  = 75% milestone
//   +4…+23 = 20 hourly hunger-check reminders (Intermediate/Elite)
// ─────────────────────────────────────────────────────────────────────────────

class NutritionRepository {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FlutterLocalNotificationsPlugin _notifications =
      NotificationService.instance.plugin;

  String get _kActiveSessionKey => 'nutrition_active_session_id_$_uid';

  StreamController<FastingSession?>? _sessionCtrl;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sessionListener;
  Future<void> _scheduleQueue = Future.value();
  bool _disposed = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _metaListener;

  NutritionRepository() {
    _sessionCtrl = StreamController.broadcast();
    _restoreActiveSession();
    if (_auth.currentUser != null) {
      _metaListener = _metaRef.snapshots().listen((snapshot) {
        if (_disposed) return;
        final level = (snapshot.data()?['level'] as num?)?.toInt() ?? 0;
        scheduleDailyCheckIns(level).catchError((Object error) {
          debugPrint('Could not refresh check-in times: $error');
        });
      });
    }
  }

  // ── Auth ───────────────────────────────────────────────────────────────────

  String get _uid {
    final u = _auth.currentUser;
    if (u == null) throw Exception('No authenticated user');
    return u.uid;
  }

  // ── Firestore refs ─────────────────────────────────────────────────────────

  DocumentReference<Map<String, dynamic>> get _metaRef =>
      _db.collection('users').doc(_uid).collection('nutrition').doc('meta');

  CollectionReference<Map<String, dynamic>> get _sessionsRef =>
      _metaRef.collection('sessions');

  CollectionReference<Map<String, dynamic>> get _mealsRef =>
      _metaRef.collection('meals');

  DocumentReference<Map<String, dynamic>> get _profileRef =>
      _db.collection('users').doc(_uid);

  // ── Session stream ─────────────────────────────────────────────────────────

  Stream<FastingSession?> get sessionStream => _sessionCtrl!.stream;

  // ── Notifications ──────────────────────────────────────────────────────────

  Future<void> _initNotifications() async {
    tz.initializeTimeZones();
    String? zone;
    try {
      zone = await const MethodChannel('best_u/timezone')
          .invokeMethod<String>('getTimezone');
    } on MissingPluginException catch (error) {
      // Older installs and add-to-app engines may not have the host method
      // channel yet. Keep fasting usable and use the device's current offset.
      debugPrint('Timezone channel unavailable; using device offset: $error');
    } on PlatformException catch (error) {
      debugPrint('Could not read device timezone; using device offset: $error');
    }
    try {
      if (zone != null) {
        tz.setLocalLocation(tz.getLocation(zone));
      } else {
        _setFixedDeviceTimezone();
      }
    } on ArgumentError catch (error) {
      debugPrint('Unknown timezone "$zone"; using device offset: $error');
      _setFixedDeviceTimezone();
    }
    await NotificationService.instance.initialize();
  }

  void _setFixedDeviceTimezone() {
    final offset = DateTime.now().timeZoneOffset.inMilliseconds;
    final abbreviation = DateTime.now().timeZoneName;
    tz.setLocalLocation(tz.Location(
      'device-current-offset',
      const [0],
      const [0],
      [tz.TimeZone(offset, isDst: false, abbreviation: abbreviation)],
    ));
  }

  /// Returns a stable base notification-ID for a session (fits in int32).
  int _baseId(String sessionId) {
    var hash = 2166136261;
    for (final unit in sessionId.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0x7fffffff;
    }
    return 1000 + (hash % 60000000) * 24;
  }

  NotificationDetails get _notifDetails {
    const android = AndroidNotificationDetails(
      'fasting_channel',
      'Fasting reminders',
      channelDescription: 'Notifications for fasting milestones and reminders',
      importance: Importance.max,
      priority: Priority.high,
      sound: RawResourceAndroidNotificationSound('beep'),
      playSound: true,
    );
    const ios = DarwinNotificationDetails(
      sound: 'beep.mp3',
      presentSound: true,
    );
    return const NotificationDetails(android: android, iOS: ios);
  }

  Future<void> _safeZonedSchedule(int id, String title, String body,
      tz.TZDateTime scheduledDate, NotificationDetails notificationDetails,
      {String? payload, DateTimeComponents? repeat}) async {
    await _initNotifications();
    if (!await NotificationService.instance.remindersEnabled()) return;
    await _notifications.zonedSchedule(
      id,
      title,
      body,
      scheduledDate,
      notificationDetails,
      payload: payload,
      matchDateTimeComponents: repeat,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  /// Schedule the four milestone notifications for a session.
  /// milestoneKey: '25', '50', '75', '100'
  Future<void> _scheduleMilestoneNotifications(
    String sessionId,
    DateTime startedAt,
    DateTime endsAt,
  ) async {
    final base = _baseId(sessionId);
    final totalSeconds = endsAt.difference(startedAt).inSeconds;

    final milestones = [
      (
        '25',
        1,
        'Quarter-way there! 💪',
        'Keep going — you\'re 25% through your fast.'
      ),
      (
        '50',
        2,
        'Halfway! Great work 🔥',
        'You\'ve hit 50% — the hardest part is behind you.'
      ),
      (
        '75',
        3,
        'Almost there! 🏃',
        '75% done — finish strong, your goal is close.'
      ),
      (
        '100',
        0,
        'Fasting target reached',
        'Open Nutrition Coach to confirm whether you completed your fast.'
      ),
    ];

    for (final (key, offset, title, body) in milestones) {
      final pct = int.parse(key) / 100.0;
      final fireAt =
          startedAt.add(Duration(seconds: (totalSeconds * pct).round()));
      if (fireAt.isBefore(DateTime.now())) continue;
      await _safeZonedSchedule(
        base + offset,
        title,
        body,
        tz.TZDateTime.from(fireAt, tz.local),
        _notifDetails,
      );
    }
  }

  String dayKey(DateTime date) => nutritionDayKey(date);

  Future<Map<String, dynamic>> todayAnswers() async =>
      (await _metaRef
              .collection('dailyCheckIns')
              .doc(dayKey(DateTime.now()))
              .get())
          .data() ??
      {};

  Future<void> saveCheckIn(int step, bool eaten) async {
    await _metaRef.collection('dailyCheckIns').doc(dayKey(DateTime.now())).set({
      'date': dayKey(DateTime.now()),
      'answers': {
        '$step': {'eaten': eaten, 'answeredAt': Timestamp.now()}
      },
    }, SetOptions(merge: true));
  }

  /// Rolling local-calendar schedules avoid UTC recurring-time drift. Refresh
  /// on launch/resume, level changes and settings changes. iOS has a 64 limit.
  Future<void> scheduleDailyCheckIns(int level) {
    final next = _scheduleQueue.then((_) => _scheduleDailyCheckIns(level));
    _scheduleQueue = next.catchError((Object error) {
      debugPrint('Check-in scheduling failed: $error');
    });
    return next;
  }

  Future<void> _scheduleDailyCheckIns(int level) async {
    for (var id = 100; id < 132; id++) {
      await _notifications.cancel(id);
    }
    final profile = (await _profileRef.get()).data();
    if (profile?['notificationsEnabled'] == false ||
        !await NotificationService.instance.remindersEnabled()) {
      return;
    }
    final meta = (await _metaRef.get()).data() ?? {};
    final configured = meta['checkInMinutes'];
    final minutes = configured is List
        ? configured
            .whereType<int>()
            .where((m) => m >= 0 && m < 1440)
            .toSet()
            .take(4)
            .toList()
        : (level == 0
            ? [480, 630, 720]
            : level == 1
                ? [480, 660, 840]
                : [480, 660, 840, 960]);
    await _initNotifications();
    final answers = (await todayAnswers())['answers'];
    final times = minutes.toSet().take(4).toList();
    for (var step = 0; step < times.length; step++) {
      final when = tz.TZDateTime.from(
          nextNutritionCheckIn(DateTime.now(), times[step],
              answeredToday: answers is Map && answers.containsKey('$step')),
          tz.local);
      await _safeZonedSchedule(
          100 + step,
          'Nutrition Coach 🥗',
          'Have you eaten yet? Tap to update your meal check-in.',
          when,
          _notifDetails,
          payload: 'nutrition-daily:$_uid:$step',
          repeat: DateTimeComponents.time);
    }
  }

  /// Cancel all notifications associated with a session (0 through 23).
  Future<void> cancelAllSessionNotifications(String sessionId) async {
    final base = _baseId(sessionId);
    for (int i = 0; i < 24; i++) {
      try {
        await _notifications.cancel(base + i);
      } catch (_) {}
    }
  }

  // ── Restore persisted session ──────────────────────────────────────────────

  Future<void> _restoreActiveSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString(_kActiveSessionKey);
      if (id != null) {
        final doc = await _sessionsRef.doc(id).get();
        if (doc.exists) {
          final session = FastingSession.fromDoc(doc);
          _sessionCtrl?.add(session);
          if (_disposed) return;
          // Live listener for remote changes
          _sessionListener = _sessionsRef.doc(id).snapshots().listen((snap) {
            _sessionCtrl?.add(FastingSession.fromDoc(snap));
          });
          return;
        }
      } else {
        // Fallback: check if an active session exists in Firestore
        final activeSnap = await _sessionsRef
            .where('status', isEqualTo: 'active')
            .limit(1)
            .get();
        if (activeSnap.docs.isNotEmpty) {
          final doc = activeSnap.docs.first;
          final session = FastingSession.fromDoc(doc);
          await prefs.setString(_kActiveSessionKey, doc.id);
          _sessionCtrl?.add(session);
          if (_disposed) return;
          _sessionListener =
              _sessionsRef.doc(doc.id).snapshots().listen((snap) {
            _sessionCtrl?.add(FastingSession.fromDoc(snap));
          });
          return;
        }
      }
      // If no active session, check if there are sessions completed today
      final todaySessions = await getTodaySessions();
      if (todaySessions.isNotEmpty) {
        _sessionCtrl?.add(todaySessions.last);
        return;
      }
      _sessionCtrl?.add(null);
    } catch (e) {
      debugPrint('Restore session error: $e');
      _sessionCtrl?.add(null);
    }
  }

  // ── Session lifecycle ──────────────────────────────────────────────────────

  /// Start a new fasting session.
  /// level: 0=Beginner (12h), 1=Intermediate (16h), 2=Elite (20h)
  Future<FastingSession> startSession({
    required Duration duration,
    int level = 0,
    Map<String, dynamic>? meta,
  }) async {
    final now = DateTime.now();
    final endsAt = now.add(duration);

    final doc = _sessionsRef.doc('day_${dayKey(now)}_level_$level');
    final session = await _db.runTransaction((transaction) async {
      final previous = FastingSession.fromDoc(await transaction.get(doc));
      if (previous != null) return previous;
      final created = FastingSession(
          id: doc.id, startedAt: now, endsAt: endsAt, level: level, meta: meta);
      transaction.set(doc, {
        ...created.toJson(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp()
      });
      return created;
    });

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActiveSessionKey, doc.id);

    // Persist level on meta doc and top-level user document
    await _metaRef.set({'level': level}, SetOptions(merge: true));
    await _profileRef.set({
      'fastingStartTime': Timestamp.fromDate(session.startedAt),
      'fastingEndsAt': Timestamp.fromDate(session.endsAt!),
      'selectedLevel': level,
      'isFastingActive': !session.hasEnded,
      'lastFastingSessionId': doc.id,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Push to stream and start live listener
    await _sessionListener?.cancel();
    _sessionCtrl?.add(session);
    _sessionListener = _sessionsRef.doc(doc.id).snapshots().listen((snap) {
      _sessionCtrl?.add(FastingSession.fromDoc(snap));
    });

    // Schedule all milestone + hunger-check notifications
    if (!session.hasEnded) {
      await _scheduleMilestoneNotifications(
          doc.id, session.startedAt, session.endsAt!);
    }
    await scheduleDailyCheckIns(level);

    return session;
  }

  Future<void> pauseSession(String sessionId) async {
    final now = DateTime.now();
    await _sessionsRef.doc(sessionId).set({
      'status': 'paused',
      'pausedAt': Timestamp.fromDate(now),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _profileRef.set({
      'isFastingActive': false,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await cancelAllSessionNotifications(sessionId);
  }

  Future<void> resumeSession(String sessionId) async {
    final doc = await _sessionsRef.doc(sessionId).get();
    if (!doc.exists) return;
    final data = doc.data()!;
    final pausedTs = data['pausedAt'] as Timestamp?;
    final endsTs = data['endsAt'] as Timestamp?;
    final startedTs = data['startedAt'] as Timestamp?;
    final level = (data['level'] as int?) ?? 0;

    if (pausedTs == null || endsTs == null || startedTs == null) {
      await _sessionsRef
          .doc(sessionId)
          .set({'status': 'active'}, SetOptions(merge: true));
      await _profileRef.set({
        'isFastingActive': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return;
    }

    final pausedAt = pausedTs.toDate();
    final endsAt = endsTs.toDate();
    final startedAt = startedTs.toDate();
    final pausedDuration = DateTime.now().difference(pausedAt);
    final newEnds = endsAt.add(pausedDuration);
    final newStart =
        startedAt.add(pausedDuration); // shift for accurate milestones

    await _sessionsRef.doc(sessionId).set({
      'status': 'active',
      'pausedAt': null,
      'endsAt': Timestamp.fromDate(newEnds),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _profileRef.set({
      'isFastingActive': true,
      'fastingEndsAt': Timestamp.fromDate(newEnds),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Re-schedule notifications from the shifted start
    await _scheduleMilestoneNotifications(sessionId, newStart, newEnds);
    await scheduleDailyCheckIns(level);
  }

  Future<FastingSession?> completeSession(String sessionId) async {
    final now = DateTime.now();
    final snapshot = await _sessionsRef.doc(sessionId).get();
    final session = FastingSession.fromDoc(snapshot);
    if (session == null || session.hasEnded || session.status != 'active') {
      return session;
    }
    final persisted =
        await _db.runTransaction<FastingSession?>((transaction) async {
      final ref = _sessionsRef.doc(sessionId);
      final current = FastingSession.fromDoc(await transaction.get(ref));
      if (current == null || current.hasEnded || current.status != 'active') {
        return current;
      }
      final achieved = current.endsAt != null && !now.isBefore(current.endsAt!);
      transaction.set(
          ref,
          {
            'status': achieved ? 'completed' : 'stopped_early',
            'endedAt': Timestamp.fromDate(now),
            'dayComplete': achieved,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true));
      return current.copyWith(
          status: achieved ? 'completed' : 'stopped_early',
          endedAt: now,
          dayComplete: achieved);
    });

    await _profileRef.set({
      'isFastingActive': false,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getString(_kActiveSessionKey);
    if (current == sessionId) await prefs.remove(_kActiveSessionKey);

    await cancelAllSessionNotifications(sessionId);
    return persisted;
  }

  /// Marks dayComplete=true without ending the session (milestone popup gating).
  Future<void> markDayComplete(String sessionId) async {
    await _sessionsRef.doc(sessionId).set({
      'dayComplete': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ── YES / NO response ──────────────────────────────────────────────────────

  /// Save the user's answer to the mid-fast "Have you eaten yet?" prompt.
  /// response: 'yes' | 'no'
  Future<void> saveYesNoResponse(String sessionId, String response) async {
    await _sessionsRef.doc(sessionId).set({
      'yesNoResponse': response,
      'checkInAnswers': {response: Timestamp.now()},
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (response == 'yes') {
      // Ending a fast only succeeds if its target time was reached.
      await completeSession(sessionId);
    }
  }

  // ── Reminder milestone tracking ────────────────────────────────────────────

  /// Mark a milestone key (e.g. '25', '50') as already fired in Firestore
  /// so it is not triggered again after app restart.
  Future<void> markReminderFired(String sessionId, String key) async {
    await _sessionsRef.doc(sessionId).set({
      'remindersFired': FieldValue.arrayUnion([key]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ── Meal completion ────────────────────────────────────────────────────────

  Future<void> saveMealCompletion({
    required String sessionId,
    required String mealType,
    Map<String, dynamic>? meta,
  }) async {
    final now = DateTime.now();
    await _mealsRef.add({
      'sessionId': sessionId,
      'mealType': mealType,
      'meta': meta ?? {},
      'completedAt': Timestamp.fromDate(now),
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Mark session as meal-logged
    await _sessionsRef.doc(sessionId).set({
      'mealLogged': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ── Weight / goal ──────────────────────────────────────────────────────────

  /// Save current weight and goal weight to the user's Firestore profile.
  Future<void> saveUserWeightGoal({
    required double currentWeight,
    required double goalWeight,
  }) async {
    await _profileRef.set({
      'weight': currentWeight,
      'targetWeight': goalWeight,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Load current & goal weight from the user's Firestore profile.
  Future<Map<String, double>> loadUserWeightGoal() async {
    try {
      final doc = await _profileRef.get();
      final d = doc.data() ?? {};
      final current = (d['weight'] as num?)?.toDouble() ?? 0.0;
      final goal = (d['targetWeight'] as num?)?.toDouble() ?? 0.0;
      return {'currentWeight': current, 'goalWeight': goal};
    } catch (_) {
      return {'currentWeight': 0.0, 'goalWeight': 0.0};
    }
  }

  // ── Level preference ───────────────────────────────────────────────────────

  Future<int> getSavedLevel() async {
    try {
      final doc = await _metaRef.get();
      return (doc.data()?['level'] as int?) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> saveLevel(int level) async {
    await _metaRef.set({'level': level}, SetOptions(merge: true));
  }

  /// Get all fasting sessions created or active today.
  Future<List<FastingSession>> getTodaySessions() async {
    try {
      final now = DateTime.now();
      final startOfDay = DateTime(now.year, now.month, now.day);
      final snap = await _sessionsRef
          .where('startedAt',
              isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
          .where('startedAt',
              isLessThan: Timestamp.fromDate(
                  DateTime(now.year, now.month, now.day + 1)))
          .get();
      return snap.docs
          .map((d) => FastingSession.fromDoc(d))
          .whereType<FastingSession>()
          .toList();
    } catch (e) {
      debugPrint('NutritionRepository.getTodaySessions error: $e');
      return [];
    }
  }

  // ── Analytics ─────────────────────────────────────────────────────────────

  /// Returns the rich analytics map used by the Analytics tab and Coach tab.
  Future<Map<String, dynamic>> getNutritionAnalytics() async {
    final sessionsSnap = await _sessionsRef.get();
    final mealsSnap = await _mealsRef.get();

    final sessions = sessionsSnap.docs.map((d) => d.data()).toList();
    final meals = mealsSnap.docs.map((d) => d.data()).toList();

    // ── Completion stats ──────────────────────────────────────────────────
    double totalFastingHours = 0.0;
    bool achievedGoal(Map<String, dynamic> data) {
      final target = (data['endsAt'] as Timestamp?)?.toDate();
      final ended = (data['endedAt'] as Timestamp?)?.toDate();
      return data['status'] == 'completed' &&
          target != null &&
          ended != null &&
          !ended.isBefore(target);
    }

    int completed = 0;
    for (final s in sessions) {
      final started = (s['startedAt'] as Timestamp?)?.toDate();
      final ended = (s['endedAt'] as Timestamp?)?.toDate() ??
          (s['endsAt'] as Timestamp?)?.toDate();
      if (started != null && ended != null) {
        totalFastingHours += ended.difference(started).inMinutes / 60.0;
      }
      if (achievedGoal(s)) completed++;
    }
    final completionPct = sessions.isEmpty
        ? 0.0
        : double.parse(
            ((completed / sessions.length) * 100.0).toStringAsFixed(1));

    // ── Streak ────────────────────────────────────────────────────────────
    final completedSessions = sessions.where(achievedGoal).toList()
      ..sort((a, b) {
        final at = (a['startedAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
        final bt = (b['startedAt'] as Timestamp?)?.toDate() ?? DateTime(2000);
        return bt.compareTo(at);
      });

    int streak = 0;
    DateTime? lastDay;
    for (final s in completedSessions) {
      final dt = (s['startedAt'] as Timestamp?)?.toDate();
      if (dt == null) break;
      final d = DateTime(dt.year, dt.month, dt.day);
      if (lastDay == null) {
        final today = DateTime.now();
        final todayDate = DateTime(today.year, today.month, today.day);
        if (d == todayDate ||
            d == todayDate.subtract(const Duration(days: 1))) {
          streak = 1;
          lastDay = d;
        } else {
          break;
        }
      } else {
        if (lastDay.difference(d).inDays == 1) {
          streak++;
          lastDay = d;
        } else if (d == lastDay) {
          continue;
        } else {
          break;
        }
      }
    }

    // ── 7-day fasting hours ───────────────────────────────────────────────
    final now = DateTime.now();
    final List<double> weeklyHours = List.filled(7, 0.0);
    for (final s in sessions) {
      final started = (s['startedAt'] as Timestamp?)?.toDate();
      final ended = (s['endedAt'] as Timestamp?)?.toDate() ??
          (s['endsAt'] as Timestamp?)?.toDate();
      if (started == null || ended == null) continue;
      final daysAgo = now
          .difference(DateTime(started.year, started.month, started.day))
          .inDays;
      if (daysAgo >= 0 && daysAgo < 7) {
        weeklyHours[6 - daysAgo] += ended.difference(started).inMinutes / 60.0;
      }
    }

    // ── Weekly consistency ────────────────────────────────────────────────
    final List<bool> weeklyConsistency = List.filled(7, false);
    for (final s in sessions) {
      if (!achievedGoal(s)) continue;
      final started = (s['startedAt'] as Timestamp?)?.toDate();
      if (started == null) continue;
      final daysAgo = now
          .difference(DateTime(started.year, started.month, started.day))
          .inDays;
      if (daysAgo >= 0 && daysAgo < 7) {
        weeklyConsistency[6 - daysAgo] = true;
      }
    }

    // ── Longest fast ──────────────────────────────────────────────────────
    double longestFastH = 0.0;
    for (final s in sessions) {
      final started = (s['startedAt'] as Timestamp?)?.toDate();
      final ended = (s['endedAt'] as Timestamp?)?.toDate() ??
          (s['endsAt'] as Timestamp?)?.toDate();
      if (started != null && ended != null) {
        final h = ended.difference(started).inMinutes / 60.0;
        if (h > longestFastH) longestFastH = h;
      }
    }

    return {
      'totalFastingHours': double.parse(totalFastingHours.toStringAsFixed(1)),
      'sessionsCount': sessions.length,
      'mealsCount': meals.length,
      'completionPct': completionPct,
      'streak': streak,
      'weeklyHours': weeklyHours,
      'weeklyConsistency': weeklyConsistency,
      'longestFastH': double.parse(longestFastH.toStringAsFixed(1)),
      'avgFastH': sessions.isEmpty
          ? 0.0
          : double.parse(
              (totalFastingHours / sessions.length).toStringAsFixed(1)),
    };
  }

  // ── Coach message ──────────────────────────────────────────────────────────

  Future<String> generateCoachMessage() async {
    final analytics = await getNutritionAnalytics();
    final pct = (analytics['completionPct'] as double?) ?? 0.0;
    final hours = (analytics['totalFastingHours'] as double?) ?? 0.0;
    final streak = (analytics['streak'] as int?) ?? 0;
    final sessionsCount = (analytics['sessionsCount'] as int?) ?? 0;

    if (streak >= 7 && pct > 80) {
      return "You're on fire — $streak-day streak! Keep the momentum!";
    }
    if (pct > 80 && hours > 30) {
      return "Outstanding work — your consistency is paying off. Stay the course.";
    }
    if (streak >= 3) {
      return "$streak-day streak! Good consistency — focus on sustainable progress.";
    }
    if (pct > 50) {
      return "Good consistency — focus on sustainable progress. You've got this!";
    }
    if (sessionsCount == 0) {
      return "Start your first fast today — every journey begins with a single step.";
    }
    return "Try to hit one more fast this week — small wins add up.";
  }

  // ── Dispose ────────────────────────────────────────────────────────────────

  void dispose() {
    _disposed = true;
    _sessionListener?.cancel();
    _metaListener?.cancel();
    _sessionCtrl?.close();
    _sessionCtrl = null;
  }
}
