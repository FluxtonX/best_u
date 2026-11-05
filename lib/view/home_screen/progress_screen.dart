import 'dart:convert';
import 'dart:io';

import 'package:best_u/constant/app_theme_color.dart';
import 'package:best_u/services/api_service.dart';
import 'package:best_u/view/home_screen/all_personal_bests_screen.dart';
import 'package:best_u/view/widgets/app_bounce_animation.dart';
import 'package:best_u/view/widgets/app_snack_bar.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:skeletonizer/skeletonizer.dart';

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _weightHistory = [];
  List<Map<String, dynamic>> _personalBests = [];
  Map<String, dynamic>? _transformationPhotos;
  bool _isLoading = true;
  late final AnimationController _graphController;
  late final Animation<double> _graphAnimation;

  @override
  bool get wantKeepAlive => true;

  static const Color _card = Color(0xFF17181C);
  static const Color _stroke = Color(0xFF2A2B31);
  static const Color _muted = Color(0xFF8E8F98);
  static const Color _green = Color(0xFF00D26A);
  static const Color _orange = Color(0xFFFF9F0A);

  @override
  void initState() {
    super.initState();
    _graphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _graphAnimation = CurvedAnimation(
      parent: _graphController,
      curve: Curves.easeOutCubic,
    );
    _fetchData();
  }

  @override
  void dispose() {
    _graphController.dispose();
    super.dispose();
  }

  Future<void> _fetchData({bool forceRefresh = false}) async {
    try {
      final apiService = ApiService();
      final responses = await Future.wait([
        apiService.getProgressSummary(forceRefresh: forceRefresh),
        apiService.getWeightHistory(forceRefresh: forceRefresh),
        apiService.getPersonalBests(forceRefresh: forceRefresh),
        apiService.getTransformationPhotos(forceRefresh: forceRefresh),
      ]);

      final summaryData = _responseData(responses[0]);
      final weightData = _responseData(responses[1]);
      final personalBestData = _responseData(responses[2]);
      final photosData = _responseData(responses[3]);

      if (!mounted) return;
      setState(() {
        _summary = _asMap(summaryData);
        _weightHistory = _asMapList(weightData);
        _personalBests = _asMapList(personalBestData);
        _transformationPhotos = _asMap(photosData);
        _isLoading = false;
      });
      _graphController
        ..reset()
        ..forward();
    } catch (e) {
      debugPrint('Error loading progress data: $e');
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  dynamic _responseData(ApiResponse response) {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded['data'];
    return null;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Skeletonizer(
            enabled: _isLoading,
            effect: ShimmerEffect(
              baseColor: Colors.white.withValues(alpha: 0.04),
              highlightColor: Colors.white.withValues(alpha: 0.12),
              duration: const Duration(milliseconds: 1000),
            ),
            child: RefreshIndicator(
              onRefresh: () => _fetchData(forceRefresh: true),
              color: AppColors.primary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
                      child: Column(
                        children: [
                          _buildTransformationPhotoCard(),
                          const SizedBox(height: 16),
                          _buildKpiRow(),
                          const SizedBox(height: 16),
                          _buildWeightProgressCard(),
                          const SizedBox(height: 16),
                          _buildBanner(
                            icon: Icons.check_circle_outline_rounded,
                            text: _summary?['masteredBanner'] ??
                                "Start your first workout today to track your progress!",
                          ),
                          const SizedBox(height: 10),
                          _buildBanner(
                            icon: Icons.emoji_events_outlined,
                            text: _summary?['strongestLiftBanner'] ??
                                "No weight lifts logged yet this week",
                          ),
                          const SizedBox(height: 16),
                          _buildActivityGrid(),
                          const SizedBox(height: 16),
                          _buildPersonalBestCard(),
                          const SizedBox(height: 16),
                          _buildStrengthIncreaseCard(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ));
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _stroke, width: 1)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Progress',
            style: TextStyle(
              fontFamily: 'Outfit',
              color: AppColors.white,
              fontSize: 34,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'Every rep counts and keeps record',
            style: TextStyle(
              fontFamily: 'Outfit',
              color: AppColors.primary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransformationPhotoCard() {
    final beforeUrl = _transformationPhotos?['beforePhotoUrl'] as String?;
    final afterUrl = _transformationPhotos?['afterPhotoUrl'] as String?;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Text('📸', style: TextStyle(fontSize: 18)),
                  SizedBox(width: 8),
                  Text(
                    'TRANSFORMATION',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      color: AppColors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
              if (beforeUrl != null && afterUrl != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _green.withValues(alpha: 0.3)),
                  ),
                  child: const Text(
                    'Complete 🔥',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      color: _green,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (beforeUrl == null && afterUrl == null)
            // No photos yet — invite user to upload
            GestureDetector(
              onTap: () => _pickAndUploadPhoto(isBefore: true),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1F2026),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.3),
                    style: BorderStyle.solid,
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.add_a_photo_rounded,
                          color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Add Your Starting Photo',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        color: AppColors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Take your Day 1 photo to track your physical progress',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        color: AppColors.white.withValues(alpha: 0.4),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            Row(
              children: [
                // Before Photo
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _photoBox(
                        url: beforeUrl,
                        label: 'BEFORE',
                        sublabel: 'Day 1',
                        onTap: beforeUrl == null
                            ? () => _pickAndUploadPhoto(isBefore: true)
                            : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // After Photo
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _photoBox(
                        url: afterUrl,
                        label: 'AFTER',
                        sublabel: 'Week 8',
                        isPending: afterUrl == null,
                        onTap: () => _pickAndUploadPhoto(isBefore: false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (beforeUrl != null && afterUrl != null) ...[
              const SizedBox(height: 16),
              AppBounceAnimation(
                onTap: () => _showChallengeReportDialog(beforeUrl, afterUrl),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFF2B84B), Color(0xFFC6934A)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.military_tech_rounded,
                          color: Colors.black, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'View Challenge Results & Report',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          color: Colors.black,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  void _showChallengeReportDialog(String beforeUrl, String afterUrl) {
    final strengthInc = _summary?['strengthIncreasePercent'] ?? 0.0;
    final volumeInc = _summary?['volumeIncreasePercent'] ?? 0.0;
    final weightLost = _summary?['weightLost'] ?? 0.0;
    bool isSubmitting = false;

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Dialog(
              backgroundColor: Colors.transparent,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: const Color(0xFF161616),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header Trophy
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.emoji_events_rounded,
                            color: AppColors.primary, size: 36),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        '8-Week Challenge Summary',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Best-U Champion Selection Results',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          color: AppColors.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Before & After Side by Side
                      Row(
                        children: [
                          Expanded(
                            child: _photoBox(
                              url: beforeUrl,
                              label: 'BEFORE',
                              sublabel: 'Day 1',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _photoBox(
                              url: afterUrl,
                              label: 'AFTER',
                              sublabel: 'Week 8',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      // Results Breakdown
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1E24),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.05),
                          ),
                        ),
                        child: Column(
                          children: [
                            _reportMetricRow(
                                'Strength Increase',
                                '${_signedValue(strengthInc)}%',
                                AppColors.primary),
                            const Divider(color: Colors.white10, height: 16),
                            _reportMetricRow('Set Volume Gain',
                                '${_signedValue(volumeInc)}%', _green),
                            const Divider(color: Colors.white10, height: 16),
                            _reportMetricRow(
                                'Total Weight Lost', '$weightLost kg', _orange),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      // Submit for Facebook Champion Selection
                      AppBounceAnimation(
                        onTap: isSubmitting
                            ? null
                            : () async {
                                setModalState(() => isSubmitting = true);
                                final api = ApiService();
                                final res = await api.submitCompetitionEntry(
                                  beforePhotoUrl: beforeUrl,
                                  afterPhotoUrl: afterUrl,
                                  strengthIncreasePercent:
                                      (strengthInc as num).toDouble(),
                                  volumeIncreasePercent:
                                      (volumeInc as num).toDouble(),
                                  weightLost: (weightLost as num).toDouble(),
                                  gender: 'User',
                                );
                                setModalState(() => isSubmitting = false);
                                if (context.mounted) {
                                  Navigator.pop(dialogContext);
                                  String msg =
                                      'Submitted for Best-U Facebook Champions! 🏆';
                                  try {
                                    final decoded = jsonDecode(res.body);
                                    if (decoded is Map &&
                                        decoded['message'] != null) {
                                      msg = decoded['message'].toString();
                                    }
                                  } catch (_) {}
                                  AppSnackBar.show(
                                    context,
                                    msg,
                                    type: res.statusCode == 200
                                        ? AppSnackType.success
                                        : AppSnackType.error,
                                  );
                                }
                              },
                        child: Container(
                          width: double.infinity,
                          height: 52,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: isSubmitting
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.black,
                                    ),
                                  )
                                : const Text(
                                    'Submit for Facebook Champion Selection',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      color: Colors.black,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text(
                          'Close',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            color: Colors.white54,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _reportMetricRow(String label, String value, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Outfit',
            color: Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Outfit',
            color: valueColor,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _photoBox({
    String? url,
    required String label,
    required String sublabel,
    bool isPending = false,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 170,
        decoration: BoxDecoration(
          color: const Color(0xFF1F2026),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: url != null
                ? AppColors.primary.withValues(alpha: 0.5)
                : Colors.white.withValues(alpha: 0.08),
          ),
          image: url != null
              ? DecorationImage(
                  image: url.startsWith('data:')
                      ? MemoryImage(base64Decode(url.split(',').last))
                          as ImageProvider
                      : NetworkImage(url),
                  fit: BoxFit.cover,
                )
              : null,
        ),
        child: Stack(
          children: [
            if (url == null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isPending
                            ? Icons.hourglass_top_rounded
                            : Icons.add_a_photo_outlined,
                        color: AppColors.white.withValues(alpha: 0.3),
                        size: 26,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isPending ? 'Unlocks Week 8' : 'Tap to add',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          color: AppColors.white.withValues(alpha: 0.4),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Badges
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    color: AppColors.primary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  sublabel,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: AppColors.white.withValues(alpha: 0.7),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndUploadPhoto({required bool isBefore}) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1080,
      imageQuality: 80,
    );
    if (picked != null) {
      final file = File(picked.path);
      final api = ApiService();
      if (isBefore) {
        await api.uploadBeforePhoto(file);
      } else {
        await api.uploadAfterPhoto(file);
      }
      if (mounted) {
        _fetchData(forceRefresh: true);
        AppSnackBar.show(
          context,
          isBefore ? 'Starting photo saved! 📸' : 'After photo saved! 🔥',
          type: AppSnackType.success,
        );
      }
    }
  }

  String _signedValue(num value) => '${value >= 0 ? '+' : ''}$value';

  Widget _buildKpiRow() {
    return Row(
      children: [
        _buildKpiCard(
          icon: Icons.fitness_center_rounded,
          label: 'Strength\nIncrease',
          value: _signedValue(_summary?['strengthIncreasePercent'] ?? 0),
          unit: '%',
          iconColor: AppColors.primary,
        ),
        const SizedBox(width: 14),
        _buildKpiCard(
          icon: Icons.trending_down_rounded,
          label: 'Weight\nLost',
          value: '${_summary?['weightLost'] ?? 0}',
          unit: 'kg',
          iconColor: _green,
        ),
      ],
    );
  }

  Widget _buildKpiCard({
    required IconData icon,
    required String label,
    required String value,
    required Color iconColor,
    String? unit,
    String? trend,
  }) {
    return Expanded(
      child: Container(
        height: 156,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: _cardDecoration(),
        child: Stack(
          children: [
            if (trend != null)
              Positioned(
                top: 0,
                right: 0,
                child: Text(
                  trend,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    color: _green,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            Align(
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: iconColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: Colors.black, size: 18),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      color: _muted,
                      fontSize: 12,
                      height: 1.15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          value,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (unit != null) ...[
                        const SizedBox(width: 2),
                        Text(
                          unit,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            color: _muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeightProgressCard() {
    return AnimatedBuilder(
      animation: _graphAnimation,
      builder: (context, _) {
        return _buildChartCard(
          title: 'Weight Progress',
          trailing: '${_formatSigned(_summary?['weightTrend'] ?? 0)}kg',
          trailingColor: _green,
          height: 190,
          child: CustomPaint(
            painter: _LineChartPainter(
              _weightHistory,
              progress: _graphAnimation.value,
            ),
            child: const SizedBox.expand(),
          ),
        );
      },
    );
  }

  Widget _buildChartCard({
    required String title,
    required double height,
    required Widget child,
    String? trailing,
    Color trailingColor = Colors.white,
  }) {
    return Container(
      height: height,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (trailing != null)
                Text(
                  trailing,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: trailingColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(child: child),
        ],
      ),
    );
  }

  Widget _buildBanner({required IconData icon, required String text}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: _cardDecoration(radius: 13),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.black, size: 16),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontFamily: 'Outfit',
                color: Color(0xFFD9D9DE),
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivityGrid() {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                height: 232,
                padding: const EdgeInsets.all(16),
                decoration: _cardDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Activity Summary',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    AnimatedBuilder(
                      animation: _graphAnimation,
                      builder: (context, _) {
                        final completion =
                            ((_summary?['completionRate'] ?? 0) as num)
                                    .toDouble() /
                                100;
                        return Center(
                          child: CustomPaint(
                            painter: _RingPainter(
                              value: completion * _graphAnimation.value,
                            ),
                            child: SizedBox(
                              width: 104,
                              height: 104,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '${(completion * 100 * _graphAnimation.value).round()}%',
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Text(
                                    'Completed',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      color: _muted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const Spacer(),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                children: [
                  _buildMetricCard(
                    icon: Icons.trending_up_rounded,
                    value: '+${_summary?['volumeIncreasePercent'] ?? 0}%',
                    label: 'Set Volume Gain',
                  ),
                  const SizedBox(height: 12),
                  _buildMetricCard(
                    icon: Icons.layers_outlined,
                    value:
                        '${_formatNumber(_summary?['totalVolumeKg'] ?? 0)} kg',
                    label: 'Total Volume Lifted',
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildMonthProgressCard(),
      ],
    );
  }

  Widget _buildMetricCard({
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Container(
      height: 78,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: _cardDecoration(),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primary, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    color: _muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthProgressCard() {
    final completedThisMonth = _summary?['completedThisMonth'] ?? 0;
    final progressText = completedThisMonth > 0
        ? '$completedThisMonth workouts\nthis month'
        : 'Adding progress\nthis month';

    return Container(
      height: 78,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: _cardDecoration(),
      child: Row(
        children: [
          const Icon(Icons.check_circle_outline_rounded,
              color: AppColors.primary, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              progressText,
              style: const TextStyle(
                fontFamily: 'Outfit',
                color: Colors.white,
                fontSize: 13,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPersonalBestCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: _cardDecoration(),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Personal Best Records',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  PageRouteBuilder(
                    pageBuilder: (context, animation, secondaryAnimation) =>
                        AllPersonalBestsScreen(personalBests: _personalBests),
                    transitionsBuilder:
                        (context, animation, secondaryAnimation, child) {
                      final curved = CurvedAnimation(
                          parent: animation, curve: Curves.easeOutCubic);
                      return SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(1.0, 0),
                          end: Offset.zero,
                        ).animate(curved),
                        child: FadeTransition(opacity: animation, child: child),
                      );
                    },
                    transitionDuration: const Duration(milliseconds: 380),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'View All',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: 3),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.primary,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_personalBests.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No personal records logged yet',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 14,
                  ),
                ),
              ),
            )
          else
            ..._personalBests.take(3).toList().asMap().entries.map((entry) {
              return _buildPersonalBestRow(
                entry.value,
                entry.key,
                showDivider: entry.key !=
                    (_personalBests.length > 3 ? 2 : _personalBests.length - 1),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildPersonalBestRow(
    Map<String, dynamic> item,
    int index, {
    required bool showDivider,
  }) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: index == 0
                      ? AppColors.primary.withValues(alpha: 0.18)
                      : const Color(0xFF26272C),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: index == 0
                    ? Center(
                        child: Image.asset(
                          'assets/icons/cup.png',
                          width: 19,
                          height: 19,
                          fit: BoxFit.contain,
                        ),
                      )
                    : index < 3
                        ? Icon(
                            [
                              Icons.emoji_events_rounded,
                              Icons.workspace_premium_rounded,
                              Icons.military_tech_rounded,
                            ][index],
                            color: [
                              AppColors.primary,
                              const Color(0xFFC0C0C0),
                              const Color(0xFFCD7F32),
                            ][index],
                            size: 19,
                          )
                        : Icon(
                            item['icon'] as IconData? ??
                                Icons.fitness_center_rounded,
                            color: AppColors.primary,
                            size: 19,
                          ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['exercise']?.toString() ?? '',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item['date']?.toString() ?? '',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        color: _muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    item['value']?.toString() ?? '--',
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(5, (index) {
                      final rating = item['rating'] as int? ?? 0;
                      return Container(
                        width: 4,
                        height: 4,
                        margin: const EdgeInsets.only(left: 2),
                        decoration: BoxDecoration(
                          color: index < rating
                              ? AppColors.primary
                              : Colors.white24,
                          shape: BoxShape.circle,
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (showDivider)
          Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
      ],
    );
  }

  /// Strength Increase card — shows % increase per exercise from first set 2
  /// to the latest set 2. Personal-best records are shown separately above.
  Widget _buildStrengthIncreaseCard() {
    // Filter personal bests that have both a first and best weight for % calc
    final exercisesWithIncrease = _personalBests.where((pb) {
      return (pb['increasePercent'] as num? ?? 0) > 0;
    }).toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.trending_up_rounded,
                  color: AppColors.primary, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Strength Increase',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (exercisesWithIncrease.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'Keep training! Your strength increases will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 13,
                  ),
                ),
              ),
            )
          else
            ...exercisesWithIncrease.map((pb) {
              final exerciseName = pb['exercise']?.toString() ?? '';
              final firstW = (pb['firstWeight'] as num?)?.toDouble() ?? 0.0;
              final latestW = (pb['latestWeight'] as num?)?.toDouble() ??
                  (pb['rawWeight'] as num?)?.toDouble() ??
                  0.0;
              final firstR = (pb['firstReps'] as num?)?.toInt() ?? 0;
              final latestR = (pb['latestReps'] as num?)?.toInt() ??
                  (pb['rawReps'] as num?)?.toInt() ??
                  0;

              double increasePercent = 0;
              String summaryText;

              if (latestW > 0 && firstW > 0) {
                // Weighted progress uses the shared estimated 1RM metric.
                increasePercent =
                    (pb['increasePercent'] as num?)?.toDouble() ?? 0;
                final fwStr = firstW.truncateToDouble() == firstW
                    ? firstW.toInt().toString()
                    : firstW.toStringAsFixed(1);
                final lwStr = latestW.truncateToDouble() == latestW
                    ? latestW.toInt().toString()
                    : latestW.toStringAsFixed(1);
                summaryText =
                    '$exerciseName start $firstR x ${fwStr}kg. Latest $latestR x ${lwStr}kg.';
              } else {
                // Reps-based increase
                increasePercent =
                    (pb['increasePercent'] as num?)?.toDouble() ?? 0;
                summaryText =
                    '$exerciseName start $firstR ${exerciseName.toLowerCase().contains('plank') ? 'seconds' : 'reps'}. Latest $latestR ${exerciseName.toLowerCase().contains('plank') ? 'seconds' : 'reps'}.';
              }

              final pctStr = increasePercent.toStringAsFixed(0);

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.18)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$summaryText $pctStr% increase! Well done! 💪',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  BoxDecoration _cardDecoration({double radius = 14}) {
    return BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: _stroke, width: 1),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.14),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  String _formatNumber(dynamic value) {
    final number = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    final text = number.toString();
    final buffer = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final indexFromEnd = text.length - i;
      buffer.write(text[i]);
      if (indexFromEnd > 1 && indexFromEnd % 3 == 1) {
        buffer.write(',');
      }
    }
    return buffer.toString();
  }

  String _formatSigned(dynamic value) {
    final number =
        value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    final formatted =
        number.toStringAsFixed(number.truncateToDouble() == number ? 0 : 1);
    return number > 0 ? '+$formatted' : formatted;
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter(this.items, {required this.progress});

  final List<Map<String, dynamic>> items;
  final double progress;

  String _dayLabel(DateTime date) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days[date.weekday - 1];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final chartHeight = size.height - 30;

    if (items.length < 2) {
      final linePaint = Paint()
        ..color = _ProgressScreenState._orange
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final dotPaint = Paint()..color = _ProgressScreenState._orange;

      canvas.drawLine(
        Offset(0, chartHeight + 5),
        Offset(size.width, chartHeight + 5),
        linePaint,
      );

      final now = DateTime.now();
      for (int i = 0; i < 5; i++) {
        final date = now.subtract(Duration(days: 4 - i));
        final dayLabel = _dayLabel(date);
        final x = (size.width / 4) * i;

        canvas.drawCircle(Offset(x, chartHeight + 5), 5, dotPaint);

        final textPainter = TextPainter(
          text: TextSpan(
            text: dayLabel,
            style: const TextStyle(
              color: _ProgressScreenState._muted,
              fontSize: 10,
              fontFamily: 'Outfit',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        textPainter.paint(
          canvas,
          Offset(x - textPainter.width / 2, chartHeight + 18),
        );
      }
      return;
    }

    final values =
        items.map((item) => (item['value'] as num).toDouble()).toList();
    final minValue = values.reduce((a, b) => a < b ? a : b) - 0.4;
    final maxValue = values.reduce((a, b) => a > b ? a : b) + 0.4;
    final range = maxValue - minValue == 0 ? 1 : maxValue - minValue;
    final stepX = size.width / (items.length - 1);

    final points = <Offset>[];
    for (int i = 0; i < items.length; i++) {
      final x = stepX * i;
      final y = chartHeight - ((values[i] - minValue) / range * chartHeight);
      points.add(Offset(x, y + 5));
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final current = points[i];
      final next = points[i + 1];
      final controlX = (current.dx + next.dx) / 2;
      path.cubicTo(controlX, current.dy, controlX, next.dy, next.dx, next.dy);
    }

    final linePaint = Paint()
      ..color = _ProgressScreenState._orange
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final metric = path.computeMetrics().first;
    final animatedPath = metric.extractPath(0, metric.length * progress);
    canvas.drawPath(animatedPath, linePaint);

    final dotPaint = Paint()..color = _ProgressScreenState._orange;
    for (int i = 0; i < points.length; i++) {
      final pointProgress = points.length == 1 ? 1.0 : i / (points.length - 1);
      if (pointProgress <= progress) {
        canvas.drawCircle(points[i], 5, dotPaint);
      }
    }

    for (int i = 0; i < items.length; i++) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: items[i]['day']?.toString() ?? '',
          style: const TextStyle(
            color: _ProgressScreenState._muted,
            fontSize: 10,
            fontFamily: 'Outfit',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        Offset(points[i].dx - textPainter.width / 2, chartHeight + 18),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) {
    return oldDelegate.items != items || oldDelegate.progress != progress;
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.value});

  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final strokeWidth = size.width * 0.11;
    final trackPaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.28)
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final valuePaint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect.deflate(strokeWidth / 2), -1.2, 6.0, false, trackPaint);
    canvas.drawArc(
      rect.deflate(strokeWidth / 2),
      -1.2,
      6.0 * value.clamp(0.0, 1.0),
      false,
      valuePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.value != value;
  }
}
