import 'package:best_u/services/notification_service.dart';
import 'package:best_u/services/nutrition_repository.dart';
import 'package:best_u/services/promotion_service.dart';
import 'package:best_u/constants/coach_contacts.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'dart:convert';
import 'dart:io';
import 'package:best_u/constant/app_theme_color.dart';
import 'package:best_u/services/api_service.dart';
import 'package:best_u/view/auth_screens/auth_services.dart';
import 'package:best_u/view/home_screen/edit_profile_screen.dart';
import 'package:best_u/view/home_screen/widgets/weight_update_modal.dart';
import 'package:best_u/view/widgets/app_bounce_animation.dart';
import 'package:best_u/view/widgets/pro_access_modal.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:best_u/services/entitlement_service.dart';
import 'package:best_u/view/registration_screen/subscription_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final AuthService _authService = AuthService();
  Map<String, dynamic>? _profile;
  bool _isLoading = true;
  bool _soundEffectsEnabled = true;
  String? _imagePath;

  @override
  void initState() {
    super.initState();
    _fetchProfile();
    _loadLocalImage();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _soundEffectsEnabled = prefs.getBool('soundEffectsEnabled') ?? true;
    });
  }

  Future<void> _updateSoundEffects(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('soundEffectsEnabled', value);
    if (!mounted) return;
    setState(() {
      _soundEffectsEnabled = value;
    });
  }

  Future<void> _fetchProfile() async {
    try {
      final apiService = ApiService();
      final response = await apiService.getProfile();
      if (response.statusCode == 200) {
        if (!mounted) return;
        setState(() {
          _profile = jsonDecode(response.body)['data'];
          _isLoading = false;
        });
      } else {
        if (!mounted) return;
        setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint("Error fetching profile: $e");
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _loadLocalImage() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'default';
    setState(() {
      _imagePath = prefs.getString('profile_image_path_$uid');
    });
  }

  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (BuildContext dialogContext) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF151515),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Logout Icon
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.logout_rounded,
                    color: AppColors.primary,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 24),
                // Text titles
                const Text(
                  'Log Out',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Are you sure you want to log out of your account?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 32),
                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: AppBounceAnimation(
                        onTap: () => Navigator.pop(dialogContext),
                        child: Container(
                          height: 50,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.1),
                              width: 1,
                            ),
                          ),
                          child: const Center(
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppBounceAnimation(
                        onTap: () {
                          Navigator.pop(dialogContext); // Close dialog
                          _authService.logout();
                          Navigator.pushReplacementNamed(context, '/login');
                        },
                        child: Container(
                          height: 50,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withValues(alpha: 0.2),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Text(
                              'Log Out',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                color: Color(0xFF151515),
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showDeleteAccountDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (BuildContext dialogContext) {
        bool isDeleting = false;
        return StatefulBuilder(builder: (context, setState) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 24),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF151515),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Delete Icon
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.redAccent,
                      size: 32,
                    ),
                  ),
                  const SizedBox(height: 24),
                  // Text titles
                  const Text(
                    'Delete Account?',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Are you sure you want to delete your account? This action is permanent and cannot be undone.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 32),
                  // Action Buttons
                  isDeleting
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Colors.redAccent,
                          ),
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: AppBounceAnimation(
                                onTap: () => Navigator.pop(dialogContext),
                                child: Container(
                                  height: 50,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.1),
                                      width: 1,
                                    ),
                                  ),
                                  child: const Center(
                                    child: Text(
                                      'Cancel',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: AppBounceAnimation(
                                onTap: () async {
                                  setState(() {
                                    isDeleting = true;
                                  });
                                  try {
                                    final user =
                                        FirebaseAuth.instance.currentUser;
                                    if (user != null) {
                                      await ApiService()
                                          .deleteUserAccountAndData()
                                          .timeout(const Duration(seconds: 15));
                                    }
                                    if (dialogContext.mounted) {
                                      Navigator.pop(
                                          dialogContext); // Close dialog
                                    }

                                    if (context.mounted) {
                                      _authService.logout();
                                      Navigator.pushReplacementNamed(
                                          context, '/login');
                                    }
                                  } on FirebaseAuthException catch (e) {
                                    if (dialogContext.mounted) {
                                      Navigator.pop(dialogContext);
                                    }

                                    if (context.mounted) {
                                      if (e.code == 'requires-recent-login') {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                                'Please log out and log back in before deleting your account.'),
                                            backgroundColor: Colors.redAccent,
                                          ),
                                        );
                                      } else {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content:
                                                Text('Error: ${e.message}'),
                                            backgroundColor: Colors.redAccent,
                                          ),
                                        );
                                      }
                                    }
                                  } catch (e) {
                                    if (dialogContext.mounted) {
                                      Navigator.pop(dialogContext);
                                    }

                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content:
                                              Text('An error occurred: $e'),
                                          backgroundColor: Colors.redAccent,
                                        ),
                                      );
                                    }
                                  }
                                },
                                child: Container(
                                  height: 50,
                                  decoration: BoxDecoration(
                                    color: Colors.redAccent,
                                    borderRadius: BorderRadius.circular(16),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.redAccent
                                            .withValues(alpha: 0.2),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: const Center(
                                    child: Text(
                                      'Delete',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ],
              ),
            ),
          );
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      _profile = {
        'name': 'John Doe',
        'goal': 'Gain Strength',
        'experienceLevel': 'Intermediate',
        'age': 28,
        'weight': 78.5,
        'bmi': '22.5',
      };
    }

    if (!_isLoading && _profile == null) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Text(
            "User data not found",
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }

    final String name = _profile!['name'] ?? 'User';
    final String goal = _profile!['goal'] ?? 'No goal set';
    final String experience = _profile!['experienceLevel'] ?? 'Beginner';
    final String age = _profile!['age']?.toString() ?? '24';
    final String weight = _profile!['weight']?.toString() ?? '65';
    final String bmi = _profile!['bmi']?.toString() ?? 'Not set';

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
              onRefresh: _fetchProfile,
              color: AppColors.primary,
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    const Text(
                      'Profile',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Manage your account settings',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        color: AppColors.primary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // User Info Card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFFC6934A).withValues(alpha: 0.15),
                            const Color(0xFF151515),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: const Color(0xFFC6934A).withValues(alpha: 0.1),
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.primary,
                                    width: 2,
                                  ),
                                  color: const Color(0xFF151515),
                                ),
                                child: ClipOval(
                                  child: _imagePath != null
                                      ? Image.file(
                                          File(_imagePath!),
                                          fit: BoxFit.cover,
                                        )
                                      : const Icon(
                                          Icons.person_outline_rounded,
                                          color: AppColors.primary,
                                          size: 40,
                                        ),
                                ),
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        color: Colors.white,
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      '$experience • $goal',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        color: AppColors.primary.withValues(
                                          alpha: 0.8,
                                        ),
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 32),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _buildStatItem('Age', age),
                              _buildVerticalDivider(),
                              _buildStatItem('Weight', '$weight kg'),
                              _buildVerticalDivider(),
                              _buildStatItem('BMI', bmi),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 40),

                    // PROFILE Section
                    _buildSectionLabel('PROFILE'),
                    _buildMenuCard(
                      icon: Icons.person_outline_rounded,
                      title: 'Edit Profile',
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const EditProfileScreen(),
                          ),
                        );
                        _fetchProfile();
                        _loadLocalImage();
                      },
                    ),
                    _buildMenuCard(
                      icon: Icons.monitor_weight_outlined,
                      title: 'Update Weight',
                      trailing: Text(
                        '$weight kg',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          color: AppColors.primary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onTap: () async {
                        await WeightUpdateModal.show(context, weight);
                        _fetchProfile();
                      },
                    ),

                    const SizedBox(height: 32),
                    // APP SETTINGS Section
                    _buildSectionLabel('APP SETTINGS'),
                    _buildSwitchCard(
                      icon: Icons.notifications_none_rounded,
                      title: 'Notifications',
                      value: _profile?['notificationsEnabled'] != false,
                      onChanged: (v) async {
                        try {
                          await NotificationService.instance
                              .setRemindersEnabled(v);
                          await ApiService()
                              .updateProfile({'notificationsEnabled': v});
                          final repo = NutritionRepository();
                          try {
                            await repo.scheduleDailyCheckIns(
                                await repo.getSavedLevel());
                          } finally {
                            repo.dispose();
                          }
                          if (mounted) {
                            setState(
                                () => _profile?['notificationsEnabled'] = v);
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('Could not update reminders.')));
                          }
                        }
                      },
                    ),
                    _buildSwitchCard(
                      icon: Icons.volume_up_outlined,
                      title: 'Sound Effects',
                      subtitle: 'Celebration sounds',
                      value: _soundEffectsEnabled,
                      onChanged: _updateSoundEffects,
                    ),

                    const SizedBox(height: 32),
                    // SUBSCRIPTION Section
                    _buildSectionLabel('SUBSCRIPTION & ACCESS'),
                    _buildMenuCard(
                      icon: Icons.support_agent_rounded,
                      title: 'Contact Coach',
                      subtitle: 'Personal coaching on WhatsApp or Messenger',
                      onTap: _showCoachContactOptions,
                    ),
                    _buildMenuCard(
                        icon: Icons.redeem,
                        title: 'Redeem a keyword',
                        onTap: _redeemPromotion),
                    AnimatedBuilder(
                      animation: EntitlementService(),
                      builder: (context, _) {
                        final entitlement = EntitlementService();
                        String subtitle;
                        if (entitlement.isVerified) {
                          subtitle = 'Best-U Pro • Complimentary Active ✓';
                        } else if (entitlement.isPending) {
                          subtitle = 'Verification Request In Review ⏳';
                        } else if (entitlement.isRejected) {
                          subtitle = 'Verification Action Required ⚠️';
                        } else {
                          subtitle = 'Claim Free Student / Gym Access 🎓';
                        }

                        return _buildMenuCard(
                          icon: Icons.workspace_premium_outlined,
                          title: 'Membership & Verification',
                          subtitle: subtitle,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const SubscriptionScreen(),
                              ),
                            );
                          },
                        );
                      },
                    ),

                    const SizedBox(height: 32),
                    // COMMUNITY Section
                    _buildSectionLabel('COMMUNITY & SOCIAL'),
                    _buildMenuCard(
                      icon: Icons.public_rounded,
                      title: 'Best-U Facebook Community',
                      subtitle: 'facebook.com/bestuinfo',
                      onTap: () async {
                        final uri =
                            Uri.parse('https://www.facebook.com/bestuinfo');
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(uri,
                              mode: LaunchMode.externalApplication);
                        }
                      },
                    ),

                    const SizedBox(height: 40),
                    // Log Out Button
                    AppBounceAnimation(
                      onTap: () => _showLogoutDialog(context),
                      child: Container(
                        width: double.infinity,
                        height: 56,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.5),
                            width: 1.5,
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.logout_rounded,
                              color: AppColors.primary,
                              size: 20,
                            ),
                            SizedBox(width: 12),
                            Text(
                              'Log Out',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                color: AppColors.primary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Delete Account Button
                    AppBounceAnimation(
                      onTap: () => _showDeleteAccountDialog(context),
                      child: Container(
                        width: double.infinity,
                        height: 56,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.5),
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Delete Account',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                color: Colors.redAccent.withValues(alpha: 0.9),
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),
                    Center(
                      child: Column(
                        children: [
                          Text(
                            'Best-U Version 1.0.0',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              color: Colors.white.withValues(alpha: 0.2),
                              fontSize: 11,
                            ),
                          ),
                          Text(
                            '© 2026 Best-U Fitness',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              color: Colors.white.withValues(alpha: 0.2),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
          ),
        ));
  }

  Future<void> _redeemPromotion() async {
    var isRedeeming = false;
    var redeemedCode = '';
    var inlineError = '';
    var enteredCode = '';
    var alreadyRedeemed = false;

    final redeemed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> submit() async {
            final code = enteredCode.trim().toLowerCase();
            if (code.isEmpty || isRedeeming) return;
            setDialogState(() {
              isRedeeming = true;
              inlineError = '';
            });
            try {
              alreadyRedeemed = await PromotionService().redeem(code);
              redeemedCode = code;
              if (dialogContext.mounted) {
                Navigator.pop(dialogContext, true);
              }
            } on FirebaseFunctionsException catch (error) {
              final message = switch (error.code) {
                'invalid-argument' =>
                  'That keyword was not recognized. Check the spelling and try again.',
                'failed-precondition' when code == 'church' =>
                  'That offer is not available yet.',
                'unauthenticated' => 'Please sign in to redeem a keyword.',
                _ => 'We could not redeem that keyword. Please try again.',
              };
              if (dialogContext.mounted) {
                setDialogState(() {
                  inlineError = message;
                  isRedeeming = false;
                });
              }
            } catch (_) {
              if (dialogContext.mounted) {
                setDialogState(() {
                  inlineError = 'Something went wrong. Please try again.';
                  isRedeeming = false;
                });
              }
            }
          }

          return Dialog(
            backgroundColor: const Color(0xFF141414),
            insetPadding: const EdgeInsets.symmetric(horizontal: 24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.primary.withValues(alpha: 0.14),
                        ),
                        child: const Icon(Icons.card_giftcard_rounded,
                            color: AppColors.primary, size: 29),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Center(
                      child: Text(
                        'Redeem a keyword',
                        style: TextStyle(
                          color: Colors.white,
                          fontFamily: 'Outfit',
                          fontSize: 23,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      'Enter your offer code to unlock access to Best-U Pro.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.64),
                        fontFamily: 'Outfit',
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.24)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.stars_rounded,
                              color: AppColors.primary, size: 22),
                          SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('GOD',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontFamily: 'Outfit',
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.1,
                                    )),
                                SizedBox(height: 2),
                                Text('Get the full plan for \$5 per week',
                                    style: TextStyle(
                                      color: AppColors.primary,
                                      fontFamily: 'Outfit',
                                      fontSize: 12,
                                    )),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 17),
                    Text(
                      'Use COOLHAND for free access, or GOD for the \$5 weekly offer.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.48),
                        fontFamily: 'Outfit',
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      autofocus: true,
                      enabled: !isRedeeming,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      onChanged: (value) => setDialogState(() {
                        enteredCode = value;
                        inlineError = '';
                      }),
                      onSubmitted: (value) {
                        enteredCode = value;
                        submit();
                      },
                      style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'Outfit',
                          fontSize: 16,
                          letterSpacing: 0.5),
                      decoration: InputDecoration(
                        labelText: 'Keyword',
                        hintText: 'Enter your keyword',
                        prefixIcon: const Icon(Icons.key_rounded, size: 20),
                        filled: true,
                        fillColor: const Color(0xFF202020),
                        labelStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.62)),
                        hintStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.35)),
                        prefixIconColor: AppColors.primary,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                              color: AppColors.primary, width: 1.4),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 15),
                      ),
                    ),
                    if (inlineError.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(inlineError,
                          style: const TextStyle(
                              color: Color(0xFFFF8A80),
                              fontFamily: 'Outfit',
                              fontSize: 12)),
                    ],
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: isRedeeming
                                ? null
                                : () => Navigator.pop(dialogContext, false),
                            style: TextButton.styleFrom(
                              foregroundColor:
                                  Colors.white.withValues(alpha: 0.72),
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                            child: const Text('Cancel',
                                style: TextStyle(fontFamily: 'Outfit')),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: enteredCode.trim().isEmpty || isRedeeming
                                ? null
                                : submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.black,
                              disabledBackgroundColor:
                                  AppColors.primary.withValues(alpha: 0.35),
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                            child: isRedeeming
                                ? const SizedBox(
                                    width: 19,
                                    height: 19,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.black),
                                  )
                                : const Text('Redeem',
                                    style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (redeemed != true) return;
    try {
      await EntitlementService().refreshStatus();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(alreadyRedeemed
              ? 'You have already redeemed this keyword. Your access is active.'
              : redeemedCode == 'coolhand' || redeemedCode == 'godbless'
                  ? 'Free lifetime Best-U Pro access unlocked!'
                  : redeemedCode == 'god'
                      ? 'GOD applied: your weekly price is now \$5.'
                      : 'Keyword redeemed.'),
        ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(alreadyRedeemed
              ? 'You have already redeemed this keyword. Access status could not refresh.'
              : 'Keyword redeemed, but access status could not refresh.'),
        ));
      }
    }
  }

  Future<void> _showCoachContactOptions() async {
    final hasAccess = await ProAccessModal.checkAccess(
      context,
      featureName: 'Personal Coaching',
    );
    if (!hasAccess || !mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF14171A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Contact Coach',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Choose where you want to message your coach.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 20),
              _coachContactOption(
                context: sheetContext,
                icon: Icons.phone_rounded,
                title: 'WhatsApp',
                subtitle: coachWhatsAppUri == null
                    ? 'Coach number not configured yet'
                    : 'Open a private WhatsApp chat',
                color: const Color(0xFF25D366),
                uri: coachWhatsAppUri,
              ),
              const SizedBox(height: 10),
              _coachContactOption(
                context: sheetContext,
                icon: Icons.chat_bubble_rounded,
                title: 'Messenger',
                subtitle: 'Message Best-U on Facebook Messenger',
                color: const Color(0xFF168AFF),
                uri: Uri.parse(coachMessengerUrl),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coachContactOption({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required Uri? uri,
  }) =>
      ListTile(
        enabled: uri != null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        tileColor: const Color(0xFF202427),
        leading: Icon(icon, color: color, size: 28),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.white60)),
        onTap: uri == null
            ? null
            : () async {
                Navigator.pop(context);
                final launched = await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                );
                if (!launched && mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(content: Text('Could not open this app.')),
                  );
                }
              },
      );

  Widget _buildSectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 12),
      child: Text(
        label,
        style: const TextStyle(
          fontFamily: 'Outfit',
          color: AppColors.primary,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildMenuCard({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return AppBounceAnimation(
      onTap: onTap,
      scaleFactor: 0.97,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF151515),
          borderRadius: BorderRadius.circular(20),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 4,
          ),
          leading: Icon(icon, color: AppColors.primary, size: 22),
          title: Text(
            title,
            style: const TextStyle(
              fontFamily: 'Outfit',
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: subtitle != null
              ? Text(
                  subtitle,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    color: Colors.white38,
                    fontSize: 12,
                  ),
                )
              : null,
          trailing: trailing ??
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white24,
                size: 24,
              ),
        ),
      ),
    );
  }

  Widget _buildSwitchCard({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF151515),
        borderRadius: BorderRadius.circular(20),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        leading: Icon(icon, color: AppColors.primary, size: 22),
        title: Text(
          title,
          style: const TextStyle(
            fontFamily: 'Outfit',
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: subtitle != null
            ? Text(
                subtitle,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  color: Color(0xFFC6934A),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              )
            : null,
        trailing: CupertinoSwitch(
          activeTrackColor: AppColors.primary,
          value: value,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildStatItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Outfit',
            color: Colors.white38,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontFamily: 'Outfit',
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _buildVerticalDivider() {
    return Container(
      width: 1,
      height: 30,
      color: Colors.white.withValues(alpha: 0.05),
    );
  }
}
