import 'package:best_u/services/entitlement_service.dart';
import 'package:best_u/services/exercise_performance.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:best_u/services/local_workout_plan_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

class ApiResponse {
  final int statusCode;
  final String body;

  const ApiResponse(this.statusCode, this.body);
}

class ApiService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final LocalWorkoutPlanService _localPlan = LocalWorkoutPlanService();

  static Map<String, dynamic>? _progressSummaryCache;
  static List<Map<String, dynamic>>? _weightHistoryCache;
  static List<Map<String, dynamic>>? _personalBestsCache;
  static Map<String, dynamic>? _transformationPhotosCache;
  static DateTime? _progressCacheTime;

  static void clearProgressCache() {
    _progressSummaryCache = null;
    _weightHistoryCache = null;
    _personalBestsCache = null;
    _transformationPhotosCache = null;
    _progressCacheTime = null;
  }

  User get _currentUser {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('No authenticated Firebase user found.');
    }
    return user;
  }

  DocumentReference<Map<String, dynamic>> get _userRef {
    return _db.collection('users').doc(_currentUser.uid);
  }

  ApiResponse _ok(dynamic data, {int statusCode = 200}) {
    return ApiResponse(
        statusCode,
        jsonEncode({
          'success': true,
          'data': _jsonSafe(data),
        }));
  }

  ApiResponse _message(String message, {int statusCode = 200}) {
    return ApiResponse(
        statusCode,
        jsonEncode({
          'success': statusCode < 400,
          'message': message,
        }));
  }

  dynamic _jsonSafe(dynamic value) {
    if (value is Timestamp) return value.toDate().toIso8601String();
    if (value is DateTime) return value.toIso8601String();
    if (value is DocumentReference) return value.path;
    if (value is List) return value.map(_jsonSafe).toList();
    if (value is Map) {
      return value
          .map((key, item) => MapEntry(key.toString(), _jsonSafe(item)));
    }
    return value;
  }

  Future<Map<String, dynamic>> _ensureProfile() async {
    final user = _currentUser;
    final snapshot = await _userRef.get();
    if (snapshot.exists) {
      final data = _withProfileAliases(snapshot.data()!);
      return {
        'id': user.uid,
        'firebaseUid': user.uid,
        'email': user.email,
        ...data,
      };
    }

    final profile = {
      'firebaseUid': user.uid,
      'email': user.email ?? '',
      'name': user.displayName ?? 'User',
      'onboardingCompleted': false,
      'streak': 0,
      'weightLost': 0,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await _userRef.set(profile, SetOptions(merge: true));

    return {
      'id': user.uid,
      ...profile,
      'createdAt': DateTime.now(),
      'updatedAt': DateTime.now(),
    };
  }

  Future<ApiResponse> onboarding(Map<String, dynamic> userData,
      {bool markCompleted = true}) async {
    final currentWeight = userData['currentWeight'] ?? userData['weight'];
    final goal = userData['goal'] ??
        ((userData['goals'] is List && (userData['goals'] as List).isNotEmpty)
            ? (userData['goals'] as List).first
            : null);

    final profile = {
      ...userData,
      'weight': currentWeight,
      'currentWeight': currentWeight,
      if (currentWeight is num && currentWeight > 0) ...{
        'firstDayWeight': currentWeight,
        'startWeight': currentWeight,
      },
      'goal': goal,
      'goals': userData['goals'] ?? [goal ?? 'Weight Loss'],
      'experienceLevel': userData['fitnessLevel'] ?? 'Beginner',
      'onboardingCompleted': markCompleted,
      'currentWeek': 1,
      'currentDay': 1,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    await _userRef.set(profile, SetOptions(merge: true));
    await _userRef.collection('progress').doc('program').set({
      'currentWeek': 1,
      'currentDay': 1,
      'completedWorkouts': <String>[],
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return _ok(await _ensureProfile(), statusCode: 201);
  }

  Future<ApiResponse> getProfile() async {
    return _ok(await _ensureProfile());
  }

  Future<ApiResponse> updateProfile(Map<String, dynamic> profileData) async {
    final normalizedData = _withProfileAliases(profileData);
    await _userRef.set({
      ...normalizedData,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return _ok(await _ensureProfile());
  }

  Map<String, dynamic> _withProfileAliases(Map<String, dynamic> data) {
    final normalized = Map<String, dynamic>.from(data);
    if (normalized['fitnessLevel'] != null &&
        normalized['experienceLevel'] == null) {
      normalized['experienceLevel'] = normalized['fitnessLevel'];
    }
    if (normalized['experienceLevel'] != null &&
        normalized['fitnessLevel'] == null) {
      normalized['fitnessLevel'] = normalized['experienceLevel'];
    }
    if (normalized['currentWeight'] != null && normalized['weight'] == null) {
      normalized['weight'] = normalized['currentWeight'];
    }
    if (normalized['weight'] != null && normalized['currentWeight'] == null) {
      normalized['currentWeight'] = normalized['weight'];
    }
    if (normalized['goals'] is List &&
        (normalized['goals'] as List).isNotEmpty &&
        normalized['goal'] == null) {
      normalized['goal'] = (normalized['goals'] as List).first;
    }
    if (normalized['goal'] != null && normalized['goals'] == null) {
      normalized['goals'] = [normalized['goal']];
    }
    return normalized;
  }

  Future<ApiResponse> getDashboardSummary() async {
    final profile = await _ensureProfile();
    final programProgress = await _programProgress();
    final currentWeek = programProgress['currentWeek'] ?? 1;
    final currentDay = programProgress['currentDay'] ?? 1;
    final workoutId = _localWorkoutId(currentWeek, currentDay);
    final todayWorkout = await _localPlan.loadWorkout(workoutId);

    // --- Real week stats ---
    final completionsSnapshot =
        await _userRef.collection('workoutCompletions').get();
    final completions =
        completionsSnapshot.docs.map((doc) => doc.data()).toList();

    // Week progress: workouts completed in current Mon–Sun week
    final completedThisWeek = _thisWeekCompletedCount(completions);

    // Weekly streak: how many consecutive past weeks had all 3 days done
    final weeklyStreak = _weeklyStreakCount(completions);

    // Weight progress: difference between first logged weight and latest logged weight.
    // If no logs are present, progress is 0.0 kg.
    final weightLogsSnapshot = await _userRef.collection('weightLogs').get();
    double weightProgress = 0.0;
    if (weightLogsSnapshot.docs.isNotEmpty) {
      final logs = weightLogsSnapshot.docs.map((doc) => doc.data()).toList();
      logs.sort((a, b) {
        final aDate =
            _dateFrom(a['createdAt']) ?? _dateFrom(a['date']) ?? DateTime.now();
        final bDate =
            _dateFrom(b['createdAt']) ?? _dateFrom(b['date']) ?? DateTime.now();
        return aDate.compareTo(bDate);
      });
      final firstWeight = (logs.first['weight'] as num).toDouble();
      final latestWeight = (logs.last['weight'] as num).toDouble();
      weightProgress =
          double.parse((latestWeight - firstWeight).toStringAsFixed(1));
    }

    // Day-lock: if the most recent completion was today, lock the next workout
    bool isDayLocked = false;
    DateTime? lastCompletedAt;
    for (final c in completions) {
      if (c['isCompleted'] == false || c['isAbandoned'] == true) {
        continue;
      }
      final date = _dateFrom(c['completedAt']);
      if (date != null &&
          (lastCompletedAt == null || date.isAfter(lastCompletedAt))) {
        lastCompletedAt = date;
      }
    }
    if (lastCompletedAt != null) {
      final now = DateTime.now();
      isDayLocked = lastCompletedAt.year == now.year &&
          lastCompletedAt.month == now.month &&
          lastCompletedAt.day == now.day;
    }

    return ApiResponse(
        200,
        jsonEncode({
          'success': true,
          'user': {
            'name': profile['name'] ?? 'User',
            'streak': weeklyStreak,
            'weightLost': profile['weightLost'] ?? 0,
          },
          'activeProgram': {
            'name': 'Best-U 8-Week Transformation',
            'currentWeek': currentWeek,
            'totalWeeks': 8,
          },
          'todayWorkout': {
            'id': workoutId,
            'name': todayWorkout?['title'] ?? 'Workout',
            'durationMinutes': todayWorkout?['durationMinutes'] ?? 45,
            'exercisesCount':
                (todayWorkout?['exercises'] as List?)?.length ?? 0,
          },
          'weekStats': {
            'completedThisWeek': completedThisWeek,
            'totalThisWeek': 3,
            'weeklyStreak': weeklyStreak,
            'weightProgress': weightProgress,
            'isDayLocked': isDayLocked,
            'nextDay': currentDay,
            'nextWeek': currentWeek,
          },
        }));
  }

  /// Returns how many workouts were completed in the current Mon–Sun week.
  int _thisWeekCompletedCount(List<Map<String, dynamic>> completions) {
    final now = DateTime.now();
    // Find Monday of this week
    final monday = now.subtract(Duration(days: now.weekday - 1));
    final weekStart = DateTime(monday.year, monday.month, monday.day);
    final weekEnd = weekStart.add(const Duration(days: 7));

    return completions
        .where((c) {
          final date = _dateFrom(c['completedAt']);
          if (date == null) return false;
          if (c['isCompleted'] == false) return false;
          return date.isAfter(weekStart.subtract(const Duration(seconds: 1))) &&
              date.isBefore(weekEnd);
        })
        .map((c) => c['workoutId'])
        .toSet()
        .length;
  }

  /// Returns the weekly streak: number of consecutive past weeks
  /// where at least 3 workouts were completed.
  int _weeklyStreakCount(List<Map<String, dynamic>> completions) {
    if (completions.isEmpty) return 0;
    final now = DateTime.now();
    int streak = 0;

    // Check up to 52 past weeks
    for (int weeksAgo = 1; weeksAgo <= 52; weeksAgo++) {
      final weekOffset = Duration(days: weeksAgo * 7);
      final refDay = now.subtract(weekOffset);
      final monday = refDay.subtract(Duration(days: refDay.weekday - 1));
      final weekStart = DateTime(monday.year, monday.month, monday.day);
      final weekEnd = weekStart.add(const Duration(days: 7));

      final count = completions
          .where((c) {
            final date = _dateFrom(c['completedAt']);
            if (date == null) return false;
            if (c['isCompleted'] == false) return false;
            return date
                    .isAfter(weekStart.subtract(const Duration(seconds: 1))) &&
                date.isBefore(weekEnd);
          })
          .map((c) => c['workoutId'])
          .toSet()
          .length;

      if (count >= 3) {
        streak++;
      } else {
        break; // Streak broken
      }
    }
    return streak;
  }

  Future<ApiResponse> getDailyQuote() async {
    return _ok({
      'quote': "The only bad workout is the one that didn't happen.",
      'author': 'Best-U',
    });
  }

  Future<ApiResponse> getPrograms({int page = 1, int limit = 10}) async {
    final activeProgram = await _localPlan.loadActiveProgram();
    return _ok([activeProgram]);
  }

  Future<ApiResponse> getActiveProgram({String? level}) async {
    String currentLevel = level ?? 'beginner';
    if (level == null) {
      try {
        final snap = await _userRef.get();
        currentLevel = snap.data()?['strengthLevel'] as String? ?? 'beginner';
      } catch (_) {}
    }

    final program = await _localPlan.loadActiveProgram(level: currentLevel);
    final progress = await _programProgress(level: currentLevel);
    final completedIds = (progress['completedWorkouts'] as List? ?? [])
        .map((id) => '$id')
        .toSet();

    // Fetch completion timestamps so plan screen can detect same-day locks
    final completionsSnapshot =
        await _userRef.collection('workoutCompletions').get();
    final completionDates = <String, DateTime>{};
    for (final doc in completionsSnapshot.docs) {
      final data = doc.data();
      if (data['isCompleted'] == false || data['isAbandoned'] == true) {
        continue;
      }
      final workoutId = data['workoutId']?.toString();
      final date = _dateFrom(data['completedAt']);
      if (workoutId != null && date != null) {
        final existing = completionDates[workoutId];
        if (existing == null || date.isAfter(existing)) {
          completionDates[workoutId] = date;
        }
      }
    }

    int completedCount = 0;

    final weeks = (program['weeks'] as List).map((week) {
      final mappedWeek = Map<String, dynamic>.from(week as Map);
      final days = (mappedWeek['days'] as List).map((day) {
        final mappedDay = Map<String, dynamic>.from(day as Map);
        final workoutId = mappedDay['workoutId']?.toString();
        final isCompleted =
            workoutId != null && completedIds.contains(workoutId);
        if (isCompleted) completedCount++;
        return {
          ...mappedDay,
          'isCompleted': isCompleted,
          'completedAt': workoutId != null
              ? completionDates[workoutId]?.toIso8601String()
              : null,
          'isCurrent': workoutId ==
              _localWorkoutId(
                progress['currentWeek'] ?? 1,
                progress['currentDay'] ?? 1,
              ),
        };
      }).toList();
      final weekCompletedCount =
          days.where((day) => day['isCompleted'] == true).length;
      return {
        ...mappedWeek,
        'days': days,
        'status': '$weekCompletedCount/${days.length} workouts',
        'isCompleted': days.isNotEmpty && weekCompletedCount == days.length,
        'isCurrent': mappedWeek['weekNum'] == (progress['currentWeek'] ?? 1),
        'isLocked': mappedWeek['weekNum'] > (progress['currentWeek'] ?? 1),
      };
    }).toList();

    final totalWorkouts = program['totalWorkouts'] ?? 24;
    return _ok({
      ...program,
      'completedCount': completedCount,
      'totalWorkouts': totalWorkouts,
      'cycle': progress['cycle'] ?? 1,
      'progressPercentage':
          totalWorkouts == 0 ? 0 : (completedCount / totalWorkouts) * 100,
      'weeks': weeks,
    });
  }

  Future<ApiResponse> getWorkoutDetails(String id, {String? level}) async {
    String currentLevel = level ?? 'beginner';
    if (level == null) {
      try {
        final snap = await _userRef.get();
        currentLevel = snap.data()?['strengthLevel'] as String? ?? 'beginner';
      } catch (_) {}
    }
    final workout = await _localPlan.loadWorkout(id, level: currentLevel);
    if (workout == null) {
      return _message('Workout not found', statusCode: 404);
    }
    return _ok(workout);
  }

  String generateSessionId() {
    return _userRef.collection('workoutCompletions').doc().id;
  }

  Future<Map<String, dynamic>?> getActiveWorkoutSession(
      String workoutId) async {
    final snapshot = await _userRef
        .collection('workoutCompletions')
        .where('workoutId', isEqualTo: workoutId)
        .where('isCompleted', isEqualTo: false)
        .get();

    if (snapshot.docs.isNotEmpty) {
      final activeDocs = snapshot.docs
          .map((doc) => {'id': doc.id, ...doc.data()})
          .where((data) => data['isAbandoned'] != true)
          .toList();

      if (activeDocs.isNotEmpty) {
        activeDocs.sort((a, b) {
          final dateA = _dateFrom(a['completedAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final dateB = _dateFrom(b['completedAt']) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          return dateB.compareTo(dateA);
        });
        return activeDocs.first;
      }
    }
    return null;
  }

  Future<void> abandonWorkoutSession(String docId) async {
    await _userRef.collection('workoutCompletions').doc(docId).set({
      'isAbandoned': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<ApiResponse> updateWorkoutSession({
    required String docId,
    required String workoutId,
    required int timeTakenMinutes,
    required int volumeLifted,
    required double completionPercentage,
    required bool isCompleted,
    int? currentExerciseIndex,
    int? currentSetIndex,
    String? weight,
    String? reps,
    String? sessionStartTime,
  }) async {
    final completedAt = DateTime.now();
    await _userRef.collection('workoutCompletions').doc(docId).set({
      'workoutId': workoutId,
      'timeTakenMinutes': timeTakenMinutes,
      'volumeLifted': volumeLifted,
      'completionPercentage': completionPercentage,
      'isCompleted': isCompleted,
      'completedAt': completedAt,
      if (currentExerciseIndex != null)
        'currentExerciseIndex': currentExerciseIndex,
      if (currentSetIndex != null) 'currentSetIndex': currentSetIndex,
      if (weight != null) 'weight': weight,
      if (reps != null) 'reps': reps,
      if (sessionStartTime != null) 'sessionStartTime': sessionStartTime,
    }, SetOptions(merge: true));

    if (isCompleted) {
      String level = 'beginner';
      try {
        final snap = await _userRef.get();
        level = snap.data()?['strengthLevel'] as String? ?? 'beginner';
      } catch (_) {}

      final docIdProgress =
          level == 'advanced' ? 'program_advanced' : 'program';
      final progress = await _programProgress(level: level);
      final completedWorkouts = (progress['completedWorkouts'] as List? ?? [])
          .map((id) => '$id')
          .toSet()
        ..add(workoutId);
      final (nextWeek, nextDay, isCycleComplete) =
          _nextWorkoutPosition(workoutId);

      if (isCycleComplete) {
        final currentCycle = (progress['cycle'] as num?)?.toInt() ?? 1;
        // Loop back to Week 1 Day 1 for Strength Test, bump cycle
        await _userRef.collection('progress').doc(docIdProgress).set({
          'completedWorkouts': <String>[],
          'currentWeek': 1,
          'currentDay': 1,
          'cycle': currentCycle + 1,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } else {
        await _userRef.collection('progress').doc(docIdProgress).set({
          'completedWorkouts': completedWorkouts.toList(),
          'currentWeek': nextWeek,
          'currentDay': nextDay,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      // Recalculate and persist the weekly streak on the user profile
      final allCompletionsSnapshot =
          await _userRef.collection('workoutCompletions').get();
      final allCompletions =
          allCompletionsSnapshot.docs.map((doc) => doc.data()).toList();
      final newStreak = _weeklyStreakCount(allCompletions);
      await _userRef.set({
        'streak': newStreak,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    return _ok({
      'workoutId': workoutId,
      'isCompleted': isCompleted,
      'completedAt': completedAt,
    });
  }

  Future<ApiResponse> logSet(Map<String, dynamic> setData) async {
    final id = setData['logId'] as String?;
    final doc = id == null
        ? _userRef.collection('exerciseLogs').doc()
        : _userRef.collection('exerciseLogs').doc(id);
    await doc.set({...setData, 'loggedAt': FieldValue.serverTimestamp()});
    clearProgressCache();
    return _ok({'id': doc.id, ...setData}, statusCode: 201);
  }

  Future<List<Map<String, dynamic>>> getExerciseLogsForWorkout(
      String workoutId) async {
    try {
      final snapshot = await _userRef
          .collection('exerciseLogs')
          .where('workoutId', isEqualTo: workoutId)
          .get();
      return snapshot.docs.map((doc) {
        final data = doc.data();
        return {
          ...data,
          'loggedAt': _dateFrom(data['loggedAt'])?.toIso8601String(),
        };
      }).toList();
    } catch (e) {
      debugPrint('getExerciseLogsForWorkout error: $e');
      return [];
    }
  }

  /// Returns the most recent logged result for a specific exercise + set number.
  /// Returns null if no previous log found.
  Future<Map<String, dynamic>?> getLastResultForExercise(
      String exerciseName, int setNumber) async {
    try {
      final snapshot = await _userRef
          .collection('exerciseLogs')
          .where('exerciseName', isEqualTo: exerciseName)
          .where('setNumber', isEqualTo: setNumber)
          .get();
      if (snapshot.docs.isEmpty) return null;
      final docs = snapshot.docs.map((doc) => doc.data()).toList();
      docs.sort((a, b) {
        final aDate =
            _dateFrom(a['loggedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bDate =
            _dateFrom(b['loggedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bDate.compareTo(aDate); // Descending (most recent first)
      });
      final data = docs.first;
      return {
        'reps': (data['reps'] as num?)?.toInt() ?? 0,
        'weight': (data['weight'] as num?)?.toDouble() ?? 0.0,
        'loggedAt': _dateFrom(data['loggedAt'])?.toIso8601String(),
      };
    } catch (e) {
      debugPrint('getLastResultForExercise error: $e');
      return null;
    }
  }

  /// Batch fetches last results for multiple exercises (all set numbers combined).
  /// Returns a map of exerciseName -> list of {setNumber, reps, weight}.
  Future<Map<String, List<Map<String, dynamic>>>> getLastResultsForExercises(
      List<String> exerciseNames) async {
    final result = <String, List<Map<String, dynamic>>>{};
    if (exerciseNames.isEmpty) return result;
    try {
      final names = exerciseNames.toSet().toList();
      final docs = <Map<String, dynamic>>[];
      for (var offset = 0; offset < names.length; offset += 10) {
        final snapshot = await _userRef
            .collection('exerciseLogs')
            .where('exerciseName',
                whereIn: names.skip(offset).take(10).toList())
            .get();
        docs.addAll(snapshot.docs.map((doc) => doc.data()));
      }
      docs.sort((a, b) {
        final aDate =
            _dateFrom(a['loggedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bDate =
            _dateFrom(b['loggedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bDate.compareTo(aDate); // Descending (most recent first)
      });

      // Group by exercise name, keeping only the most recent per set number
      final seen = <String, Set<int>>{};
      for (final data in docs) {
        final name = data['exerciseName']?.toString();
        if (name == null) continue;
        final setNum = (data['setNumber'] as num?)?.toInt() ?? 1;
        final weekNumber = _weekNumberFromExerciseLog(data);
        seen[name] ??= {};
        if (seen[name]!.contains(setNum)) {
          final previous =
              result[name]!.firstWhere((s) => s['setNumber'] == setNum);
          final weight = (data['weight'] as num?)?.toDouble() ?? 0.0;
          final reps = (data['reps'] as num?)?.toInt() ?? 0;
          final bestWeight = previous['bestWeight'] as double;
          final bestReps = previous['bestReps'] as int;
          if (beatsPerformance(reps, weight, bestReps, bestWeight)) {
            previous['bestWeight'] = weight;
            previous['bestReps'] = reps;
          }
          _recordWeekResult(previous, weekNumber, reps, weight);
          continue;
        }
        seen[name]!.add(setNum);
        result[name] ??= [];
        final record = <String, dynamic>{
          'setNumber': setNum,
          'bestReps': (data['reps'] as num?)?.toInt() ?? 0,
          'bestWeight': (data['weight'] as num?)?.toDouble() ?? 0.0,
          'reps': (data['reps'] as num?)?.toInt() ?? 0,
          'weight': (data['weight'] as num?)?.toDouble() ?? 0.0,
        };
        _recordWeekResult(
            record,
            weekNumber,
            (data['reps'] as num?)?.toInt() ?? 0,
            (data['weight'] as num?)?.toDouble() ?? 0.0);
        result[name]!.add(record);
      }
    } catch (e) {
      debugPrint('getLastResultsForExercises error: $e');
    }
    return result;
  }

  int? _weekNumberFromExerciseLog(Map<String, dynamic> data) {
    final explicit = (data['weekNumber'] as num?)?.toInt();
    if (explicit != null && explicit > 0) return explicit;
    final workoutId = data['workoutId']?.toString() ?? '';
    final match = RegExp(r'local_(?:(?:beginner|advanced)_)?w(\d+)_d\d+')
        .firstMatch(workoutId);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// Orders exercise results by training week first, then by record time.
  /// This keeps progress anchored to the first workout's set 2 result even
  /// when server timestamps arrive out of order.
  int _compareExerciseLogs(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) {
    final weekA = _weekNumberFromExerciseLog(a);
    final weekB = _weekNumberFromExerciseLog(b);
    if (weekA != null && weekB != null && weekA != weekB) {
      return weekA.compareTo(weekB);
    }

    final dateA = _dateFrom(a['loggedAt']);
    final dateB = _dateFrom(b['loggedAt']);
    if (dateA != null && dateB != null && dateA != dateB) {
      return dateA.compareTo(dateB);
    }

    if (weekA != null && weekB != null && weekA != weekB) {
      return weekA.compareTo(weekB);
    }
    return 0;
  }

  void _recordWeekResult(
      Map<String, dynamic> record, int? weekNumber, int reps, double weight) {
    if (weekNumber == null) return;
    final repsKey = 'week${weekNumber}Reps';
    final weightKey = 'week${weekNumber}Weight';
    final previousReps = (record[repsKey] as num?)?.toInt() ?? 0;
    if (reps > previousReps) {
      record[repsKey] = reps;
      record[weightKey] = weight;
    }
  }

  Future<ApiResponse> getProgressSummary({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _progressSummaryCache != null &&
        _progressCacheTime != null &&
        now.difference(_progressCacheTime!).inMinutes < 5) {
      return _ok(_progressSummaryCache!);
    }

    final profile = await _ensureProfile();
    final completionsSnapshot =
        await _userRef.collection('workoutCompletions').get();
    final exerciseLogsSnapshot =
        await _userRef.collection('exerciseLogs').get();
    final weightHistory = await _weightHistoryData();

    final completions =
        completionsSnapshot.docs.map((doc) => doc.data()).toList();
    final exerciseLogs =
        exerciseLogsSnapshot.docs.map((doc) => doc.data()).toList();
    final activeSessionsForAvg = completions.where((item) {
      final time = (item['timeTakenMinutes'] as num?)?.toInt() ?? 0;
      return item['isAbandoned'] != true && time > 0;
    }).toList();

    final totalWorkoutMinutes =
        completions.where((item) => item['isAbandoned'] != true).fold<int>(
              0,
              (total, item) =>
                  total + ((item['timeTakenMinutes'] as num?)?.toInt() ?? 0),
            );
    final completedThisWeek = completions
        .where((item) {
          final date = _dateFrom(item['completedAt']);
          if (date == null) return false;
          if (item['isCompleted'] == false) return false;
          return DateTime.now().difference(date).inDays < 7;
        })
        .map((item) => item['workoutId'])
        .toSet()
        .length;

    // Completed in current calendar month
    final completedThisMonth = completions
        .where((item) {
          final date = _dateFrom(item['completedAt']);
          if (date == null) return false;
          if (item['isCompleted'] == false) return false;
          final now = DateTime.now();
          return date.year == now.year && date.month == now.month;
        })
        .map((item) => item['workoutId'])
        .toSet()
        .length;

    final avgTime = activeSessionsForAvg.isEmpty
        ? (profile['avgTime'] ?? 0.0)
        : totalWorkoutMinutes / activeSessionsForAvg.length;
    final firstWeight =
        weightHistory.isNotEmpty ? (weightHistory.first['value'] as num) : null;
    final lastWeight =
        weightHistory.isNotEmpty ? (weightHistory.last['value'] as num) : null;
    final weightTrend = firstWeight != null && lastWeight != null
        ? double.parse((lastWeight - firstWeight).toStringAsFixed(1))
        : 0.0;

    // Strength & Set Volume Increase % Calculations
    double totalVolumeKg = 0.0;
    double firstTotalVolume = 0.0;
    double latestTotalVolume = 0.0;
    final Map<String, List<Map<String, dynamic>>> logsByExercise = {};

    for (final log in workingSetHistory(exerciseLogs)) {
      final name = log['exerciseName']?.toString();
      if (name == null || name.isEmpty) continue;
      final w = (log['weight'] as num?)?.toDouble() ?? 0.0;
      final r = (log['reps'] as num?)?.toInt() ?? 0;
      if (performanceMetric(r, w) == null) continue;
      logsByExercise.putIfAbsent(name, () => []).add(log);
      totalVolumeKg += w * r;
    }

    final List<double> strengthIncreases = [];
    logsByExercise.forEach((name, logs) {
      logs.sort(_compareExerciseLogs);
      final first = logs.first;
      final latest = logs.last;

      final fw = (first['weight'] as num?)?.toDouble() ?? 0.0;
      final fr = (first['reps'] as num?)?.toInt() ?? 0;
      final lw = (latest['weight'] as num?)?.toDouble() ?? 0.0;
      final lr = (latest['reps'] as num?)?.toInt() ?? 0;

      final fVol = fw * fr;
      final lVol = lw * lr;
      firstTotalVolume += fVol;
      latestTotalVolume += lVol;

      final increase = performanceIncrease(lr, lw, fr, fw);
      if (increase != null) strengthIncreases.add(increase);
    });

    final double avgStrengthIncrease = strengthIncreases.isNotEmpty
        ? double.parse((strengthIncreases.reduce((a, b) => a + b) /
                strengthIncreases.length)
            .toStringAsFixed(1))
        : 0.0;

    final double volumeIncreasePercent = firstTotalVolume > 0
        ? double.parse(
            (((latestTotalVolume - firstTotalVolume) / firstTotalVolume) * 100)
                .toStringAsFixed(1))
        : 0.0;

    final double weightLostValue = firstWeight != null && lastWeight != null
        ? double.parse(
            (firstWeight - lastWeight).clamp(0.0, 999.0).toStringAsFixed(1))
        : 0.0;

    // Dynamic Mastered Workouts Banner
    final masteredBanner = completions.isEmpty
        ? "Start your first workout today to track your progress!"
        : "You're on the track up, You've completed ${completions.length} ${completions.length == 1 ? 'workout' : 'workouts'} total";

    // Dynamic Strongest Lift Banner
    String strongestLiftBanner = "No weight lifts logged yet this week";
    if (exerciseLogs.isNotEmpty) {
      double maxWeight = 0.0;
      String strongestExercise = '';
      for (final log in workingSetHistory(exerciseLogs)) {
        final w = (log['weight'] as num?)?.toDouble() ?? 0.0;
        if (w > maxWeight) {
          maxWeight = w;
          strongestExercise = log['exerciseName']?.toString() ?? '';
        }
      }
      if (maxWeight > 0 && strongestExercise.isNotEmpty) {
        strongestLiftBanner =
            "Strongest lift: $strongestExercise - ${maxWeight.toStringAsFixed(0)} kg";
      }
    }

    final heartRate = completions.isEmpty ? (profile['heartRate'] ?? 72) : 132;

    final summaryData = {
      'strengthIncreasePercent': avgStrengthIncrease,
      'volumeIncreasePercent': volumeIncreasePercent,
      'totalVolumeKg': double.parse(totalVolumeKg.toStringAsFixed(1)),
      'weightLost': weightLostValue,
      'weightTrend': weightTrend,
      'completionRate': completions.isEmpty
          ? (profile['completionRate'] ?? 0)
          : ((completedThisWeek / 6) * 100).clamp(0, 100).round(),
      'completedThisWeek': completedThisWeek,
      'totalThisWeek': 6,
      'completedThisMonth': completedThisMonth,
      'masteredBanner': masteredBanner,
      'strongestLiftBanner': strongestLiftBanner,
      'weeklyWorkouts': _weeklyWorkoutData(completions),
      'strengthLevels': _strengthLevelData(exerciseLogs),
      'totalWorkoutMinutes': totalWorkoutMinutes == 0
          ? (profile['totalWorkoutMinutes'] ?? 0)
          : totalWorkoutMinutes,
      'workoutIncreasePercent': completedThisWeek,
      'avgTime': double.parse((avgTime as num).toStringAsFixed(1)),
      'totalCalories': totalWorkoutMinutes == 0
          ? (profile['totalCalories'] ?? 0)
          : totalWorkoutMinutes * 7,
      'proteinPercentage': profile['proteinPercentage'] ?? 12,
      'heartRate': heartRate,
    };

    _progressSummaryCache = summaryData;
    _progressCacheTime = DateTime.now();
    return _ok(summaryData);
  }

  Future<ApiResponse> logWeight(double weight, String date) async {
    await _userRef.collection('weightLogs').add({
      'weight': weight,
      'date': date,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await updateProfile({'weight': weight});
    clearProgressCache();
    return _ok({'weight': weight, 'date': date}, statusCode: 201);
  }

  /// Records the weight entered during the first morning nutrition check-in.
  /// The first valid morning value becomes the immutable comparison baseline;
  /// later values are compared against it and the user's current weight is
  /// updated for the rest of the app.
  Future<ApiResponse> recordMorningWeight(double weight) async {
    if (!weight.isFinite || weight <= 0) {
      return _message('Enter a valid weight.', statusCode: 400);
    }

    final profile = await _ensureProfile();
    final existingBaseline = (profile['firstDayWeight'] as num?)?.toDouble() ??
        (profile['startWeight'] as num?)?.toDouble();
    final baseline = existingBaseline != null && existingBaseline > 0
        ? existingBaseline
        : weight;
    final now = DateTime.now();

    await _userRef.set({
      'weight': weight,
      'currentWeight': weight,
      'firstDayWeight': baseline,
      'startWeight': baseline,
      'lastMorningWeight': weight,
      'lastMorningWeightAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _userRef.collection('weightLogs').add({
      'weight': weight,
      'source': 'morning_check_in',
      'date': now.toIso8601String(),
      'createdAt': FieldValue.serverTimestamp(),
    });

    final lost = (baseline - weight).clamp(0.0, double.infinity).toDouble();
    final percentage = baseline > 0 ? lost / baseline * 100 : 0.0;
    return _ok({
      'currentWeight': weight,
      'firstDayWeight': baseline,
      'weightLost': lost,
      'percentDecrease': percentage,
      'isBaseline': existingBaseline == null || existingBaseline <= 0,
    }, statusCode: 201);
  }

  Future<ApiResponse> getWeightHistory({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _weightHistoryCache != null &&
        _progressCacheTime != null &&
        now.difference(_progressCacheTime!).inMinutes < 5) {
      return _ok(_weightHistoryCache!);
    }
    final data = await _weightHistoryData();
    _weightHistoryCache = data;
    return _ok(data);
  }

  Future<ApiResponse> getPersonalBests({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _personalBestsCache != null &&
        _progressCacheTime != null &&
        now.difference(_progressCacheTime!).inMinutes < 5) {
      return _ok(_personalBestsCache!);
    }
    final logsSnapshot = await _userRef.collection('exerciseLogs').get();
    final bestByExercise = <String, Map<String, dynamic>>{};
    final firstByExercise = <String, Map<String, dynamic>>{};
    final latestByExercise = <String, Map<String, dynamic>>{};

    // Sort by training week (then timestamp) so the first entry is the true
    // first exercise baseline, even if server timestamps arrive out of order.
    final allLogs = logsSnapshot.docs.map((d) => d.data()).toList()
      ..sort(_compareExerciseLogs);

    for (final data in workingSetHistory(allLogs)) {
      final exerciseName = data['exerciseName']?.toString();
      if (exerciseName == null || exerciseName.isEmpty) continue;
      final weight = (data['weight'] as num?)?.toDouble() ?? 0.0;
      final reps = (data['reps'] as num?)?.toInt() ?? 0;
      if (performanceMetric(reps, weight) == null) continue;
      final loggedAt = _dateFrom(data['loggedAt']) ?? DateTime.now();

      // Track the first ever log
      if (!firstByExercise.containsKey(exerciseName)) {
        firstByExercise[exerciseName] = {
          'weight': weight,
          'reps': reps,
        };
      }
      latestByExercise[exerciseName] = {
        'weight': weight,
        'reps': reps,
      };

      final current = bestByExercise[exerciseName];
      bool isBetter = false;

      if (current == null) {
        isBetter = true;
      } else {
        final currentWeight = (current['rawWeight'] as num?)?.toDouble() ?? 0.0;
        final currentReps = (current['rawReps'] as num?)?.toInt() ?? 0;

        isBetter = beatsPerformance(reps, weight, currentReps, currentWeight);
      }

      if (isBetter) {
        String displayValue;
        if (weight > 0) {
          final weightStr = weight.truncateToDouble() == weight
              ? weight.toInt().toString()
              : weight.toStringAsFixed(1);
          displayValue = "$weightStr kg";
        } else {
          displayValue =
              "$reps ${exerciseName.toLowerCase().contains('plank') ? 'seconds' : 'reps'}";
        }

        bestByExercise[exerciseName] = {
          'exercise': exerciseName,
          'value': displayValue,
          'rawWeight': weight,
          'rawReps': reps,
          'date': _displayDate(loggedAt),
          'rating': weight > 0 ? 5 : 4,
        };
      }
    }

    // Merge first entry data for increase % calculation
    final bests = bestByExercise.entries.map((e) {
      final first = firstByExercise[e.key];
      final latest = latestByExercise[e.key];
      return {
        ...e.value,
        'firstWeight': first?['weight'] ?? 0.0,
        'firstReps': first?['reps'] ?? 0,
        'latestWeight': latest?['weight'] ?? e.value['rawWeight'],
        'latestReps': latest?['reps'] ?? e.value['rawReps'],
        // Strength increase is first valid set 2 -> latest set 2. The
        // personal-best record remains available in rawWeight/rawReps.
        'increasePercent': performanceIncrease(
            latest?['reps'] as num? ?? e.value['rawReps'] as num,
            latest?['weight'] as num? ?? e.value['rawWeight'] as num,
            first?['reps'] as num? ?? 0,
            first?['weight'] as num? ?? 0),
      };
    }).toList();

    _personalBestsCache = bests;
    return _ok(bests);
  }

  Future<ApiResponse> getStrengthLevels() async {
    final explicitSnapshot = await _userRef.collection('strengthLevels').get();
    if (explicitSnapshot.docs.isNotEmpty) {
      return _ok(explicitSnapshot.docs
          .map((doc) => {'id': doc.id, ...doc.data()})
          .toList());
    }
    final logsSnapshot = await _userRef.collection('exerciseLogs').get();
    return _ok(_strengthLevelData(
        logsSnapshot.docs.map((doc) => doc.data()).toList()));
  }

  // ─────────────────────────────────────────────────────────────────────────
  // NOTIFICATIONS
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> saveNotification({
    required String title,
    required String body,
    required String type,
  }) async {
    try {
      await _userRef.collection('notifications').add({
        'title': title,
        'body': body,
        'type': type,
        'isRead': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error saving notification to Firebase: $e');
    }
  }

  Stream<QuerySnapshot> getNotificationsStream() {
    return _userRef
        .collection('notifications')
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  Future<void> deleteNotification(String id) async {
    try {
      await _userRef.collection('notifications').doc(id).delete();
    } catch (e) {
      debugPrint('Error deleting notification: $e');
    }
  }

  Future<void> markNotificationsAsRead() async {
    try {
      final snapshot = await _userRef
          .collection('notifications')
          .where('isRead', isEqualTo: false)
          .get();

      final batch = _db.batch();
      for (final doc in snapshot.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error marking notifications as read: $e');
    }
  }

  Future<ApiResponse> getSubscriptionStatus() async {
    final profile = await _ensureProfile();
    final isVerified =
        (profile['verificationStatus'] as String?)?.toLowerCase().trim() ==
            'verified';
    await EntitlementService().refreshStatus();
    final isSubscribed = EntitlementService().hasProAccess;
    final priceId = profile['selectedPriceId'] as String?;
    return _ok({
      'status': isSubscribed ? 'active' : 'inactive',
      'isActive': isSubscribed,
      'isVerified': isVerified,
      'verificationStatus': profile['verificationStatus'] ?? 'none',
      'priceId': isSubscribed ? priceId : null,
    });
  }

  Future<ApiResponse> checkout(String priceId) async {
    return _message(
      'Subscriptions are not available until store billing is configured.',
      statusCode: 503,
    );
  }

  Future<ApiResponse> getPortalSession() async {
    return _ok({'status': 'active'});
  }

  Future<Map<String, dynamic>> _programProgress(
      {String level = 'beginner'}) async {
    final docId = level == 'advanced' ? 'program_advanced' : 'program';
    final snapshot = await _userRef.collection('progress').doc(docId).get();
    if (snapshot.exists) {
      return snapshot.data()!;
    }

    final initial = {
      'currentWeek': 1,
      'currentDay': 1,
      'cycle': 1,
      'completedWorkouts': <String>[],
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await _userRef.collection('progress').doc(docId).set(initial);
    return {
      'currentWeek': 1,
      'currentDay': 1,
      'cycle': 1,
      'completedWorkouts': <String>[],
    };
  }

  /// Current workout week used by features that share the four-week free
  /// access window, such as Nutrition Meal Ideas.
  Future<int> getCurrentWorkoutWeek() async {
    String level = 'beginner';
    try {
      final profile = await _userRef.get();
      level = profile.data()?['strengthLevel'] as String? ?? 'beginner';
    } catch (_) {}
    final progress = await _programProgress(level: level);
    final currentWeek = (progress['currentWeek'] as num?)?.toInt() ?? 1;
    return currentWeek.clamp(1, 8).toInt();
  }

  Future<List<Map<String, dynamic>>> _weightHistoryData() async {
    final snapshot = await _userRef.collection('weightLogs').get();
    final rows = snapshot.docs
        .map((doc) {
          final data = doc.data();
          final date = _dateFrom(data['createdAt']) ??
              _dateFrom(data['date']) ??
              DateTime.now();
          return {
            'id': doc.id,
            'day': _dayLabel(date),
            'value': (data['weight'] as num?)?.toDouble() ?? 0,
            'date': date.toIso8601String(),
          };
        })
        .where((item) => (item['value'] as num) > 0)
        .toList()
      ..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));

    if (rows.isNotEmpty) return rows.take(6).toList();

    final profile = await _ensureProfile();
    final weight = (profile['weight'] as num?)?.toDouble() ??
        (profile['currentWeight'] as num?)?.toDouble() ??
        0.0;
    if (weight <= 0) return [];
    final date = DateTime.now();
    return [
      {
        'day': _dayLabel(date),
        'value': weight,
        'date': date.toIso8601String(),
      }
    ];
  }

  List<Map<String, dynamic>> _weeklyWorkoutData(
      List<Map<String, dynamic>> completions) {
    return List.generate(6, (index) {
      final date = DateTime.now().subtract(Duration(days: 5 - index));
      final dayCompletions = completions.where((item) {
        final completedAt = _dateFrom(item['completedAt']);
        return completedAt != null &&
            completedAt.year == date.year &&
            completedAt.month == date.month &&
            completedAt.day == date.day;
      });

      double maxPercent = 0.0;
      for (final item in dayCompletions) {
        final pct = (item['completionPercentage'] as num?)?.toDouble() ??
            ((item['isCompleted'] == true) ? 1.0 : 0.0);
        if (pct > maxPercent) {
          maxPercent = pct;
        }
      }

      return {
        'day': _dayLabel(date),
        'value': maxPercent * 24.0,
        'done': maxPercent > 0,
      };
    });
  }

  List<Map<String, dynamic>> _strengthLevelData(
      List<Map<String, dynamic>> logs) {
    if (logs.isEmpty) {
      // No data at all — return 6 zero bars
      return List.generate(6, (index) {
        final date = DateTime.now().subtract(Duration(days: 5 - index));
        return {'day': _dayLabel(date), 'value': 0.0, 'done': false};
      });
    }

    return List.generate(6, (index) {
      final date = DateTime.now().subtract(Duration(days: 5 - index));
      double volume = 0;
      for (final item in logs) {
        if ((item['setNumber'] as num?)?.toInt() != 2) continue;
        final loggedAt = _dateFrom(item['loggedAt']);
        if (loggedAt == null ||
            loggedAt.year != date.year ||
            loggedAt.month != date.month ||
            loggedAt.day != date.day) {
          continue;
        }
        final weight = (item['weight'] as num?)?.toDouble() ?? 0;
        final reps = (item['reps'] as num?)?.toDouble() ?? 0;
        volume += weight * reps;
      }
      return {
        'day': _dayLabel(date),
        'value': volume.clamp(0, 100), // 0 if no exercises logged that day
        'done': volume > 0,
      };
    });
  }

  DateTime? _dateFrom(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _dayLabel(DateTime date) {
    const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return labels[date.weekday - 1];
  }

  String _displayDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  (int, int, bool) _nextWorkoutPosition(String workoutId) {
    final match = RegExp(r'^local_(?:(beginner|advanced)_)?w(\d+)_d(\d+)$')
        .firstMatch(workoutId);
    final week = int.tryParse(match?.group(2) ?? '') ?? 1;
    final day = int.tryParse(match?.group(3) ?? '') ?? 1;
    if (day < 3) return (week, day + 1, false);
    if (week < 8) return (week + 1, 1, false);
    // Finished Week 8 Day 3 -> Loop back to Week 1 Day 1 for Strength Test
    return (1, 1, true);
  }

  String _localWorkoutId(int week, int day) => 'local_w${week}_d$day';

  // ── Strength Level ───────────────────────────────────────────────────────────
  Future<ApiResponse> getStrengthLevel() async {
    try {
      final snap = await _userRef.get();
      final level = snap.data()?['strengthLevel'] as String? ?? 'beginner';
      return _ok({'strengthLevel': level});
    } catch (e) {
      return _message('Error fetching strength level: $e', statusCode: 500);
    }
  }

  Future<ApiResponse> setStrengthLevel(String level) async {
    try {
      await _userRef.set(
          {'strengthLevel': level, 'updatedAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true));
      return _message('Strength level updated');
    } catch (e) {
      return _message('Error updating strength level: $e', statusCode: 500);
    }
  }

  // ── Image Upload Helper (Firebase Storage with Base64 Fallback) ────────────
  Future<String> uploadImageFile({
    required String path,
    dynamic fileOrBytes,
    String? base64Data,
  }) async {
    // 1. Try Firebase Storage with 4-second timeout
    try {
      final storageRef = FirebaseStorage.instance.ref().child(path);
      final metadata = SettableMetadata(
        contentType: 'image/jpeg',
      );

      UploadTask uploadTask;
      if (fileOrBytes is File) {
        uploadTask = storageRef.putFile(fileOrBytes, metadata);
      } else if (fileOrBytes is Uint8List) {
        uploadTask = storageRef.putData(fileOrBytes, metadata);
      } else if (base64Data != null && base64Data.isNotEmpty) {
        String cleanBase64 = base64Data;
        if (cleanBase64.contains(',')) {
          cleanBase64 = cleanBase64.split(',').last;
        }
        final bytes = base64Decode(cleanBase64);
        uploadTask = storageRef.putData(bytes, metadata);
      } else {
        return '';
      }

      final snapshot = await uploadTask.timeout(const Duration(seconds: 4));
      final downloadUrl = await snapshot.ref
          .getDownloadURL()
          .timeout(const Duration(seconds: 3));
      if (downloadUrl.isNotEmpty) {
        debugPrint('Firebase Storage upload success: $downloadUrl');
        return downloadUrl;
      }
    } catch (storageError) {
      debugPrint('FirebaseStorage upload note: $storageError');
    }

    // 2. Fast Fallback: optimized data URI safely saved directly in Firestore
    try {
      if (base64Data != null && base64Data.isNotEmpty) {
        return base64Data.startsWith('data:')
            ? base64Data
            : 'data:image/jpeg;base64,$base64Data';
      } else if (fileOrBytes is File) {
        final bytes = await fileOrBytes.readAsBytes();
        return 'data:image/jpeg;base64,${base64Encode(bytes)}';
      } else if (fileOrBytes is Uint8List) {
        return 'data:image/jpeg;base64,${base64Encode(fileOrBytes)}';
      }
    } catch (e) {
      debugPrint('Fallback base64 encoding error: $e');
    }
    return '';
  }

  // ── Before / After Photos ─────────────────────────────────────────────────
  Future<ApiResponse> uploadBeforePhoto(dynamic photo) async {
    try {
      final user = _currentUser;
      String url = '';
      if (photo is String && photo.startsWith('http')) {
        url = photo;
      } else if (photo is File) {
        url = await uploadImageFile(
          path: 'users/${user.uid}/before_photo.jpg',
          fileOrBytes: photo,
        );
      } else if (photo is Uint8List) {
        url = await uploadImageFile(
          path: 'users/${user.uid}/before_photo.jpg',
          fileOrBytes: photo,
        );
      } else if (photo is String) {
        url = await uploadImageFile(
          path: 'users/${user.uid}/before_photo.jpg',
          base64Data: photo,
        );
      }

      await _userRef.set({
        'beforePhotoUrl': url,
        'beforePhotoUploadedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 5));
      return _message('Before photo saved');
    } catch (e) {
      return _message('Error saving before photo: $e', statusCode: 500);
    }
  }

  Future<ApiResponse> uploadAfterPhoto(dynamic photo) async {
    try {
      final user = _currentUser;
      String url = '';
      if (photo is String && photo.startsWith('http')) {
        url = photo;
      } else if (photo is File) {
        url = await uploadImageFile(
          path: 'users/${user.uid}/after_photo.jpg',
          fileOrBytes: photo,
        );
      } else if (photo is Uint8List) {
        url = await uploadImageFile(
          path: 'users/${user.uid}/after_photo.jpg',
          fileOrBytes: photo,
        );
      } else if (photo is String) {
        url = await uploadImageFile(
          path: 'users/${user.uid}/after_photo.jpg',
          base64Data: photo,
        );
      }

      await _userRef.set({
        'afterPhotoUrl': url,
        'afterPhotoUploadedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).timeout(const Duration(seconds: 5));
      return _message('After photo saved');
    } catch (e) {
      return _message('Error saving after photo: $e', statusCode: 500);
    }
  }

  Future<ApiResponse> getTransformationPhotos(
      {bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _transformationPhotosCache != null &&
        _progressCacheTime != null &&
        now.difference(_progressCacheTime!).inMinutes < 5) {
      return _ok(_transformationPhotosCache!);
    }
    try {
      final snap = await _userRef.get();
      final data = snap.data() ?? {};
      final res = {
        'beforePhotoUrl': data['beforePhotoUrl'],
        'afterPhotoUrl': data['afterPhotoUrl'],
        'beforePhotoUploadedAt': data['beforePhotoUploadedAt'],
        'afterPhotoUploadedAt': data['afterPhotoUploadedAt'],
      };
      _transformationPhotosCache = res;
      return _ok(res);
    } catch (e) {
      return _message('Error fetching photos: $e', statusCode: 500);
    }
  }

  Future<ApiResponse> submitCompetitionEntry({
    required String beforePhotoUrl,
    required String afterPhotoUrl,
    required double strengthIncreasePercent,
    required double volumeIncreasePercent,
    required double weightLost,
    required String gender,
  }) async {
    try {
      final user = _currentUser;
      final profile = await _ensureProfile();
      final userName =
          profile['name'] ?? profile['fullName'] ?? 'Best-U Challenger';

      final entryData = {
        'userId': user.uid,
        'userName': userName,
        'userEmail': user.email ?? '',
        'gender': gender,
        'beforePhotoUrl': beforePhotoUrl,
        'afterPhotoUrl': afterPhotoUrl,
        'strengthIncreasePercent': strengthIncreasePercent,
        'volumeIncreasePercent': volumeIncreasePercent,
        'weightLost': weightLost,
        'status': 'pending_approval',
        'submittedAt': FieldValue.serverTimestamp(),
        'targetFacebookPage': 'https://www.facebook.com/bestuinfo',
      };

      await _db
          .collection('competitionEntries')
          .doc(user.uid)
          .set(entryData, SetOptions(merge: true));
      await _userRef.set({
        'competitionEntrySubmitted': true,
        'competitionStatus': 'pending_approval',
        'competitionSubmittedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return _message(
          '8-Week Challenge results submitted for Facebook review! 🏆');
    } catch (e) {
      return _message('Failed to submit competition entry: $e',
          statusCode: 500);
    }
  }

  // ── Verification Request ─────────────────────────────────────────────────
  Future<ApiResponse> submitVerificationRequest({
    required String type,
    required String idNumber,
    dynamic idPhoto,
    String? idPhotoUrl,
  }) async {
    try {
      final user = _currentUser;
      String? finalPhotoUrl = idPhotoUrl;

      if (idPhoto != null) {
        finalPhotoUrl = await uploadImageFile(
          path:
              'users/${user.uid}/verification_id_${DateTime.now().millisecondsSinceEpoch}.jpg',
          fileOrBytes: idPhoto is File || idPhoto is Uint8List ? idPhoto : null,
          base64Data: idPhoto is String ? idPhoto : null,
        );
      }

      final requestData = {
        'type': type,
        'idNumber': idNumber,
        'idPhotoUrl': finalPhotoUrl,
        'submittedAt': FieldValue.serverTimestamp(),
        'reviewedAt': null,
        'reviewNote': null,
      };
      await _userRef
          .collection('verificationRequest')
          .doc('current')
          .set(requestData);
      await _userRef.set({
        'verificationStatus': 'pending',
        'verificationType': type,
        'idNumber': idNumber,
        'idPhotoUrl': finalPhotoUrl,
        'verificationSubmittedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      debugPrint('Verification request submitted for ${user.uid}');
      return _message('Verification request submitted');
    } catch (e) {
      return _message('Error submitting verification: $e', statusCode: 500);
    }
  }

  Future<ApiResponse> getVerificationStatus() async {
    try {
      final snap = await _userRef.get();
      final status = snap.data()?['verificationStatus'] as String? ?? 'none';
      return _ok({'verificationStatus': status});
    } catch (e) {
      return _message('Error fetching verification status: $e',
          statusCode: 500);
    }
  }

  Future<void> deleteUserAccountAndData() async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('No user found to delete.');

    final userRef = _db.collection('users').doc(user.uid);

    // List of standard subcollections to delete
    final subcollections = [
      'progress',
      'workoutCompletions',
      'weightLogs',
      'exerciseLogs',
      'strengthLevels',
      'notifications',
      'verificationRequest'
    ];

    try {
      // 1. Delete all documents in known subcollections
      for (final collectionName in subcollections) {
        final snapshot = await userRef.collection(collectionName).get();
        for (final doc in snapshot.docs) {
          await doc.reference.delete();
        }
      }

      // 1.5 Delete nutrition collections
      final nutritionMetaRef = userRef.collection('nutrition').doc('meta');
      for (final sub in ['sessions', 'meals']) {
        final snapshot = await nutritionMetaRef.collection(sub).get();
        for (final doc in snapshot.docs) {
          await doc.reference.delete();
        }
      }
      await nutritionMetaRef.delete();

      // 2. Delete the user document itself
      await userRef.delete();

      // 3. Delete from Firebase Auth
      await user.delete();
    } catch (e) {
      if (e is FirebaseAuthException) {
        rethrow;
      }
      throw Exception('Failed to delete account data: $e');
    }
  }
}
