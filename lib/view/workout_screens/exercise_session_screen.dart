import 'package:best_u/services/exercise_performance.dart';
import 'dart:async';
import 'dart:convert';

import 'package:best_u/constant/app_theme_color.dart';
import 'package:best_u/services/api_service.dart';
import 'package:best_u/services/workout_goal.dart';
import 'package:best_u/services/local_workout_plan_service.dart';
import 'package:best_u/view/widgets/app_bounce_animation.dart';
import 'package:best_u/view/workout_screens/achievement_screen.dart';
import 'package:best_u/view/workout_screens/workout_complete_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_animate/flutter_animate.dart';

class ExerciseSessionScreen extends StatefulWidget {
  final List<dynamic> exercises;
  final String workoutId;
  final int? weekNumber;
  final int? resumeExerciseIndex;
  final int? resumeSetIndex;
  const ExerciseSessionScreen({
    super.key,
    required this.exercises,
    required this.workoutId,
    this.weekNumber,
    this.resumeExerciseIndex,
    this.resumeSetIndex,
  });

  static const String _sessionPrefKey = 'workout_session_';

  static Future<Map<String, dynamic>?> getSavedSession(String workoutId) async {
    try {
      final apiService = ApiService();
      final active = await apiService.getActiveWorkoutSession(workoutId);
      if (active != null) return active;

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_sessionPrefKey$workoutId');
      if (raw == null) return null;
      return Map<String, dynamic>.from(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  State<ExerciseSessionScreen> createState() => _ExerciseSessionScreenState();
}

class _ExerciseSessionScreenState extends State<ExerciseSessionScreen>
    with TickerProviderStateMixin {
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _repsController = TextEditingController();

  late DateTime _sessionStartTime;
  final Map<String, double> _loggedSetsVolume = {};
  final Map<String, Map<String, num>> _loggedSetsDetails = {};
  String? _sessionDocId;
  int _currentExerciseIndex = 0;
  int _currentSetIndex = 0;
  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;
  Timer? _videoHoldTimer;
  bool _isVideoHolding = false;
  bool _videoHoldTriggered = false;
  int _videoHoldRemainingSeconds = 0;

  // Last results fetched from Firestore (exerciseName -> list of {setNumber, reps, weight})
  Map<String, List<Map<String, dynamic>>> _lastResults = {};
  bool _lastResultsLoaded = false;
  bool _isLoggingSet = false;

  // Exercise descriptions from book
  Map<String, String> _exerciseDescriptions = {};

  // Session improvements tracking for WorkoutCompleteScreen
  final Map<String, String> _sessionImprovements = {};
  int _personalBestsCount = 0;
  Map<String, String>? _pendingAchievement;

  static const String _sessionPrefKey = ExerciseSessionScreen._sessionPrefKey;

  @override
  void initState() {
    super.initState();
    _sessionStartTime = DateTime.now();
    _sessionDocId = ApiService().generateSessionId();
    _loadSessionStartTimeAndVolume();
    // Restore saved position if resuming
    if (widget.resumeExerciseIndex != null) {
      _currentExerciseIndex = widget.resumeExerciseIndex!;
    }
    if (widget.resumeSetIndex != null) {
      _currentSetIndex = widget.resumeSetIndex!;
    }

    _initializeVideo();
    _loadLastResults();
    _loadExerciseDescriptions();
  }

  @override
  void dispose() {
    _videoHoldTimer?.cancel();
    _weightController.dispose();
    _repsController.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  // ─── Exercise Descriptions Loading ─────────────────────────────────────────

  Future<void> _loadExerciseDescriptions() async {
    try {
      final raw =
          await rootBundle.loadString('assets/data/exercise_descriptions.json');
      final Map<String, dynamic> data = jsonDecode(raw);
      if (mounted) {
        setState(() {
          _exerciseDescriptions = data.map((k, v) => MapEntry(k, v.toString()));
        });
      }
    } catch (e) {
      debugPrint('Error loading exercise descriptions: $e');
    }
  }

  void _showDescriptionSheet(String exerciseName) {
    String? description = _exerciseDescriptions[exerciseName];
    if (description == null) {
      final normalized = exerciseName.trim().toLowerCase();
      for (final entry in _exerciseDescriptions.entries) {
        if (entry.key.trim().toLowerCase() == normalized) {
          description = entry.value;
          break;
        }
      }
    }
    description ??= _exerciseDescriptions.entries
        .firstWhere(
          (entry) =>
              entry.key.toLowerCase().contains(exerciseName.toLowerCase()) ||
              exerciseName.toLowerCase().contains(entry.key.toLowerCase()),
          orElse: () => const MapEntry('', ''),
        )
        .value;
    if (description.isEmpty) description = null;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
        decoration: const BoxDecoration(
          color: Color(0xFF161616),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Title
            Row(
              children: [
                const Icon(Icons.menu_book_rounded,
                    color: AppColors.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    exerciseName,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      color: AppColors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'From the Best-U Book',
              style: TextStyle(
                fontFamily: 'Outfit',
                color: AppColors.primary.withValues(alpha: 0.7),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            const Divider(color: Color(0xFF2A2A2A), height: 1),
            const SizedBox(height: 16),
            // Description text
            Text(
              description ?? 'No description available for this exercise yet.',
              style: TextStyle(
                fontFamily: 'Outfit',
                color: description != null
                    ? AppColors.white.withValues(alpha: 0.85)
                    : AppColors.white.withValues(alpha: 0.4),
                fontSize: 15,
                height: 1.65,
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ─── Last Results Loading ───────────────────────────────────────────────────

  Future<void> _loadLastResults() async {
    final names = widget.exercises
        .whereType<Map>()
        .map((e) => e['name']?.toString() ?? '')
        .where((n) => n.isNotEmpty)
        .toList();

    final apiService = ApiService();
    try {
      final results = await apiService.getLastResultsForExercises(names);
      if (mounted) {
        setState(() {
          _lastResults = results;
          _lastResultsLoaded = true;
        });
      }
    } catch (e) {
      debugPrint('Error loading last results: $e');
      if (mounted) setState(() => _lastResultsLoaded = true);
    }
  }

  Map<String, dynamic>? _lastResultForCurrentSet() {
    final exercise = widget.exercises[_currentExerciseIndex];
    if (exercise is! Map) return null;
    final name = exercise['name']?.toString() ?? '';
    final sets = _lastResults[name] ?? [];
    final setNum =
        _currentSetDetails(Map<String, dynamic>.from(exercise))['set']
                as int? ??
            _currentSetIndex + 1;
    try {
      return sets.firstWhere((s) => s['setNumber'] == setNum);
    } catch (_) {
      return null;
    }
  }

  /// Calculate the next goal using the current workout week and the user's
  /// latest entered result.
  Map<String, dynamic> _goalForCurrentSet() {
    final last = _lastResultForCurrentSet();
    final exercise = widget.exercises[_currentExerciseIndex];
    final exerciseMap = exercise is Map
        ? Map<String, dynamic>.from(exercise)
        : <String, dynamic>{};
    final currentSet = _currentSetDetails(exerciseMap);
    return workoutGoal(
      currentSet: currentSet,
      last: last,
      isTimed: _isTimedExercise(exerciseMap),
      weekNumber: widget.weekNumber,
    );
  }

  String _lastResultDisplayText() {
    final last = _lastResultForCurrentSet();
    if (last == null) return '--';
    final reps = last['reps'] as int? ?? 0;
    final weight = last['weight'] as double? ?? 0.0;
    if (weight > 0) {
      final wStr = weight == weight.roundToDouble()
          ? weight.round().toString()
          : weight.toStringAsFixed(1);
      return '$reps x ${wStr}kg';
    }
    final exercise = Map<String, dynamic>.from(
        widget.exercises[_currentExerciseIndex] as Map);
    return reps > 0
        ? '$reps ${_isTimedExercise(exercise) ? 'seconds' : 'reps'}'
        : '--';
  }

  // ─── Session Save / Resume ──────────────────────────────────────────────────

  String get _sessionKey => '$_sessionPrefKey${widget.workoutId}';

  Future<void> _saveSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = jsonEncode({
        'exerciseIndex': _currentExerciseIndex,
        'setIndex': _currentSetIndex,
        'weight': _weightController.text,
        'reps': _repsController.text,
        'startTime': _sessionStartTime.toIso8601String(),
        'sessionDocId': _sessionDocId,
      });
      await prefs.setString(_sessionKey, data);
    } catch (e) {
      debugPrint('Error saving session: $e');
    }
  }

  Future<void> _clearSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionKey);
    } catch (e) {
      debugPrint('Error clearing session: $e');
    }
  }

  DateTime? _dateFrom(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  Future<void> _loadSessionStartTimeAndVolume() async {
    // If resuming, try to load original session start time and previous set logs
    if (widget.resumeExerciseIndex != null) {
      final saved =
          await ExerciseSessionScreen.getSavedSession(widget.workoutId);
      if (saved != null) {
        final startStr = saved['sessionStartTime'] ?? saved['startTime'];
        if (startStr != null) {
          final parsed = DateTime.tryParse(startStr.toString());
          if (parsed != null) {
            setState(() {
              _sessionStartTime = parsed;
            });
          }
        }
        final docId = saved['id'] ?? saved['sessionDocId'];
        if (docId != null) {
          _sessionDocId = docId.toString();
        }

        final exIndex = saved['currentExerciseIndex'] ?? saved['exerciseIndex'];
        final setIndex = saved['currentSetIndex'] ?? saved['setIndex'];
        final weightVal = saved['weight'];
        final repsVal = saved['reps'];

        setState(() {
          if (exIndex != null) _currentExerciseIndex = (exIndex as num).toInt();
          if (setIndex != null) _currentSetIndex = (setIndex as num).toInt();
          if (weightVal != null) _weightController.text = weightVal.toString();
          if (repsVal != null) _repsController.text = repsVal.toString();
        });
      }

      // Load previous logged sets for this workout from Firestore to compute initial volume
      try {
        final apiService = ApiService();
        final logs =
            await apiService.getExerciseLogsForWorkout(widget.workoutId);
        final twelveHoursAgo =
            DateTime.now().subtract(const Duration(hours: 12));
        for (final log in logs) {
          final date = _dateFrom(log['loggedAt']);
          if (date != null && date.isAfter(twelveHoursAgo)) {
            final exerciseName = log['exerciseName']?.toString() ?? '';
            final setNum = (log['setNumber'] as num?)?.toInt() ?? 0;
            final weight = (log['weight'] as num?)?.toDouble() ?? 0.0;
            final reps = (log['reps'] as num?)?.toInt() ?? 0;
            final setKey = '$exerciseName-$setNum';
            _loggedSetsVolume[setKey] = weight * reps;
          }
        }
      } catch (e) {
        debugPrint("Error restoring session volume: $e");
      }
    }
  }

  int get _totalSetsCount {
    int count = 0;
    for (final ex in widget.exercises) {
      if (ex is Map) {
        final sets = ex['sets'];
        if (sets is num) {
          count += sets.toInt();
        }
      }
    }
    return count > 0 ? count : 1;
  }

  Future<void> _updateSessionProgress({required bool isCompleted}) async {
    if (_sessionDocId == null) return;
    try {
      final apiService = ApiService();
      final durationMinutes =
          DateTime.now().difference(_sessionStartTime).inMinutes.clamp(1, 999);
      final totalVolume = _loggedSetsVolume.values
          .fold<double>(0.0, (sum, val) => sum + val)
          .round();
      final double completionPercentage =
          _loggedSetsVolume.length / _totalSetsCount;

      await apiService.updateWorkoutSession(
        docId: _sessionDocId!,
        workoutId: widget.workoutId,
        timeTakenMinutes: durationMinutes,
        volumeLifted: totalVolume,
        completionPercentage: completionPercentage,
        isCompleted: isCompleted,
        currentExerciseIndex: _currentExerciseIndex,
        currentSetIndex: _currentSetIndex,
        weight: _weightController.text,
        reps: _repsController.text,
        sessionStartTime: _sessionStartTime.toIso8601String(),
      );
    } catch (e) {
      debugPrint("Error updating session progress: $e");
    }
  }

  // ─── Video ──────────────────────────────────────────────────────────────────

  void _initializeVideo() {
    _videoHoldTimer?.cancel();
    _videoHoldTimer = null;
    _isVideoHolding = false;
    _videoHoldTriggered = false;
    _videoHoldRemainingSeconds = 0;
    _videoController?.dispose();
    _videoController = null;
    setState(() {
      _isVideoInitialized = false;
    });

    final exercise = _exerciseWithLocalVideo(
      widget.exercises[_currentExerciseIndex],
    );
    widget.exercises[_currentExerciseIndex] = exercise;
    final videoUrl = exercise['videoUrl']?.toString();

    try {
      if (videoUrl == null ||
          videoUrl.isEmpty ||
          (!videoUrl.startsWith('http') && !videoUrl.startsWith('assets/'))) {
        debugPrint("No valid exercise video found for ${exercise['name']}");
        return;
      } else if (videoUrl.startsWith('assets/')) {
        _videoController = VideoPlayerController.asset(videoUrl);
      } else {
        _videoController =
            VideoPlayerController.networkUrl(Uri.parse(videoUrl));
      }
      _videoController!.addListener(_handleVideoProgress);

      _videoController!.initialize().then((_) {
        if (mounted) {
          setState(() {
            _isVideoInitialized = true;
          });
          _videoController?.play();
          _videoController?.setLooping(true);
        }
      }).catchError((error) {
        debugPrint("Video initialization error: $error");
        _retryWithLocalVideo(exercise);
      });
    } catch (e) {
      debugPrint("Video controller setup error: $e");
      _retryWithLocalVideo(exercise);
    }
  }

  void _retryWithLocalVideo(dynamic exercise) {
    final localExercise = _exerciseWithLocalVideo(exercise);
    final localVideoUrl = localExercise['videoUrl']?.toString();
    final currentVideoUrl = exercise['videoUrl']?.toString();

    if (localVideoUrl == null ||
        localVideoUrl.isEmpty ||
        localVideoUrl == currentVideoUrl) {
      if (mounted) {
        setState(() {
          _isVideoInitialized = false;
        });
      }
      return;
    }

    widget.exercises[_currentExerciseIndex] = localExercise;
    _videoController?.dispose();
    _videoController = VideoPlayerController.asset(localVideoUrl);
    _videoController!.addListener(_handleVideoProgress);
    _videoController!.initialize().then((_) {
      if (!mounted) return;
      setState(() {
        _isVideoInitialized = true;
      });
      _videoController?.play();
      _videoController?.setLooping(true);
    }).catchError((error) {
      debugPrint("Local video initialization error: $error");
      if (mounted) {
        setState(() {
          _isVideoInitialized = false;
        });
      }
    });
  }

  Map<String, dynamic> _exerciseWithLocalVideo(dynamic exercise) {
    if (exercise is! Map) return <String, dynamic>{};
    return LocalWorkoutPlanService().attachLocalVideo(
      Map<String, dynamic>.from(exercise),
    );
  }

  Map<String, dynamic>? _videoHoldSettings() {
    final exercise = widget.exercises[_currentExerciseIndex];
    if (exercise is! Map) return null;
    final raw = exercise['videoHold'];
    if (raw is! Map) return null;

    final settings = Map<String, dynamic>.from(raw);
    if (settings['enabled'] != true) return null;

    final holdAtSeconds = (settings['holdAtSeconds'] as num?)?.toDouble();
    final holdSeconds = (settings['holdSeconds'] as num?)?.ceil();
    if (holdAtSeconds == null ||
        holdAtSeconds < 0 ||
        holdSeconds == null ||
        holdSeconds <= 0) {
      return null;
    }
    return {
      'holdAtSeconds': holdAtSeconds,
      'holdSeconds': holdSeconds,
      'text': settings['text']?.toString() ?? 'HOLD',
    };
  }

  String _videoHoldLabel() =>
      _videoHoldSettings()?['text']?.toString().toUpperCase() ?? 'HOLD';

  void _handleVideoProgress() {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;

    final position = controller.value.position;
    if (position.inMilliseconds < 500 && _videoHoldTriggered) {
      _videoHoldTriggered = false;
    }
    if (_isVideoHolding || _videoHoldTriggered) return;

    final settings = _videoHoldSettings();
    if (settings == null) return;
    final holdAtSeconds = settings['holdAtSeconds'] as double;
    if (position.inMilliseconds >= (holdAtSeconds * 1000).round()) {
      _startVideoHold(settings);
    }
  }

  void _startVideoHold(Map<String, dynamic> settings) {
    if (_isVideoHolding || _videoHoldTriggered) return;
    final controller = _videoController;
    if (controller == null) return;

    _videoHoldTriggered = true;
    _videoHoldTimer?.cancel();
    final seconds = settings['holdSeconds'] as int;
    controller.pause();
    if (mounted) {
      setState(() {
        _isVideoHolding = true;
        _videoHoldRemainingSeconds = seconds;
      });
    }

    _videoHoldTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final next = _videoHoldRemainingSeconds - 1;
      if (next <= 0) {
        timer.cancel();
        _videoHoldTimer = null;
        setState(() {
          _isVideoHolding = false;
          _videoHoldRemainingSeconds = 0;
        });
        controller.play();
        return;
      }

      setState(() {
        _videoHoldRemainingSeconds = next;
      });
    });
  }

  // ─── Logging & Advancing ────────────────────────────────────────────────────

  Future<bool> _logSet() async {
    final exercise = widget.exercises[_currentExerciseIndex];
    final currentSet = _currentSetDetails(
      Map<String, dynamic>.from(exercise as Map),
    );
    final apiService = ApiService();
    final exerciseName = exercise['name']?.toString() ?? '';
    final loggedReps = int.tryParse(_repsController.text) ?? 0;
    final loggedWeight = double.tryParse(_weightController.text) ?? 0.0;
    final setNum = currentSet['set'] as int? ?? _currentSetIndex + 1;

    try {
      if (loggedReps <= 0 || loggedWeight < 0 || !loggedWeight.isFinite) {
        throw ArgumentError(
            'Enter a positive measurement and a nonnegative weight.');
      }
      await apiService.logSet({
        'logId': '${_sessionDocId}_${_currentExerciseIndex}_$setNum',
        'measurement': _isTimedExercise(Map<String, dynamic>.from(exercise))
            ? 'seconds'
            : 'reps',
        'weightUnit': 'kg',
        'workoutId': widget.workoutId,
        'exerciseName': exerciseName,
        'weight': loggedWeight,
        'reps': loggedReps,
        'setNumber': setNum,
        'weekNumber': widget.weekNumber,
        'goal': currentSet['goal'] ?? currentSet['instruction'],
      });
      final setKey = '$exerciseName-$setNum';
      _loggedSetsVolume[setKey] = loggedWeight * loggedReps;
      _loggedSetsDetails[setKey] = {'reps': loggedReps, 'weight': loggedWeight};
      _updateSessionProgress(isCompleted: false);
    } catch (e) {
      debugPrint("Error logging set: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not save this set. Please try again.'),
        ));
      }
      return false;
    }

    // Check for personal best
    _checkPersonalBest(exerciseName, setNum, loggedReps, loggedWeight);
    return true;
  }

  void _checkPersonalBest(
      String exerciseName, int setNum, int loggedReps, double loggedWeight) {
    if (setNum != 2 || loggedReps <= 0) return;
    final sets = _lastResults[exerciseName] ?? [];
    Map<String, dynamic>? last;
    try {
      last = sets.firstWhere((s) => s['setNumber'] == setNum);
    } catch (_) {
      last = null;
    }

    bool isPB = false;
    int repDiff = loggedReps;
    double weightDiff = loggedWeight;
    int lastReps = 0;
    double lastWeight = 0.0;

    if (last == null) {
      // First time logging this set of this exercise — it is a Personal Best!
      isPB = loggedReps > 0 || loggedWeight > 0;
    } else {
      // Compare against the immediately previous workout result. A best
      // value may come from an older workout and suppress a real improvement.
      lastReps = (last['reps'] as num?)?.toInt() ??
          (last['bestReps'] as num?)?.toInt() ??
          0;
      lastWeight = (last['weight'] as num?)?.toDouble() ??
          (last['bestWeight'] as num?)?.toDouble() ??
          0.0;
      repDiff = loggedReps - lastReps;
      weightDiff = loggedWeight - lastWeight;

      if (loggedWeight > 0 && lastWeight > 0) {
        // Weight exercise: PB if more weight, or same weight + more reps
        isPB = beatsPerformance(loggedReps, loggedWeight, lastReps, lastWeight);
      } else {
        // Bodyweight / timed: PB if more reps/seconds
        isPB = beatsPerformance(loggedReps, loggedWeight, lastReps, lastWeight);
      }
    }

    if (isPB) {
      final records = _lastResults.putIfAbsent(exerciseName, () => []);
      records.removeWhere((record) => record['setNumber'] == setNum);
      records.add({
        'setNumber': setNum,
        'bestReps': loggedReps,
        'bestWeight': loggedWeight,
        'reps': loggedReps,
        'weight': loggedWeight
      });
      _personalBestsCount++;
      final unit = _isTimedExercise(Map<String, dynamic>.from(
              widget.exercises[_currentExerciseIndex] as Map))
          ? 'seconds'
          : 'reps';
      final wStr = loggedWeight > 0
          ? ' x ${loggedWeight == loggedWeight.roundToDouble() ? loggedWeight.round() : loggedWeight.toStringAsFixed(1)}kg'
          : '';

      final strengthIncrease = last == null
          ? null
          : performanceIncrease(loggedReps, loggedWeight, lastReps, lastWeight);
      final percentageText = strengthIncrease != null && strengthIncrease > 0
          ? ' That is a ${strengthIncrease.toStringAsFixed(1)}% strength increase.'
          : '';
      _pendingAchievement = {
        'exerciseName': 'NEW PERSONAL BEST!',
        'message': '$exerciseName: $loggedReps $unit$wStr.$percentageText',
      };

      if (last == null) {
        _sessionImprovements[exerciseName] = '$loggedReps $unit$wStr';
      } else {
        final wDiffStr = weightDiff > 0 ? ' (+$weightDiff kg)' : '';
        final repSign = repDiff >= 0 ? '+' : '';
        _sessionImprovements[exerciseName] = '$repSign$repDiff $unit$wDiffStr';
      }
    }
  }

  void _onTapActionButton() {
    _onCompleteExercise();
  }

  void _onCompleteExercise() async {
    if (_isLoggingSet || !_lastResultsLoaded) return;
    if ((int.tryParse(_repsController.text) ?? 0) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Enter the reps or seconds completed before saving.'),
      ));
      return;
    }
    _isLoggingSet = true;
    final saved = await _logSet();
    _isLoggingSet = false;
    if (!saved || !mounted) return;

    final achievement = _pendingAchievement;
    _pendingAchievement = null;
    if (achievement != null) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => AchievementScreen(
            exerciseName: achievement['exerciseName']!,
            message: achievement['message']!,
          ),
        ),
      );
      if (!mounted) return;
    }

