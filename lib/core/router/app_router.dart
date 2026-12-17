import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../providers/app_providers.dart';
import '../../screens/auth/new_password_screen.dart';
import '../../screens/auth/auth_screen.dart';
import '../../screens/auth/splash_screen.dart';
import '../../screens/shell/app_shell.dart';
import '../../screens/dashboard/dashboard_screen.dart';
import '../../screens/scorecard/course_select_screen.dart';
import '../../screens/scorecard/course_intel_screen.dart';
import '../../screens/scorecard/scoring_screen.dart';
import '../../screens/scorecard/group_scoring_screen.dart';
import '../../screens/scorecard/group_certification_screen.dart';
import '../../screens/scorecard/add_course_screen.dart';
import '../../screens/scanner/scanner_camera_screen.dart';
import '../../screens/scanner/scanner_processing_screen.dart';
import '../../screens/scanner/scanner_review_screen.dart';
import '../../screens/history/round_detail_screen.dart';
import '../../screens/analytics/analytics_screen.dart';
import '../../screens/practice/practice_range_screen.dart';
import '../../screens/play/play_screen.dart';
import '../../screens/practice/practice_session_screen.dart';
import '../../screens/practice/session_summary_screen.dart';
import '../../screens/practice/practice_analytics_screen.dart';
import '../../screens/rounds/casual_booking_screen.dart';
import '../../screens/profile/profile_screen.dart';
import '../../screens/profile/handicap_screen.dart';
import '../../screens/profile/settings_screen.dart';
import '../../screens/profile/clubs_screen.dart';
import '../../screens/profile/memberships_screen.dart';
import '../../screens/profile/edit_profile_screen.dart';
import '../../screens/profile/profile_photo_screen.dart';
import '../../screens/rounds/tee_times_screen.dart';
import '../../screens/rounds/reciprocal_pass_screen.dart';
import '../../screens/social/friends_screen.dart';
import '../../screens/restaurant/restaurant_screen.dart';
import '../../screens/practice/custom_drill_builder_screen.dart';
import '../../core/theme/app_theme.dart';
import '../../screens/achievements/achievements_gallery_screen.dart';
import '../../screens/social/leaderboard_screen.dart';
import '../../screens/social/group_round_lobby.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../screens/profile/help_screen.dart';
import '../../screens/social/notifications_screen.dart';
import '../../core/cloud/group_sync_service.dart';
import '../../screens/onboarding/onboarding_flow_screen.dart';
import '../../screens/marketplace/coach_public_sessions_screen.dart';
import '../../screens/marketplace/session_booking_screen.dart';
import '../../screens/marketplace/caddie_marketplace_screen.dart';
import '../../screens/marketplace/provider_preview_screen.dart';
import '../../screens/auth/loading_transition_screen.dart';
import '../../screens/rounds/rounds_history_screen.dart';
import '../../widgets/loading_spinner.dart';
import '../../screens/social/player_profile_screen.dart';
import '../../screens/provider/create_session_screen.dart';
import '../../screens/provider/edit_session_screen.dart';
import '../../screens/provider/coach_sessions_screen.dart';
import '../../screens/provider/session_details_screen.dart';
import '../../screens/provider/coach_payment_management_screen.dart';
import '../../screens/provider/coach_students_screen.dart';
import '../../screens/provider/coach_drills_screen.dart';
import '../../screens/provider/coach_drill_builder_screen.dart';
import '../../screens/marketplace/player_session_details_screen.dart';
import '../../screens/competitions/competitions_list_screen.dart';
import '../../screens/competitions/competition_detail_screen.dart';
import '../../screens/competitions/competition_scan_submit_screen.dart';

import '../../core/models/coaching_model.dart';
import 'route_guard.dart';
import '../database/database.dart' as db;

class RouterNotifier extends ChangeNotifier {
  RouterNotifier(Ref ref) {
    // Re-evaluate redirect whenever any input to resolveRedirect changes.
    // resolveRedirect is cheap and returns null when nothing needs to move.
    // Only the parts redirect reads. A refresh rebuilds pushed pages and
    // drops their `extra`, so reacting to every profile edit or token
    // refresh crashed screens that rely on it (edit session, scoring).
    ref.listen(authStateProvider.select((a) => (a.isLoading, a.valueOrNull?.uid)), (_, _) => notifyListeners());
    ref.listen(profileBootstrapProvider, (_, _) => notifyListeners());
    ref.listen(
      userProfileProvider.select((p) => (p.hasValue, p.valueOrNull?.uid, p.valueOrNull?.profileComplete, p.valueOrNull?.role)),
      (_, _) => notifyListeners(),
    );
  }
}

