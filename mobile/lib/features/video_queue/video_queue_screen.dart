/// Video Queue (Phase 3): import one or many videos into a single project,
/// then track translate / recap / render jobs with stage progress, ETA and
/// per-job actions (cancel, retry, open project).
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../utils/utils.dart';
import '../../widgets/widgets.dart';

class VideoQueueScreen extends ConsumerStatefulWidget {
  const VideoQueueScreen({super.key});

  @override
  ConsumerState<VideoQueueScreen> createState() => _VideoQueueScreenState();
}

class _VideoQueueScreenState extends ConsumerState<VideoQueueScreen> {
  static const _queueTypes = {'translate', 'recap', 'render'};
  static const _filters = <String, String>{
    'all': 'All',
    AppConstants.statusWaiting: 'Waiting',
    AppConstants.statusProcessing: 'Processing',
    AppConstants.statusCompleted: 'Completed',
    AppConstants.statusFailed: 'Failed',
  };

  String _filter = 'all';

  Future<void> _refreshJobs() => ref.read(jobsProvider.notifier).refresh();

  // ------------------------------------------------------------------ import

  void _openImportSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.panel,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: const Icon(Icons.movie_outlined,
                        color: AppColors.cyan, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'Import videos',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Pick one or more video files. They are uploaded to a new '
                'project named after the first file, ready for translation.',
                style: TextStyle(
                    color: AppColors.textSecondary, fontSize: 13, height: 1.35),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: PrimaryActionButton(
                  label: 'Choose video files',
                  icon: Icons.upload_file,
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _importVideos();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _importVideos() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: true,
      allowCompression: false,
    );
    final picked = (res?.files ?? const <PlatformFile>[])
        .where((f) => f.path != null)
        .toList();
    if (!mounted || picked.isEmpty) return;

    final firstBase = picked.first.name;
    final dot = firstBase.lastIndexOf('.');
    var projectName =
        dot > 0 ? firstBase.substring(0, dot) : firstBase;
    if (projectName.trim().isEmpty) projectName = 'Imported videos';
    if (projectName.length > 120) projectName = projectName.substring(0, 120);

    Project project;
    try {
      project = await ref.read(projectsProvider.notifier).create(projectName);
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
      return;
    }
    if (!mounted) return;

    final api = ref.read(apiProvider);
    final fileName = ValueNotifier<String>(picked.first.name);
    final fileIndex = ValueNotifier<int>(0);
    final fileProgress = ValueNotifier<double>(0);
    final total = picked.length;

    var dialogOpen = false;
    var uploaded = 0;
    try {
      unawaited(showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ListenableBuilder(
          animation: Listenable.merge([fileName, fileIndex, fileProgress]),
          builder: (ctx, _) => AlertDialog(
            title: const Text('Uploading videos'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'File ${fileIndex.value + 1} of $total — ${fileName.value}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textPrimary, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: fileProgress.value,
                    minHeight: 7,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Project: ${project.name}',
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 11.5),
                    ),
                    Text(
                      '${(fileProgress.value * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        color: AppColors.cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ));
      dialogOpen = true;

      for (var i = 0; i < picked.length; i++) {
        final path = picked[i].path!;
        fileName.value = picked[i].name;
        fileIndex.value = i;
        fileProgress.value = 0;

        final f = File(path);
        final isBig = f.existsSync() && f.lengthSync() >= 20 * 1024 * 1024;
        void onProgress(int sent, int sentTotal) {
          if (sentTotal > 0) {
            fileProgress.value = (sent / sentTotal).clamp(0.0, 1.0).toDouble();
          }
        }

        if (isBig) {
          await api.uploadResumable(project.id, path, onProgress: onProgress);
        } else {
          await api.uploadVideo(project.id, path, onProgress: onProgress);
        }
        uploaded++;
      }

      if (!mounted) return;
      if (dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
      }
      await Future.wait([
        ref.read(projectsProvider.notifier).refresh(),
        ref.read(jobsProvider.notifier).refresh(),
      ]);
      if (mounted) {
        showSnack(context,
            'Uploaded $uploaded of $total video${total == 1 ? '' : 's'} to "${project.name}"');
      }
    } catch (e) {
      if (mounted && dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
      }
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      fileName.dispose();
      fileIndex.dispose();
      fileProgress.dispose();
    }
  }

  // -------------------------------------------------------------- job actions

  Future<void> _cancelJob(Job job) async {
    final ok = await confirmDialog(
      context,
      'Cancel job #${job.id}?',
      '"${Formatters.jobType(job.type)}" will stop processing.',
      confirmLabel: 'Cancel job',
      dangerous: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(jobsProvider.notifier).cancel(job.id);
      if (mounted) showSnack(context, 'Job #${job.id} cancelled');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  Future<void> _retryJob(Job job) async {
    try {
      await ref.read(jobsProvider.notifier).retry(job.id);
      if (mounted) showSnack(context, 'Job #${job.id} retried');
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

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Video Translation'),
        actions: [
          IconButton(
            tooltip: 'Import videos',
            icon: const Icon(Icons.upload_file),
            onPressed: _openImportSheet,
          ),
        ],
      ),
      body: Column(
        children: [
          _filterChips(),
          Expanded(child: _queueList()),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: PrimaryActionButton(
                      label: 'Retry Failed',
                      icon: Icons.refresh,
                      onPressed: _retryFailed,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GhostButton(
                      'Refresh',
                      icon: Icons.sync,
                      onPressed: _refreshJobs,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChips() {
    return SizedBox(
      height: 46,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            for (final entry in _filters.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(entry.value),
                  selected: _filter == entry.key,
                  onSelected: (_) => setState(() => _filter = entry.key),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _queueList() {
    return ref.watch(jobsProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 160),
              EmptyState(
                icon: Icons.error_outline,
                title: 'Could not load the queue',
                subtitle: e.toString(),
                action: GhostButton(
                  'Retry',
                  icon: Icons.refresh,
                  onPressed: _refreshJobs,
                ),
              ),
            ],
          ),
          data: (jobs) {
            final filtered = jobs
                .where((j) =>
                    _queueTypes.contains(j.type) &&
                    (_filter == 'all' || j.status == _filter))
                .toList();
            if (filtered.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 120),
                  const SizedBox(
                    height: 280,
                    child: EmptyState(
                      icon: Icons.movie_filter_outlined,
                      title: 'No jobs yet',
                      subtitle:
                          'Import a video to start your first translation job.',
                      action: null,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: PrimaryActionButton(
                      label: 'Import Videos',
                      icon: Icons.upload_file,
                      onPressed: _openImportSheet,
                    ),
                  ),
                ],
              );
            }
            final projects =
                ref.watch(projectsProvider).valueOrNull ?? const <Project>[];
            return RefreshIndicator(
              onRefresh: _refreshJobs,
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) =>
                    _jobCard(filtered[i], _projectName(projects, filtered[i])),
              ),
            );
          },
        );
  }

  String _projectName(List<Project> projects, Job job) {
    if (job.projectId == null) return 'Unlinked job';
    for (final p in projects) {
      if (p.id == job.projectId) return p.name;
    }
    return 'Project #${job.projectId}';
  }

  Widget _jobCard(Job job, String projectName) {
    final failed = job.status == AppConstants.statusFailed;
    final active = job.status == AppConstants.statusWaiting ||
        job.status == AppConstants.statusProcessing;
    final detected = job.artifacts['language_detected'];

    return KiksmaCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.panel,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: const Icon(Icons.movie_outlined,
                    color: AppColors.cyan, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Formatters.jobType(job.type),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$projectName  ·  #${job.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(
                job.status,
                kind: StatusChip.kindOf(job.status, job.stage),
                small: true,
              ),
            ],
          ),
          if (detected != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.language, size: 13, color: AppColors.textMuted),
                const SizedBox(width: 4),
                Text(
                  'Detected: $detected',
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ],
          if (active) ...[
            const SizedBox(height: 10),
            JobProgressBar(
              progress: job.progress,
              stage: job.stage,
              etaSeconds: job.etaSeconds,
            ),
          ],
          if (failed && job.error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              job.error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.red, fontSize: 12),
            ),
          ],
          if (active || failed || job.projectId != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                if (active)
                  GhostButton(
                    'Cancel',
                    icon: Icons.close,
                    color: AppColors.red,
                    onPressed: () => _cancelJob(job),
                  ),
                if (failed)
                  GhostButton(
                    'Retry',
                    icon: Icons.refresh,
                    onPressed: () => _retryJob(job),
                  ),
                if (job.projectId != null)
                  GhostButton(
                    'Open Project',
                    icon: Icons.folder_open,
                    onPressed: () => context.go('/projects/${job.projectId}'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