    final nextPosition = _nextWorkoutPosition();
    if (nextPosition == null) {
      await _clearSession();
      _completeWorkout();
      return;
    }

    setState(() {
      _currentExerciseIndex = nextPosition.exerciseIndex;
      _currentSetIndex = nextPosition.setIndex;
      _weightController.clear();
      _repsController.clear();
    });
    _initializeVideo();
    await _saveSession();
  }

  bool _checkCleanSweep() {
    bool hasMultiSetExercise = false;
    for (var exercise in widget.exercises) {
      if (exercise is! Map) continue;
      final sets = exercise['sets'];
      if (sets is! int || sets < 2) continue;

      hasMultiSetExercise = true;
      final exerciseName = exercise['name']?.toString() ?? '';

      final set1 = _loggedSetsDetails['$exerciseName-1'];
      final set2 = _loggedSetsDetails['$exerciseName-2'];

      if (set1 == null || set2 == null) return false;

      final reps1 = set1['reps'] ?? 0;
      final weight1 = set1['weight'] ?? 0.0;
      final reps2 = set2['reps'] ?? 0;
      final weight2 = set2['weight'] ?? 0.0;

      final volume1 = reps1 * (weight1 > 0 ? weight1 : 1);
      final volume2 = reps2 * (weight2 > 0 ? weight2 : 1);
      if (volume2 <= volume1) return false;
    }
    return hasMultiSetExercise;
  }

  Future<void> _completeWorkout() async {
    final bool isCleanSweep = _checkCleanSweep();
    try {
      await _updateSessionProgress(isCompleted: true);
      await _clearSession();

      if (!mounted) return;
      final durationMinutes =
          DateTime.now().difference(_sessionStartTime).inMinutes.clamp(1, 999);
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => AchievementScreen(
            nextScreen: WorkoutCompleteScreen(
              workoutId: widget.workoutId,
              exercisesCompleted: widget.exercises.length,
              durationMinutes: durationMinutes,
              personalBests: _personalBestsCount,
              improvements: Map<String, String>.from(_sessionImprovements),
              isCleanSweep: isCleanSweep,
            ),
          ),
        ),
      );
    } catch (e) {
      debugPrint("Error completing workout: $e");
      if (!mounted) return;
      final durationMinutes =
          DateTime.now().difference(_sessionStartTime).inMinutes.clamp(1, 999);
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => AchievementScreen(
            nextScreen: WorkoutCompleteScreen(
              workoutId: widget.workoutId,
              exercisesCompleted: widget.exercises.length,
              durationMinutes: durationMinutes,
              personalBests: _personalBestsCount,
              improvements: Map<String, String>.from(_sessionImprovements),
              isCleanSweep: isCleanSweep,
            ),
          ),
        ),
      );
    }
  }

  // ─── Exercise / Set Helpers ─────────────────────────────────────────────────

  bool _hasWeightInput(Map<String, dynamic> exercise) {
    // Show weight field if ANY set for this exercise has a weight target
    final details = _setDetailsFor(exercise);
    return details.any((set) => set['hasWeightTarget'] == true);
  }

  bool _isTimedExercise(Map<String, dynamic> exercise) {
    final name = (exercise['name'] as String?)?.toLowerCase() ?? '';
    if (name.contains('plank') ||
        name.contains('wall sit') ||
        name.contains('hold')) {
      return true;
    }
    return false;
  }

  List<Map<String, dynamic>> _setDetailsFor(dynamic exercise) {
    if (exercise is! Map) {
      return [
        {
          'set': 1,
          'instruction': '',
          'goal': '',
          'hasWeightTarget': false,
        }
      ];
    }

    final details = exercise['setDetails'];
    if (details is List && details.isNotEmpty) {
      return details
          .whereType<Map>()
          .map((set) => Map<String, dynamic>.from(set))
          .toList();
    }

    final instructions = exercise['setInstructions'];
    if (instructions is List && instructions.isNotEmpty) {
      return instructions.asMap().entries.map((entry) {
        return {
          'set': entry.key + 1,
          'instruction': entry.value?.toString() ?? '',
          'goal': entry.value?.toString() ?? '',
          'hasWeightTarget': RegExp(
                  r'\d+(?:\.\d+)?(?:\s*-\s*\d+(?:\.\d+)?)?\s*kg',
                  caseSensitive: false)
              .hasMatch(entry.value?.toString() ?? ''),
        };
      }).toList();
    }

    return [
      {
        'set': 1,
        'instruction': '',
        'goal': '',
        'hasWeightTarget': exercise['hasWeightTarget'] == true,
      }
    ];
  }

  Map<String, dynamic> _currentSetDetails(Map<String, dynamic> exercise) {
    final details = _setDetailsFor(exercise);
    final setIndex = _currentSetIndex.clamp(0, details.length - 1).toInt();
    return details[setIndex];
  }

  String _actionButtonText(Map<String, dynamic> exercise) {
    final nextPosition = _nextWorkoutPosition();
    if (nextPosition == null) return 'COMPLETE WORKOUT';
    if (nextPosition.setIndex != _currentSetIndex) {
      return 'START SET ${nextPosition.setIndex + 1}';
    }
    if (nextPosition.exerciseIndex > _currentExerciseIndex) {
      return 'NEXT EXERCISE';
    }
    return 'CONTINUE';
  }

  _WorkoutPosition? _nextWorkoutPosition() {
    for (var index = _currentExerciseIndex + 1;
        index < widget.exercises.length;
        index++) {
      if (_exerciseHasSet(index, _currentSetIndex)) {
        return _WorkoutPosition(index, _currentSetIndex);
      }
    }

    for (var setIndex = _currentSetIndex + 1;
        setIndex < _maxSetCount;
        setIndex++) {
      for (var index = 0; index < widget.exercises.length; index++) {
        if (_exerciseHasSet(index, setIndex)) {
          return _WorkoutPosition(index, setIndex);
        }
      }
    }

    return null;
  }

  _WorkoutPosition? _prevWorkoutPosition() {
    for (var index = _currentExerciseIndex - 1; index >= 0; index--) {
      if (_exerciseHasSet(index, _currentSetIndex)) {
        return _WorkoutPosition(index, _currentSetIndex);
      }
    }

    for (var setIndex = _currentSetIndex - 1; setIndex >= 0; setIndex--) {
      for (var index = widget.exercises.length - 1; index >= 0; index--) {
        if (_exerciseHasSet(index, setIndex)) {
          return _WorkoutPosition(index, setIndex);
        }
      }
    }

    return null;
  }

  bool _exerciseHasSet(int exerciseIndex, int setIndex) {
    if (exerciseIndex < 0 || exerciseIndex >= widget.exercises.length) {
      return false;
    }
    return _setDetailsFor(widget.exercises[exerciseIndex]).length > setIndex;
  }

  int get _maxSetCount {
    var maxSets = 1;
    for (final exercise in widget.exercises) {
      final setCount = _setDetailsFor(exercise).length;
      if (setCount > maxSets) maxSets = setCount;
    }
    return maxSets;
  }

  int get _totalSetSteps {
    var total = 0;
    for (final exercise in widget.exercises) {
      total += _setDetailsFor(exercise).length;
    }
    return total == 0 ? 1 : total;
  }

  int get _currentSetStep {
    var step = 0;
    for (var setIndex = 0; setIndex < _currentSetIndex; setIndex++) {
      for (var exerciseIndex = 0;
          exerciseIndex < widget.exercises.length;
          exerciseIndex++) {
        if (_exerciseHasSet(exerciseIndex, setIndex)) step++;
      }
    }
    for (var exerciseIndex = 0;
        exerciseIndex < _currentExerciseIndex;
        exerciseIndex++) {
      if (_exerciseHasSet(exerciseIndex, _currentSetIndex)) step++;
    }
    return step + 1;
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (widget.exercises.isEmpty) {
      return const Scaffold(body: Center(child: Text("No exercises found")));
    }

    final exercise =
        Map<String, dynamic>.from(widget.exercises[_currentExerciseIndex]);
    final progress = _currentSetStep / _totalSetSteps;
    final hasWeightInput = _hasWeightInput(exercise);
    final currentSetRound = _currentSetIndex + 1;
    final maxSetCount = _maxSetCount;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;

        final prev = _prevWorkoutPosition();
        if (prev != null) {
          setState(() {
            _currentExerciseIndex = prev.exerciseIndex;
            _currentSetIndex = prev.setIndex;
            _weightController.clear();
            _repsController.clear();
          });
          _initializeVideo();
          await _saveSession();
        } else {
          // At the very first exercise/set, pop out of the screen
          await _updateSessionProgress(isCompleted: false);
          await _saveSession();
          if (context.mounted) {
            Navigator.pop(context);
          }
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: [
              // Top Navigation & Progress
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () async {
                            final prev = _prevWorkoutPosition();
                            if (prev != null) {
                              setState(() {
                                _currentExerciseIndex = prev.exerciseIndex;
                                _currentSetIndex = prev.setIndex;
                                _weightController.clear();
                                _repsController.clear();
                              });
                              _initializeVideo();
                              await _saveSession();
                            }
                          },
                          icon: const Icon(Icons.arrow_back_ios_new_rounded,
                              color: Colors.white, size: 18),
                        ),
                        Text(
                          '${currentSetRound == 1 ? 'Warmup' : 'Set $currentSetRound'} of $maxSetCount • Exercise ${_currentExerciseIndex + 1} of ${widget.exercises.length}',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            color: AppColors.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () async {
                            await _updateSessionProgress(isCompleted: false);
                            await _saveSession();
                            if (context.mounted) Navigator.pop(context);
                          },
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: progress),
                          duration: const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, child) {
                            return LinearProgressIndicator(
                              value: value,
                              minHeight: 3,
                              backgroundColor: const Color(0xFF1F1F1F),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppColors.primary),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 320),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final slideAnimation = Tween<Offset>(
                      begin: const Offset(0.08, 0),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: slideAnimation,
                        child: child,
                      ),
                    );
                  },
                  child: SizedBox.expand(
                    key: ValueKey(
                      'exercise-$_currentExerciseIndex-set-$_currentSetIndex',
                    ),
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Exercise Demonstration Card
                          Container(
                            width: double.infinity,
                            height: (MediaQuery.of(context).size.height * 0.31)
                                .clamp(210.0, 265.0),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Stack(
                                children: [
                                  _isVideoInitialized &&
                                          _videoController != null
                                      ? Positioned.fill(
                                          child: FittedBox(
                                            fit: BoxFit.contain,
                                            child: SizedBox(
                                              width: _videoController!
                                                  .value.size.width,
                                              height: _videoController!
                                                  .value.size.height,
                                              child: VideoPlayer(
                                                  _videoController!),
                                            ),
                                          ),
                                        )
                                      : Center(
                                          child: (exercise['videoUrl'] !=
                                                      null &&
                                                  exercise['videoUrl']
                                                      .toString()
                                                      .isNotEmpty)
                                              ? Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Stack(
                                                      alignment:
                                                          Alignment.center,
                                                      children: [
                                                        const SizedBox(
                                                          width: 40,
                                                          height: 40,
                                                          child:
                                                              CircularProgressIndicator(
                                                            strokeWidth: 2.5,
                                                            valueColor:
                                                                AlwaysStoppedAnimation<
                                                                    Color>(
                                                              AppColors.primary,
                                                            ),
                                                            backgroundColor:
                                                                Color(
                                                                    0xFFEAEAEA),
                                                          ),
                                                        ),
                                                        const Icon(
                                                          Icons
                                                              .fitness_center_rounded,
                                                          color:
                                                              AppColors.primary,
                                                          size: 20,
                                                        )
                                                            .animate(
                                                                onPlay: (controller) =>
                                                                    controller
                                                                        .repeat())
                                                            .shimmer(
                                                                duration:
                                                                    1500.ms,
                                                                color: Colors
                                                                    .white)
                                                            .scale(
                                                                begin: const Offset(
                                                                    0.95, 0.95),
                                                                end: const Offset(
                                                                    1.05, 1.05),
                                                                duration:
                                                                    1000.ms,
                                                                curve: Curves
                                                                    .easeInOut)
                                                            .then()
                                                            .scale(
                                                                begin: const Offset(
                                                                    1.05, 1.05),
                                                                end:
                                                                    const Offset(
                                                                        0.95,
                                                                        0.95),
                                                                duration:
                                                                    1000.ms,
                                                                curve: Curves
                                                                    .easeInOut),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 12),
                                                    Text(
                                                      "Loading Video...",
                                                      style: TextStyle(
                                                        fontFamily: 'Outfit',
                                                        color: Colors.black
                                                            .withValues(
                                                                alpha: 0.6),
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        letterSpacing: 1.0,
                                                      ),
                                                    )
                                                        .animate(
                                                            onPlay:
                                                                (controller) =>
                                                                    controller
                                                                        .repeat())
                                                        .shimmer(
                                                            duration: 2000.ms,
                                                            color: Colors.black
                                                                .withValues(
                                                                    alpha:
                                                                        0.3)),
                                                  ],
                                                )
                                              : Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              14),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                                alpha: 0.04),
                                                        shape: BoxShape.circle,
                                                      ),
                                                      child: Icon(
                                                        Icons
                                                            .videocam_off_rounded,
                                                        color: Colors.black
                                                            .withValues(
                                                                alpha: 0.3),
                                                        size: 28,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 10),
                                                    Text(
                                                      "Video unavailable",
                                                      style: TextStyle(
                                                        fontFamily: 'Outfit',
                                                        color: Colors.black
                                                            .withValues(
                                                                alpha: 0.4),
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        letterSpacing: 0.5,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                        ),
                                  if (_isVideoHolding)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: Container(
                                          color: Colors.black
                                              .withValues(alpha: 0.48),
                                          alignment: Alignment.center,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '${_videoHoldLabel()} FOR $_videoHoldRemainingSeconds SECONDS',
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  fontFamily: 'Outfit',
                                                  color: Colors.white,
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 0.7,
                                                ),
                                              ),
                                              const SizedBox(height: 10),
                                              Text(
                                                '$_videoHoldRemainingSeconds',
                                                style: const TextStyle(
                                                  fontFamily: 'Outfit',
                                                  color: AppColors.primary,
                                                  fontSize: 34,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),

                          // Exercise Name
                          Text(
                            exercise['name'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),

                          // Set label & Description Row
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'SET',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '${_currentSetDetails(exercise)['set'] ?? _currentSetIndex + 1}',
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      color: AppColors.primary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              GestureDetector(
                                onTap: () => _showDescriptionSheet(
                                    exercise['name']?.toString() ?? ''),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.info_outline_rounded,
                                      size: 13,
                                      color: AppColors.primary
                                          .withValues(alpha: 0.8),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Description',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        color: AppColors.primary
                                            .withValues(alpha: 0.85),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        decoration: TextDecoration.underline,
                                        decorationColor: AppColors.primary
                                            .withValues(alpha: 0.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),

                          // Last Result | Goal boxes
                          _buildLastResultAndGoal(exercise),
                          const SizedBox(height: 6),

                          // Log Section Header
                          Text(
                            "Log Your Result",
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              color: Colors.white.withValues(alpha: 0.5),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),

                          // Weight and Reps/Seconds Inputs
                          if (hasWeightInput)
                            Row(
                              children: [
                                _buildInputBox(
                                  "Weight (kg)",
                                  _weightController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                ),
                                const SizedBox(width: 10),
                                _buildInputBox(
                                  _isTimedExercise(exercise)
                                      ? "Seconds Completed"
                                      : "Reps Completed",
                                  _repsController,
                                  keyboardType: TextInputType.number,
                                ),
                              ],
                            )
                          else
                            Row(
                              children: [
                                _buildInputBox(
                                  _isTimedExercise(exercise)
                                      ? "Seconds Completed"
                                      : "Reps Completed",
                                  _repsController,
                                  keyboardType: TextInputType.number,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Action Button
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: AppBounceAnimation(
                  onTap: _onTapActionButton,
                  child: Container(
                    width: double.infinity,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.35),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        _actionButtonText(exercise),
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          color: Colors.black,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Widgets ────────────────────────────────────────────────────────────────

  /// Replaces the old SET / TARGET boxes with the new Last Result | Goal layout
  Widget _buildLastResultAndGoal(Map<String, dynamic> exercise) {
    final lastText = _lastResultsLoaded ? _lastResultDisplayText() : '…';
    final goal = _lastResultsLoaded ? _goalForCurrentSet() : null;
    final goalText = goal?['displayText']?.toString() ?? '…';

    return Row(
      children: [
        _buildStatBox(
          "LAST RESULT",
          lastText,
          isGoal: false,
        ),
        const SizedBox(width: 8),
        _buildStatBox(
          "GOAL",
          goalText,
          isGoal: true,
        ),
      ],
    );
  }

  Widget _buildStatBox(String label, String value, {bool isGoal = false}) {
    return Expanded(
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1B20),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isGoal
                ? AppColors.primary.withValues(alpha: 0.32)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'Outfit',
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Outfit',
                color: AppColors.primary,
                fontSize: isGoal ? 12 : 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBox(
    String label,
    TextEditingController controller, {
    TextInputType keyboardType = TextInputType.number,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Outfit',
              color: Colors.white.withValues(alpha: 0.4),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFF1B1B20),
              borderRadius: BorderRadius.circular(8),
            ),
            child: TextField(
              controller: controller,
              keyboardType: keyboardType,
              onTap: () {
                // Select all on tap so user doesn't have to clear manually
                controller.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: controller.text.length,
                );
              },
              style: const TextStyle(
                fontFamily: 'Outfit',
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                hintText: '0',
                hintStyle: TextStyle(
                  fontFamily: 'Outfit',
                  color: Color(0xFF555555),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutPosition {
  final int exerciseIndex;
  final int setIndex;

  const _WorkoutPosition(this.exerciseIndex, this.setIndex);
}