/// Runs once per signed-in user, before the router picks home vs onboarding.
///
/// On a fresh install the local profile doesn't exist until it's pulled from
/// Supabase. The router used to read that empty local state as "incomplete"
/// and send returning users to role selection. This makes sure the local
/// profile exists and reflects the server first.
/// Resolves to the uid it bootstrapped, so the router can tell a finished
/// bootstrap for the current user from a stale one for the previous user.
final profileBootstrapProvider = FutureProvider<String?>((ref) async {
  // Key on the user id only: authStateChanges also fires on token refresh,
  // and re-running this every hour would flash the holding screen.
  final uid = ref.watch(authStateProvider.select((a) => a.valueOrNull?.uid));
  if (uid == null) return null;

  final user = ref.read(authStateProvider).valueOrNull;
  // Retry before giving up: straight after sign-in on a fresh install there
  // is no local profile yet, so a single dropped request would make a
  // returning account look brand new and send it to setup.
  const retryDelays = [Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 4)];
  for (var attempt = 0;; attempt++) {
    try {
      await ref.read(profileServiceProvider).ensureProfile(
            uid,
            displayName: user?.displayName,
            photoUrl: user?.photoUrl,
            email: user?.email,
          );
      break;
    } catch (e) {
      if (attempt == retryDelays.length) {
        // Still offline or Supabase unreachable: carry on with whatever is
        // on disk rather than trapping the user on the holding screen.
        debugPrint('ROUTER: profile bootstrap failed, using local profile: $e');
        break;
      }
      await Future<void>.delayed(retryDelays[attempt]);
    }
  }
  return uid;
});

