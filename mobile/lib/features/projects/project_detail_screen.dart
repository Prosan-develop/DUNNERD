/// Project detail (Phase 2/3): full project header, source video import with
/// upload progress, jobs list with retry/cancel, outputs overview and the
/// subtitle edit / re-render / export actions.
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

/// Loads the full project payload (project + jobs + outputs) from the backend.
final _projectDetailProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int>((ref, id) {
  return ref.watch(apiProvider).getProject(id);
});

class ProjectDetailScreen extends ConsumerStatefulWidget {
  final int projectId;

  const ProjectDetailScreen({super.key, required this.projectId});

  @override
  ConsumerState<ProjectDetailScreen> createState() =>
      _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends ConsumerState<ProjectDetailScreen> {
  void _reload() {
    ref.invalidate(_projectDetailProvider(widget.projectId));
    ref.read(jobsProvider.notifier).refresh();
  }

  // ------------------------------------------------------------------ import

  Future<void> _importVideo() async {
    final res =
        await FilePicker.platform.pickFiles(type: FileType.video, allowCompression: false);
    final files = res?.files;
    if (files == null || files.isEmpty || files.first.path == null) return;
    if (!mounted) return;

    final path = files.first.path!;
    final fileName = files.first.name;
    final api = ref.read(apiProvider);
    final progress = ValueNotifier<double>(0);

    var dialogOpen = false;
    try {
      unawaited(showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (ctx, value, __) => AlertDialog(
            title: const Text('Uploading video'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textPrimary, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: value, minHeight: 7),
                ),
                const SizedBox(height: 8),
                Text(
                  '${(value * 100).toStringAsFixed(1)}%',
                  style: const TextStyle(
                    color: AppColors.cyan,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ));
      dialogOpen = true;

      void onProgress(int sent, int total) {
        if (total > 0) progress.value = (sent / total).clamp(0.0, 1.0).toDouble();
      }

      final isBig =
          File(path).existsSync() && File(path).lengthSync() >= 20 * 1024 * 1024;
      if (isBig) {
        await api.uploadResumable(widget.projectId, path, onProgress: onProgress);
      } else {
        await api.uploadVideo(widget.projectId, path, onProgress: onProgress);
      }
      progress.value = 1;
      if (!mounted) return;
      if (dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
      }
      _reload();
      showSnack(context, '"$fileName" uploaded to project');
    } catch (e) {
      if (mounted && dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
      }
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      progress.dispose();
    }
  }

  // ------------------------------------------------------------------- jobs

  Future<void> _retryJob(Job job) async {
    try {
      await ref.read(apiProvider).retryJob(job.id);
      if (!mounted) return;
      _reload();
      showSnack(context, 'Job #${job.id} retried');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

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
      await ref.read(apiProvider).cancelJob(job.id);
      if (!mounted) return;
      _reload();
      showSnack(context, 'Job #${job.id} cancelled');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  // ------------------------------------------------------------------ delete

  Future<void> _deleteProject() async {
    final ok = await confirmDialog(
      context,
      'Delete this project?',
      'The project and all of its outputs will be permanently removed from the backend.',
      confirmLabel: 'Delete',
      dangerous: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref
          .read(projectsProvider.notifier)
          .delete(widget.projectId, confirm: true);
      if (!mounted) return;
      context.go('/projects');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  // ------------------------------------------------------------------ export

  static const _formatHints = {
    'srt': 'SubRip — most players',
    'vtt': 'WebVTT — web players',
    'ass': 'Advanced SubStation — styled',
    'txt': 'Plain text transcript',
  };

  Future<void> _exportSubtitles() async {
    final fmt = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Export subtitles',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            for (final f in AppConstants.subtitleFormats)
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(
                  f.toUpperCase(),
                  style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600),
                ),
                subtitle: Text(_formatHints[f] ?? ''),
                onTap: () => Navigator.pop(ctx, f),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (fmt == null || !mounted) return;
    try {
      final content =
          await ref.read(apiProvider).exportSubtitles(widget.projectId, fmt);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Subtitles (${fmt.toUpperCase()})'),
          content: SizedBox(
            width: double.maxFinite,
            height: 320,
            child: SingleChildScrollView(
              child: SelectableText(
                content.isEmpty ? '(empty)' : content,
                style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11.5,
                    height: 1.45),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => copyToClipboard(context, content),
              child: const Text('Copy'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(_projectDetailProvider(widget.projectId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Project'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 180),
            EmptyState(
              icon: Icons.error_outline,
              title: 'Could not load project',
              subtitle: e.toString(),
              action: GhostButton(
                'Retry',
                icon: Icons.refresh,
                onPressed: () =>
                    ref.invalidate(_projectDetailProvider(widget.projectId)),
              ),
            ),
          ],
        ),
        data: (raw) => RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              _headerCard(raw),
              const SizedBox(height: 12),
              _actionRow(),
              const SizedBox(height: 4),
              _videoSection(raw),
              _jobsSection(raw),
              _outputsSection(raw),
              const SizedBox(height: 12),
              GhostButton(
                'Delete Project',
                icon: Icons.delete_outline,
                color: AppColors.red,
                onPressed: _deleteProject,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Project _parseProject(Map<String, dynamic> raw) {
    final maybe = raw['project'];
    final json = maybe is Map ? maybe.cast<String, dynamic>() : raw;
    return Project.fromJson(json);
  }

  List<Job> _parseJobs(Map<String, dynamic> raw) {
    final v = raw['jobs'];
    if (v is! List) return [];
    return v
        .whereType<Map>()
        .map((e) => Job.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  List<Map<String, dynamic>> _parseOutputs(Map<String, dynamic> raw) {
    final v = raw['outputs'];
    if (v is! List) return [];
    return v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  Widget _headerCard(Map<String, dynamic> raw) {
    final project = _parseProject(raw);
    final outputs = _parseOutputs(raw);
    final src = AppConstants.supportedLanguages[project.sourceLang] ??
        project.sourceLang;
    final dst = AppConstants.supportedLanguages[project.targetLang] ??
        project.targetLang;

    return KiksmaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  project.name,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(
                project.status.isEmpty ? 'created' : project.status,
                kind: StatusChip.kindOf(project.status, ''),
              ),
            ],
          ),
          if (project.videoTitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              project.videoTitle,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _langBadge(src, AppColors.panel, AppColors.textSecondary),
              const Icon(Icons.arrow_forward,
                  size: 15, color: AppColors.textMuted),
              _langBadge(dst, AppColors.cyan, AppColors.background),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.folder_open,
                      size: 14, color: AppColors.textMuted),
                  const SizedBox(width: 4),
                  Text(
                    '${outputs.length} output${outputs.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _langBadge(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _actionRow() {
    return Row(
      children: [
        Expanded(
          child: GhostButton(
            'Edit Subtitles',
            icon: Icons.edit_outlined,
            onPressed: () =>
                context.go('/subtitles/${widget.projectId}/edit'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GhostButton(
            'Re-render',
            icon: Icons.replay_outlined,
            onPressed: () => context.go('/studio/translation'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GhostButton(
            'Export',
            icon: Icons.ios_share,
            onPressed: _exportSubtitles,
          ),
        ),
      ],
    );
  }

  Widget _videoSection(Map<String, dynamic> raw) {
    final project = _parseProject(raw);
    final video = project.mainVideo;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Source Video'),
        if (video == null)
          KiksmaCard(
            child: Column(
              children: [
                const Icon(Icons.video_file_outlined,
                    size: 44, color: AppColors.textMuted),
                const SizedBox(height: 10),
                const Text(
                  'No video imported yet',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Pick a video file to upload it to this project.',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                PrimaryActionButton(
                  label: 'Import Video',
                  icon: Icons.upload_file,
                  onPressed: _importVideo,
                ),
              ],
            ),
          )
        else
          KiksmaCard(
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.panel,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: const Icon(Icons.movie_outlined,
                      color: AppColors.cyan, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.filename.isEmpty ? 'video.mp4' : video.filename,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          video.sizeHuman,
                          Formatters.duration(video.durationS),
                          video.resolutionLabel,
                        ].where((s) => s.isNotEmpty).join('  ·  '),
                        style: const TextStyle(
                            color: AppColors.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _jobsSection(Map<String, dynamic> raw) {
    final jobs = _parseJobs(raw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Jobs',
          trailing: Text(
            '${jobs.length}',
            style:
                const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ),
        if (jobs.isEmpty)
          const Text(
            'No jobs yet — start a translation from the AI Studio.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          )
        else
          for (final job in jobs)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _jobCard(job),
            ),
      ],
    );
  }

  Widget _jobCard(Job job) {
    final failed = job.status == AppConstants.statusFailed;
    final active =
        job.status == AppConstants.statusWaiting ||
            job.status == AppConstants.statusProcessing;

    return KiksmaCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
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
              const SizedBox(width: 8),
              StatusChip(
                job.status,
                kind: StatusChip.kindOf(job.status, job.stage),
                small: true,
              ),
            ],
          ),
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
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.red, fontSize: 12),
            ),
          ],
          if (active || failed) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (failed)
                  GhostButton(
                    'Retry',
                    icon: Icons.refresh,
                    onPressed: () => _retryJob(job),
                  ),
                if (active) ...[
                  GhostButton(
                    'Cancel',
                    icon: Icons.close,
                    color: AppColors.red,
                    onPressed: () => _cancelJob(job),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _outputsSection(Map<String, dynamic> raw) {
    final outputs = _parseOutputs(raw);
    final project = _parseProject(raw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Outputs',
          trailing: Text(
            '${outputs.length}',
            style:
                const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ),
        if (outputs.isEmpty)
          const Text(
            'No outputs yet — render the project to generate files.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          )
        else ...[
          for (final o in outputs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KiksmaCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.insert_drive_file_outlined,
                        size: 18, color: AppColors.cyan),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        (o['name'] ?? o['filename'] ?? 'output').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: AppColors.textPrimary, fontSize: 13.5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      (o['size_human'] ?? '').toString(),
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.info_outline,
                  size: 14, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Output folder on the backend: ${project.safeFolder}/outputs',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
