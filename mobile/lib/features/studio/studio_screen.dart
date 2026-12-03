/// AI Studio (Phase 2): the four feature entries with live per-type job
/// counters plus queue control (pause / resume / retry failed).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../widgets/widgets.dart';

class _StudioFeature {
  final IconData icon;
  final Color accent;
  final String title;
  final String description;
  final String route;
  final String jobType;

  const _StudioFeature({
    required this.icon,
    required this.accent,
    required this.title,
    required this.description,
    required this.route,
    required this.jobType,
  });
}

const _features = [
  _StudioFeature(
    icon: Icons.translate,
    accent: AppColors.cyan,
    title: 'Video Translation',
    description: 'Translate any video into Khmer with AI dubbing & subtitles.',
    route: '/studio/translation',
    jobType: 'translate',
  ),
  _StudioFeature(
    icon: Icons.auto_stories_outlined,
    accent: AppColors.green,
    title: 'Story Recap',
    description: 'Turn long videos into short, narrated Khmer recaps.',
    route: '/studio/recap',
    jobType: 'recap',
  ),
  _StudioFeature(
    icon: Icons.record_voice_over_outlined,
    accent: AppColors.amber,
    title: 'Khmer Voice Studio',
    description: 'Generate natural Khmer voice-overs from any text.',
    route: '/studio/voice',
    jobType: 'tts',
  ),
  _StudioFeature(
    icon: Icons.subtitles_outlined,
    accent: AppColors.blue,
    title: 'Subtitle Studio',
    description: 'Review, edit and render subtitle tracks.',
    route: '/studio/subtitles',
    jobType: 'render',
  ),
];

class StudioScreen extends ConsumerStatefulWidget {
  const StudioScreen({super.key});

  @override
  ConsumerState<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends ConsumerState<StudioScreen> {
  Future<void> _pauseQueue() async {
    try {
      await ref.read(apiProvider).pauseQueue();
      if (mounted) showSnack(context, 'Queue paused — new jobs will wait');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  Future<void> _resumeQueue() async {
    try {
      await ref.read(apiProvider).resumeQueue();
      if (mounted) showSnack(context, 'Queue resumed');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  Future<void> _retryFailed() async {
    try {
      await ref.read(jobsProvider.notifier).retryFailed();
      if (mounted) showSnack(context, 'Failed jobs queued for retry');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final jobs = ref.watch(jobsProvider).valueOrNull ?? const <Job>[];

    int activeOf(String type) =>
        jobs.where((j) => j.type == type && !j.isTerminal).length;

    return Scaffold(
      appBar: AppBar(title: const Text('AI Studio')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(jobsProvider.notifier).refresh(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            for (final f in _features)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _featureCard(f, activeOf(f.jobType)),
              ),
            const SectionHeader(
              'Queue Control',
              subtitle: 'Manage the backend processing queue',
            ),
            Row(
              children: [
                Expanded(
                  child: GhostButton(
                    'Pause',
                    icon: Icons.pause,
                    onPressed: _pauseQueue,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GhostButton(
                    'Resume',
                    icon: Icons.play_arrow,
                    onPressed: _resumeQueue,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GhostButton(
                    'Retry Failed',
                    icon: Icons.refresh,
                    onPressed: _retryFailed,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _featureCard(_StudioFeature f, int activeCount) {
    return KiksmaCard(
      onTap: () => context.go(f.route),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Icon(f.icon, color: f.accent, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  f.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  activeCount == 0 ? 'No active jobs' : '$activeCount running',
                  style: const TextStyle(
                    color: AppColors.cyan,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right, color: AppColors.textMuted),
        ],
      ),
    );
  }
}