/// Maps live provider state onto the router's view of the profile. The
/// rules themselves live in deriveProfileState (tested in route_guard_test).
ProfileState _profileState(
  String? uid,
  AsyncValue<String?> bootstrap,
  AsyncValue<db.UserProfile?> profile,
) {
  return deriveProfileState(
    currentUid: uid,
    bootstrapFinished: bootstrap.hasValue || bootstrap.hasError,
    // The provider catches its own failures; an error here still belongs to
    // the current user, so don't hold them on the holding screen forever.
    bootstrapUid: bootstrap.hasError ? uid : bootstrap.valueOrNull,
    profileLoaded: profile.hasValue,
    profileUid: profile.valueOrNull?.uid,
    profileComplete: profile.valueOrNull?.profileComplete ?? false,
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final notifier = RouterNotifier(ref);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: notifier,
    // All routing rules live in route_guard.dart as a pure, unit-tested
    // function (test/route_guard_test.dart). This only gathers live state.
    redirect: (context, state) {
      // Links like scorecaddie://marketplace/provider/<id> arrive with the
      // first path segment as the host; turn them into app paths.
      final link = state.uri;
      if (link.scheme == 'scorecaddie' && link.host.isNotEmpty && link.host != 'login-callback') {
        return Uri(path: '/${link.host}${link.path}', query: link.hasQuery ? link.query : null).toString();
      }
      final authState = ref.read(authStateProvider);
      final profileAsync = ref.read(userProfileProvider);
      return resolveRedirect(
        location: state.matchedLocation,
        authLoading: authState.isLoading,
        isLoggedIn: authState.valueOrNull != null,
        profile: _profileState(
          authState.valueOrNull?.uid,
          ref.read(profileBootstrapProvider),
          profileAsync,
        ),
        role: profileAsync.valueOrNull?.role,
      );
    },
    routes: [
      GoRoute(
        path: '/new-password',
        builder: (context, state) => const NewPasswordScreen(),
      ),
      GoRoute(
        path: '/login-callback',
        builder: (context, state) => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      ),
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        path: '/loading',
        builder: (context, state) => const LoadingTransitionScreen(),
      ),
      GoRoute(
        path: '/select-role',
        builder: (context, state) => const OnboardingFlowScreen(),
      ),
      GoRoute(
        path: '/provider-onboarding',
        builder: (context, state) => const OnboardingFlowScreen(entry: ObEntry.provider),
      ),
      GoRoute(
        path: '/player-onboarding',
        builder: (context, state) => const OnboardingFlowScreen(entry: ObEntry.player),
      ),
      GoRoute(
        path: '/marketplace/provider/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return ProviderPreviewScreen(providerUserId: id);
        },
      ),
      GoRoute(
        path: '/marketplace/coach/:coachId/sessions',
        builder: (context, state) => CoachPublicSessionsScreen(
          coachId: state.pathParameters['coachId']!,
        ),
      ),
      GoRoute(
        path: '/marketplace/coach/:coachId/session/:sessionId/book',
        builder: (context, state) => SessionBookingScreen(
          coachId: state.pathParameters['coachId']!,
          sessionId: state.pathParameters['sessionId']!,
        ),
      ),
      GoRoute(
        path: '/book-tee-time',
        builder: (context, state) => CasualBookingScreen(courseName: state.extra is Map ? (state.extra as Map)['courseName'] as String? : null),
      ),
      GoRoute(
        path: '/restaurant',
        builder: (context, state) => const RestaurantScreen(),
      ),
      // Practice and caddies left the tab bar (five tabs, per the HIG); they
      // open as pages from Play and Club.
      GoRoute(
        path: '/leaderboard',
        builder: (context, state) => const LeaderboardScreen(),
      ),
      GoRoute(
        path: '/competitions-list',
        builder: (context, state) => const CompetitionsListScreen(),
      ),
      GoRoute(
        path: '/range',
        builder: (context, state) => const PracticeRangeScreen(),
      ),
      GoRoute(
        path: '/pros',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return CaddieMarketplaceScreen(initialRole: extra?['role'] as String? ?? 'all');
        },
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/play',
            pageBuilder: (context, state) => const NoTransitionPage(child: PlayScreen()),
          ),
          GoRoute(
            path: '/analytics',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: AnalyticsScreen(),
            ),
          ),
          GoRoute(
            path: '/competitions',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: CompetitionsListScreen(),
            ),
          ),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: ProfileScreen(),
            ),
          ),
          GoRoute(
            path: '/coach/sessions',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: CoachSessionsScreen(),
            ),
          ),
          GoRoute(
            path: '/coach/payments',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: CoachPaymentManagementScreen(),
            ),
          ),
          GoRoute(
            path: '/coach/students',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: CoachStudentsScreen(),
            ),
          ),
          GoRoute(
            path: '/coach/drills',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: CoachDrillsScreen(),
            ),
          ),
        ],

      ),
      GoRoute(
        path: '/achievements',
        builder: (context, state) => const AchievementsGalleryScreen(),
      ),
      GoRoute(
        path: '/competitions/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return CompetitionDetailScreen(competitionId: id, initialTab: state.uri.queryParameters['tab']);
        },
      ),
      GoRoute(
        path: '/competitions/:id/scan/:entryId',
        builder: (context, state) {
          final competitionId = state.pathParameters['id']!;
          final entryId = state.pathParameters['entryId']!;
          return CompetitionScanSubmitScreen(
            competitionId: competitionId,
            entryId: entryId,
          );
        },
      ),
      GoRoute(
        path: '/create-session',
        builder: (context, state) => const CreateSessionScreen(),
      ),
      GoRoute(
        path: '/coach/session/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return SessionDetailsScreen(sessionId: id);
        },
      ),
      GoRoute(
        path: '/coach/session/:id/edit',
        // extra is lost when the router rebuilds (sign-in refresh, sync), so
        // fall back to loading the session by its id.
        builder: (context, state) => EditSessionScreen(
          sessionId: state.pathParameters['id']!,
          session: state.extra is CoachingSession ? state.extra as CoachingSession : null,
        ),
      ),
      GoRoute(
        path: '/coach/payments/record',
        builder: (context, state) => RecordPaymentScreen(enrollmentId: state.uri.queryParameters['enrollment']),
      ),
      GoRoute(
        path: '/coach/student/:id',
        builder: (context, state) => CoachStudentScreen(playerId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/coach/drills/new',
        builder: (context, state) => const CoachDrillBuilderScreen(),
      ),
      GoRoute(
        path: '/coaching/session/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return PlayerSessionDetailsScreen(sessionId: id);
        },
      ),
      GoRoute(
        path: '/practice/session/:id',
        builder: (context, state) {
          final id = int.parse(state.pathParameters['id']!);
          return PracticeSessionScreen(sessionId: id);
        },
      ),
      GoRoute(
        path: '/practice/summary/:id',
        builder: (context, state) {
          final id = int.parse(state.pathParameters['id']!);
          return SessionSummaryScreen(sessionId: id);
        },
      ),
      GoRoute(
        path: '/practice/analytics',
        builder: (context, state) => const PracticeAnalyticsScreen(),
      ),
      GoRoute(
        path: '/practice/drills/new',
        builder: (context, state) => const CustomDrillBuilderScreen(),
      ),
      GoRoute(
        path: '/profile/clubs',
        builder: (context, state) => const MembershipsScreen(),
      ),
      GoRoute(
        path: '/profile/handicap',
        builder: (context, state) => const HandicapScreen(),
      ),
      GoRoute(
        path: '/profile/bag',
        builder: (context, state) => const ClubsScreen(),
      ),
      GoRoute(
        path: '/profile/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/profile/edit',
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: '/profile/photo',
        builder: (context, state) => const ProfilePhotoScreen(),
      ),
      GoRoute(
        path: '/tee-times',
        builder: (context, state) => const TeeTimesScreen(),
      ),
      GoRoute(
        path: '/reciprocal/pass/:id',
        builder: (context, state) => ReciprocalPassScreen(passId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/profile/friends',
        builder: (context, state) => FriendsScreen(addCode: state.uri.queryParameters['add']),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/help',
        builder: (context, state) {
          final role = state.extra as String?;
          return HelpScreen(role: role);
        },
      ),
      GoRoute(
        path: '/select-course',
        builder: (context, state) => CourseSelectScreen(start: state.extra is Map ? (state.extra as Map)['start'] as String? : null),
      ),
      GoRoute(
        path: '/scorecard/intel/:id',
        builder: (context, state) {
          final id = int.parse(state.pathParameters['id']!);
          return CourseIntelScreen(courseId: id);
        },
      ),
      GoRoute(
        path: '/group-scoring',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>;
          return GroupScoringScreen(
            courseId: extra['courseId'] is String ? int.parse(extra['courseId']) : (extra['courseId'] as int),
            groupRoundId: extra['groupRoundId'],
            mode: extra['mode'] ?? 'INDIVIDUAL_DEVICES',
          );
        },
      ),

      GoRoute(
        path: '/scoring',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>;
          if (extra.containsKey('groupRoundId')) {
            return GroupScoringScreen(
              courseId: extra['courseId'] is String ? int.parse(extra['courseId']) : (extra['courseId'] as int),
              groupRoundId: extra['groupRoundId'],
              mode: extra['mode'] ?? 'INDIVIDUAL_DEVICES',
            );
          }
          return ScoringScreen(
            courseId: extra['courseId'],
            holesPlayed: extra['holesPlayed'] ?? 18,
            teeId: extra['teeId'],
            courseHandicap: extra['courseHandicap'] ?? 0,
            markerName: extra['markerName'],
            markerId: extra['markerId'],
          );
        },
      ),
      GoRoute(
        path: '/round/:roundId',
        builder: (context, state) {
          final roundId = int.parse(state.pathParameters['roundId']!);
          return RoundDetailScreen(roundId: roundId);
        },
      ),
      GoRoute(
        path: '/rounds-history',
        builder: (context, state) => const RoundsHistoryScreen(),
      ),
      GoRoute(
        path: '/round/lobby/:id',
        builder: (context, state) => GroupRoundLobbyScreen(roundId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/round/join/:code',
        builder: (context, state) => JoinRoundHandleScreen(roundCode: state.pathParameters['code']!),
      ),
      GoRoute(
        path: '/courses/add',
        builder: (context, state) => const AddCourseScreen(),
      ),
      GoRoute(
        path: '/scanner/camera',
        builder: (context, state) => const ScannerCameraScreen(),
      ),
      GoRoute(
        path: '/scanner/processing',
        builder: (context, state) => const ScannerProcessingScreen(),
      ),
      GoRoute(
        path: '/scanner/review',
        builder: (context, state) => const ScannerReviewScreen(),
      ),
      GoRoute(
        path: '/friend/add/:uid',
        builder: (context, state) {
          final uid = state.pathParameters['uid']!;
          return FriendAddHandleScreen(uid: uid);
        },
      ),
      GoRoute(
        path: '/group/certification/:id',
        builder: (context, state) => GroupCertificationScreen(groupRoundId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/player/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          final name = state.uri.queryParameters['name'];
          return PlayerProfileScreen(userId: id, name: name);
        },
      ),
    ],
  );
});

