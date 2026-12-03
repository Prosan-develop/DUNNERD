/// Home dashboard (Phase 2): midnight-blue hero header, 2x2 quick actions,
/// recent projects rail, processing queue preview and storage overview.
/// Pull-to-refresh refreshes both the projects and jobs feeds.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../utils/utils.dart';
import '../../widgets/widgets.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  Future<void> _refreshAll() async {
    await Future.wait([
      ref.read(projectsProvider.notifier).refresh(),
      ref.read(jobsProvider.notifier).refresh(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(projectsProvider);
    final jobs = ref.watch(jobsProvider);
    final storage = ref.watch(storageInfoProvider);

    final projectList = projects.valueOrNull ?? const <Project>[];
    final activeJobs = (jobs.valueOrNull ?? const <Job>[])
        .where((j) => !j.isTerminal)
        .toList();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: SafeArea(
          bottom: false,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              const _HeroHeader(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader('Quick Actions'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _quickActionCard(
                            icon: Icons.translate,
                            accent: AppColors.cyan,
                            title: 'Video Translation',
                            subtitle: 'Dub & subtitle any video into Khmer',
                            route: '/studio/translation',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _quickActionCard(
                            icon: Icons.auto_stories_outlined,
                            accent: AppColors.green,
                            title: 'Story Recap',
                            subtitle: 'Long videos → short Khmer recaps',
                            route: '/studio/recap',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _quickActionCard(
                            icon: Icons.record_voice_over_outlined,
                            accent: AppColors.amber,
                            title: 'AI Voice Generator',
                            subtitle: 'Natural Khmer voice-overs from text',
                            route: '/studio/voice',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _quickActionCard(
                            icon: Icons.subtitles_outlined,
                            accent: AppColors.blue,
                            title: 'Subtitle Generator',
                            subtitle: 'Auto subtitles, review & export',
                            route: '/studio/subtitles',
                          ),
                        ),
                      ],
                    ),
                    SectionHeader(
                      'Recent Projects',
                      trailing: TextButton(
                        onPressed: () => context.go('/projects'),
                        child: const Text('See all'),
                      ),
                    ),
                  ],
                ),
              ),
              _recentProjects(projects, projectList),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader('Processing Queue'),
                    if (activeJobs.isEmpty)
                      const SizedBox(
                        height: 170,
                        width: double.infinity,
                        child: EmptyState(
                          icon: Icons.bolt_outlined,
                          title: 'Nothing processing',
                          subtitle:
                              'Start a translation job and watch its progress here in real time.',
                        ),
                      )
                    else
                      for (final job in activeJobs.take(3))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _queueCard(job),
                        ),
                    const SectionHeader('Storage'),
                    _storageSection(storage),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickActionCard({
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    required String route,
  }) {
    return KiksmaCard(
      onTap: () => context.go(route),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11.5,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _recentProjects(AsyncValue<List<Project>> state, List<Project> list) {
    if (state.isLoading && list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _skeletonCard()),
            const SizedBox(width: 12),
            Expanded(child: _skeletonCard()),
          ],
        ),
      );
    }
    if (list.isEmpty) {
      return const SizedBox(
        height: 230,
        child: EmptyState(
          icon: Icons.folder_open,
          title: 'No projects yet',
          subtitle:
              'Create your first project to start translating videos into Khmer.',
        ),
      );
    }
    return SizedBox(
      height: 150,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: list.length,
        itemBuilder: (context, i) {
          final p = list[i];
          return SizedBox(
            width: 210,
            child: KiksmaCard(
              margin: const EdgeInsets.only(right: 12),
              onTap: () => context.go('/projects/${p.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      StatusChip(
                        p.status.isEmpty ? 'created' : p.status,
                        kind: StatusChip.kindOf(p.status, ''),
                        small: true,
                      ),
                      const Spacer(),
                      Icon(Icons.movie_outlined,
                          size: 13, color: AppColors.textMuted),
                      const SizedBox(width: 4),
                      Text(
                        '${p.videos.length}',
                        style: const TextStyle(
                            color: AppColors.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _skeletonCard() {
    return KiksmaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 120,
            height: 14,
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            height: 10,
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _queueCard(Job job) {
    return KiksmaCard(
      onTap: job.projectId != null
          ? () => context.go('/projects/${job.projectId}')
          : null,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.movie_outlined, size: 16, color: AppColors.cyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  Formatters.jobType(job.type),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              StatusChip(
                job.status,
                kind: StatusChip.kindOf(job.status, job.stage),
                small: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          JobProgressBar(
            progress: job.progress,
            stage: job.stage,
            etaSeconds: job.etaSeconds,
          ),
        ],
      ),
    );
  }

  Widget _storageSection(AsyncValue<StorageInfo> storage) {
    return storage.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      ),
      error: (e, _) => Text(
        'Storage info unavailable — $e',
        style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
      ),
      data: (s) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _storageTile(
              icon: Icons.sd_storage_outlined,
              label: 'Free Space',
              value: s.freeHuman.isEmpty ? '—' : s.freeHuman,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _storageTile(
              icon: Icons.video_library_outlined,
              label: 'Outputs Size',
              value: s.outputsHuman.isEmpty ? '—' : s.outputsHuman,
            ),
          ),
        ],
      ),
    );
  }

  Widget _storageTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return KiksmaCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(icon, color: AppColors.cyan, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: const BoxDecoration(
        gradient: AppColors.gradientHero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            text: const TextSpan(
              children: [
                TextSpan(
                  text: 'KIKSMA',
                  style: TextStyle(
                    color: AppColors.cyan,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                TextSpan(
                  text: ' AI VIDEO STUDIO',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Welcome back — translate videos and craft story recaps in Khmer.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          const ConnectionBanner(),
        ],
      ),
    );
  }
}
