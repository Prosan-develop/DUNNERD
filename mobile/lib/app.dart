/// KIKSMA AI VIDEO STUDIO — app root + navigation shell (bottom nav, Phase 2).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/api_management/api_management_screen.dart';
import 'features/history/history_screen.dart';
import 'features/home/home_screen.dart';
import 'features/projects/project_detail_screen.dart';
import 'features/projects/projects_screen.dart';
import 'features/rendering/output_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/story_recap/story_recap_screen.dart';
import 'features/studio/studio_screen.dart';
import 'features/subtitles/subtitle_studio_screen.dart';
import 'features/translation/subtitle_review_screen.dart';
import 'features/video_queue/video_queue_screen.dart';
import 'features/voice_studio/voice_studio_screen.dart';
import 'widgets/widgets.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

class KiksmaApp extends ConsumerWidget {
  const KiksmaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = _buildRouter();
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      routerConfig: router,
    );
  }

  GoRouter _buildRouter() {
    return GoRouter(
      navigatorKey: _rootNavigatorKey,
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(shell: shell),
          branches: [
            // 1. Home
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/home',
                builder: (_, __) => const HomeScreen(),
                routes: [
                  GoRoute(
                    path: 'project/:id',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (_, s) => ProjectDetailScreen(
                        projectId: int.parse(s.pathParameters['id']!)),
                  ),
                ],
              ),
            ]),
            // 2. Projects
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/projects',
                builder: (_, __) => const ProjectsScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (_, s) => ProjectDetailScreen(
                        projectId: int.parse(s.pathParameters['id']!)),
                  ),
                ],
              ),
            ]),
            // 3. AI Studio
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/studio',
                builder: (_, __) => const StudioScreen(),
                routes: [
                  GoRoute(
                    path: 'translation',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (_, __) => const VideoQueueScreen(),
                  ),
                  GoRoute(
                    path: 'recap',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (_, __) => const StoryRecapScreen(),
                  ),
                  GoRoute(
                    path: 'voice',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (_, __) => const VoiceStudioScreen(),
                  ),
                  GoRoute(
                    path: 'subtitles',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (_, s) => SubtitleStudioScreen(
                        projectId: int.tryParse(
                            s.uri.queryParameters['project_id'] ?? '')),
                  ),
                ],
              ),
            ]),
            // 4. History
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/history',
                builder: (_, __) => const HistoryScreen(),
              ),
            ]),
            // 5. Settings
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/settings',
                builder: (_, __) => const SettingsScreen(),
                routes: [
                  GoRoute(
                    path: 'api',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (_, __) => const ApiManagementScreen(),
                  ),
                ],
              ),
            ]),
          ],
        ),
        // Non-tab routes
        GoRoute(
          path: '/output/:projectId',
          parentNavigatorKey: _rootNavigatorKey,
          builder: (_, s) =>
              OutputScreen(projectId: int.parse(s.pathParameters['projectId']!)),
        ),
        GoRoute(
          path: '/subtitles/:projectId/edit',
          parentNavigatorKey: _rootNavigatorKey,
          builder: (_, s) => SubtitleReviewScreen(
              projectId: int.parse(s.pathParameters['projectId']!)),
        ),
      ],
    );
  }
}

class AppShell extends StatelessWidget {
  final StatefulNavigationShell shell;
  const AppShell({super.key, required this.shell});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(
          i,
          initialLocation: i == shell.currentIndex,
        ),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder),
              label: 'Projects'),
          NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome),
              label: 'AI Studio'),
          NavigationDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history),
              label: 'History'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings'),
        ],
      ),
    );
  }
}

/// Small banner used by screens to surface backend connection problems.
class ConnectionBanner extends ConsumerWidget {
  const ConnectionBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    return conn.maybeWhen(
      data: (ok) => ok
          ? const SizedBox.shrink()
          : Material(
              color: AppColors.red,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off, color: Colors.white, size: 15),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Backend offline — set the server URL in Settings',
                        style: TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => GoRouter.of(context).go('/settings'),
                      child: const Text('Fix',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ),
      orElse: () => const SizedBox.shrink(),
    );
  }
}