class JoinRoundHandleScreen extends ConsumerStatefulWidget {
  final String roundCode;
  const JoinRoundHandleScreen({super.key, required this.roundCode});

  @override
  ConsumerState<JoinRoundHandleScreen> createState() => _JoinRoundHandleScreenState();
}

class _JoinRoundHandleScreenState extends ConsumerState<JoinRoundHandleScreen> {
  bool _isProcessing = true;
  String _message = 'Applying to join round...';

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _selectTeeAndJoin());
  }

  Future<void> _selectTeeAndJoin() async {
    final supabase = Supabase.instance.client;
    
    final roundQuery = await supabase.from('GroupRound')
        .select('id, courseId, courseName')
        .eq('roundCode', widget.roundCode.toUpperCase())
        .maybeSingle();
        
    if (roundQuery == null) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _message = 'Round not found or already completed.';
        });
      }
      return;
    }

    final int courseId = int.tryParse(roundQuery['courseId'].toString()) ?? 0;
    final String courseName = roundQuery['courseName'] ?? 'Golf Course';

    if (mounted) {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => _JoinTeeSetupModal(
          courseId: courseId,
          courseName: courseName,
          onTeeSelected: (teeId) async {
            final profile = ref.read(userProfileProvider).valueOrNull;
            final hIndex = profile?.handicap;
            
            final success = await ref.read(groupSyncServiceProvider).joinGroupRound(
              widget.roundCode,
              teeId: teeId,
              handicapBefore: hIndex,
            );
            
            if (sheetContext.mounted) {
              Navigator.pop(sheetContext);
            }
            
            if (success) {
              if (mounted) {
                context.pushReplacement('/round/lobby/${roundQuery['id']}');
              }
            } else {
              if (mounted) {
                setState(() {
                  _isProcessing = false;
                  _message = 'Failed to join round.';
                });
              }
            }
          },
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_isProcessing)
              const LoadingSpinner(size: 80)
            else
              const Icon(LucideIcons.alertCircle, color: Colors.orange, size: 48),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                _message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
            if (!_isProcessing) ...[
              const SizedBox(height: 32),
              TextButton(
                onPressed: () => context.go('/'),
                child: const Text('Back to Home', style: TextStyle(color: AppColors.emerald700, fontWeight: FontWeight.w800)),
              ),
            ]
          ],
        ),
      ),
    );
  }
}

class _JoinTeeSetupModal extends ConsumerStatefulWidget {
  final int courseId;
  final String courseName;
  final Function(int) onTeeSelected;

  const _JoinTeeSetupModal({
    required this.courseId,
    required this.courseName,
    required this.onTeeSelected,
  });

  @override
  ConsumerState<_JoinTeeSetupModal> createState() => _JoinTeeSetupModalState();
}

class _JoinTeeSetupModalState extends ConsumerState<_JoinTeeSetupModal> {
  int? _selectedTeeId;
  bool _isJoining = false;

  @override
  Widget build(BuildContext context) {
    final teesAsync = ref.watch(courseTeesProvider(widget.courseId));

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Join Group Round', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(widget.courseName, style: const TextStyle(color: AppColors.grey500, fontWeight: FontWeight.w600)),
          const SizedBox(height: 32),
          const Text('Select Your Tee Box', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 16),
          teesAsync.when(
            data: (tees) {
              if (tees.isEmpty) return const Text('No tees found for this course.');
              if (_selectedTeeId == null && tees.isNotEmpty) {
                Future.microtask(() => setState(() => _selectedTeeId = tees.first.id));
              }
              return Column(
                children: tees.map((tee) {
                  final isSelected = _selectedTeeId == tee.id;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: InkWell(
                      onTap: () => setState(() => _selectedTeeId = tee.id),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isSelected ? AppColors.grey900 : AppColors.grey50,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: isSelected ? AppColors.grey900 : AppColors.grey200),
                        ),
                        child: Row(
                          children: [
                            Text(tee.name, style: TextStyle(color: isSelected ? Colors.white : AppColors.grey900, fontWeight: FontWeight.w800)),
                            const Spacer(),
                            Text('Rating: ${tee.courseRating}', style: TextStyle(color: isSelected ? Colors.white70 : AppColors.grey500, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
            loading: () => const LoadingSpinner(size: 60),
            error: (e, _) => Text('Error loading tees: $e'),
          ),
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton(
              onPressed: _isJoining || _selectedTeeId == null ? null : () {
                setState(() => _isJoining = true);
                widget.onTeeSelected(_selectedTeeId!);
              },
              style: FilledButton.styleFrom(backgroundColor: AppColors.emerald700, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: _isJoining 
                ? const LoadingSpinner(size: 24)
                : const Text('Confirm & Join', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class FriendAddHandleScreen extends ConsumerStatefulWidget {
  final String uid;
  const FriendAddHandleScreen({super.key, required this.uid});

  @override
  ConsumerState<FriendAddHandleScreen> createState() => _FriendAddHandleScreenState();
}

class _FriendAddHandleScreenState extends ConsumerState<FriendAddHandleScreen> {
  @override
  void initState() {
    super.initState();
    _process();
  }

  // A friend's QR scanned with the phone's own camera opens
  // scorecaddie://friend/add/<code>. Hand it to the same confirm-then-send
  // flow as scanning inside the app, on the friends screen.
  Future<void> _process() async {
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    context.go(Uri(path: '/profile/friends', queryParameters: {'add': widget.uid}).toString());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            LoadingSpinner(size: 80),
          ],
        ),
      ),
    );
  }
}

