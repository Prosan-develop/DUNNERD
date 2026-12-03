/// Phase 8 — Story Recap studio: configure, launch, track and edit recap scripts.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../widgets/widgets.dart';

/// Recap script for a project — `null` while no recap has been generated yet.
final recapScriptProvider = FutureProvider.autoDispose.family<RecapScript?, int>(
    (ref, pid) => ref.watch(apiProvider).getRecapScript(pid));

class StoryRecapScreen extends ConsumerStatefulWidget {
  const StoryRecapScreen({super.key});

  @override
  ConsumerState<StoryRecapScreen> createState() => _StoryRecapScreenState();
}

class _StoryRecapScreenState extends ConsumerState<StoryRecapScreen> {
  int? _projectId;
  String _style = AppConstants.recapStyles.keys.first;
  String _length = 'medium';
  double _customMinutes = 3;
  String _gender = 'auto';
  double _speed = 1.0;
  bool _starting = false;
  int? _regenIndex;
  final Map<int, String> _pending = {};
  Set<int> _completedRecapIds = {};

  @override
  Widget build(BuildContext context) {
    final projectsAsync = ref.watch(projectsProvider);
    final projects = projectsAsync.valueOrNull ?? const <Project>[];

    // Keep the selector valid as the project list changes.
    if (_projectId != null && !projects.any((p) => p.id == _projectId)) {
      _projectId = projects.isEmpty ? null : projects.first.id;
    } else if (_projectId == null && projects.isNotEmpty) {
      _projectId = projects.first.id;
    }

    final jobsAsync = ref.watch(jobsProvider);
    final jobs = jobsAsync.valueOrNull ?? const <Job>[];

    // When a recap job for the selected project completes, reload the script.
    ref.listen<AsyncValue<List<Job>>>(jobsProvider, (prev, next) {
      final list = next.valueOrNull;
      if (list == null || _projectId == null) return;
      final pid = _projectId!;
      final done = list
          .where((j) =>
              j.type == 'recap' &&
              j.projectId == pid &&
              j.status == AppConstants.statusCompleted)
          .map((j) => j.id)
          .toSet();
      if (!_completedRecapIds.containsAll(done)) {
        setState(() => _completedRecapIds = done);
        _pending.clear();
        ref.invalidate(recapScriptProvider(pid));
      }
    });

    Project? project;
    for (final p in projects) {
      if (p.id == _projectId) {
        project = p;
        break;
      }
    }

    final recapJobs = _projectId == null
        ? const <Job>[]
        : jobs
            .where((j) => j.type == 'recap' && j.projectId == _projectId)
            .toList();

    final scriptAsync =
        _projectId == null ? null : ref.watch(recapScriptProvider(_projectId!));

    return Scaffold(
      appBar: AppBar(title: const Text('Story Recap')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // ------------------------------------------------ project selector
          SectionHeader('Project',
              subtitle: 'The first imported video is used as the source'),
          KiksmaCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (projectsAsync.isLoading && projects.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (projects.isEmpty)
                  const Text('No projects yet — create one in the Projects tab.',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 13))
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: AppColors.panel,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: DropdownButton<int?>(
                      value: projects.any((p) => p.id == _projectId)
                          ? _projectId
                          : null,
                      hint: const Text('Select a project'),
                      isExpanded: true,
                      dropdownColor: AppColors.surface,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final p in projects)
                          DropdownMenuItem<int?>(
                              value: p.id,
                              child: Text(p.name,
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _projectId = v),
                    ),
                  ),
                if (project != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.movie_outlined,
                          size: 17, color: AppColors.textMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          project.mainVideo == null
                              ? 'No video imported yet'
                              : 'Source: ${project.mainVideo!.filename}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.textSecondary, fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (project != null && project.mainVideo == null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.amber.withValues(alpha: 0.4)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      color: AppColors.amber, size: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'This project has no video yet. Import one in the Projects tab first.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // ----------------------------------------------------- config card
          SectionHeader('Recap Configuration'),
          KiksmaCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownSetting<String>(
                  title: 'Recap Style',
                  value: _style,
                  options: AppConstants.recapStyles,
                  onChanged: (v) =>
                      setState(() => _style = v ?? _style),
                ),
                const SizedBox(height: 12),
                DropdownSetting<String>(
                  title: 'Recap Length',
                  value: _length,
                  options: AppConstants.recapLengths,
                  onChanged: (v) => setState(() => _length = v ?? _length),
                ),
                if (_length == 'custom') ...[
                  const SizedBox(height: 6),
                  LabeledSlider(
                    title: 'Custom Minutes',
                    value: _customMinutes,
                    min: 1,
                    max: 10,
                    divisions: 9,
                    display: (v) => '${v.toStringAsFixed(0)} min',
                    onChanged: (v) =>
                        setState(() => _customMinutes = v),
                  ),
                ],
                const SizedBox(height: 6),
                DropdownSetting<String>(
                  title: 'Narrator Voice',
                  value: _gender,
                  options: AppConstants.voiceGenders,
                  onChanged: (v) => setState(() => _gender = v ?? _gender),
                ),
                const SizedBox(height: 6),
                LabeledSlider(
                  title: 'Speaking Speed',
                  value: _speed,
                  min: 0.75,
                  max: 1.5,
                  divisions: 15,
                  display: (v) => '${v.toStringAsFixed(2)}x',
                  onChanged: (v) => setState(() => _speed = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrimaryActionButton(
            label: _starting ? 'Starting…' : 'Generate Story Recap',
            icon: Icons.auto_stories,
            onPressed: _starting ? null : _start,
            expanded: true,
          ),

          // ------------------------------------------------------- recap jobs
          if (recapJobs.isNotEmpty) ...[
            SectionHeader('Recap Jobs',
                subtitle: '${recapJobs.length} for this project'),
            for (final job in recapJobs) _jobCard(job),
          ],

          // ---------------------------------------------------- recap script
          if (scriptAsync != null) ...[
            SectionHeader('Recap Script',
                subtitle: 'Edit or regenerate any paragraph'),
            scriptAsync.when(
              data: (script) {
                if (script == null) {
                  if (recapJobs.isEmpty) {
                    return EmptyState(
                      icon: Icons.auto_stories,
                      title: 'No story recap yet',
                      subtitle:
                          'Pick a project, tune the configuration above and generate your first recap script.',
                    );
                  }
                  return const SizedBox.shrink();
                }
                return _scriptView(script);
              },
              loading: () => const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Column(
                children: [
                  Text('Failed to load script: $e',
                      style:
                          const TextStyle(color: AppColors.red, fontSize: 13)),
                  const SizedBox(height: 10),
                  GhostButton(
                    'Retry',
                    icon: Icons.refresh,
                    onPressed: () =>
                        ref.invalidate(recapScriptProvider(_projectId!)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ============================================================== actions

  Future<void> _start() async {
    final pid = _projectId;
    if (pid == null) {
      showSnack(context, 'Select a project first', error: true);
      return;
    }
    Project? project;
    final projects = ref.read(projectsProvider).valueOrNull ?? const <Project>[];
    for (final p in projects) {
      if (p.id == pid) {
        project = p;
        break;
      }
    }
    if (project == null || project.mainVideo == null) {
      showSnack(context, 'This project has no video. Import one in Projects first.',
          error: true);
      return;
    }
    setState(() => _starting = true);
    try {
      final job = await ref.read(jobsProvider.notifier).startRecap({
        'project_id': pid,
        'recap_style': _style,
        'recap_length': _length,
        'recap_custom_minutes': _customMinutes,
        'target_lang': 'km',
        'narrator_voice_id': '',
        'narrator_gender': _gender,
        'speaking_speed': _speed,
      });
      showSnack(context, 'Recap job #${job.id} started');
    } on ApiException catch (e) {
      showSnack(context, e.message, error: true);
    } catch (e) {
      showSnack(context, 'Could not start recap: $e', error: true);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _cancel(int jobId) async {
    try {
      await ref.read(jobsProvider.notifier).cancel(jobId);
      if (mounted) showSnack(context, 'Job #$jobId cancelled');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _editParagraph(int index, String current) async {
    final pid = _projectId;
    if (pid == null) return;
    final ctrl = TextEditingController(text: current);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Paragraph ${index + 1}'),
        content: TextField(
          controller: ctrl,
          maxLines: 7,
          autofocus: true,
          style: AppTheme.khmer(),
          decoration: const InputDecoration(
              labelText: 'Paragraph text', alignLabelWithHint: true),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    final text = ctrl.text.trim();
    ctrl.dispose();
    if (saved != true || text.isEmpty) return;
    try {
      await ref.read(apiProvider).updateRecapParagraph(pid, index, text);
      if (!mounted) return;
      setState(() => _pending[index] = text);
      ref.invalidate(recapScriptProvider(pid));
      showSnack(context, 'Paragraph ${index + 1} saved');
    } on ApiException catch (e) {
      showSnack(context, e.message, error: true);
    } catch (e) {
      showSnack(context, 'Save failed: $e', error: true);
    }
  }

  Future<void> _regenerate(int index) async {
    final pid = _projectId;
    if (pid == null) return;
    setState(() => _regenIndex = index);
    try {
      final text = await ref.read(apiProvider).regenerateRecapParagraph(pid, index);
      if (!mounted) return;
      setState(() {
        _pending[index] = text;
        _regenIndex = null;
      });
      ref.invalidate(recapScriptProvider(pid));
      showSnack(context, 'Paragraph ${index + 1} regenerated');
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _regenIndex = null);
        showSnack(context, e.message, error: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _regenIndex = null);
        showSnack(context, 'Regeneration failed: $e', error: true);
      }
    }
  }

  // ============================================================== widgets

  Widget _jobCard(Job job) {
    return KiksmaCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_stories,
                  size: 18, color: AppColors.cyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Recap Job · #${job.id}',
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700)),
              ),
              StatusChip(job.status,
                  kind: StatusChip.kindOf(job.status, job.stage), small: true),
              if (!job.isTerminal)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  color: AppColors.red,
                  tooltip: 'Cancel job',
                  onPressed: () => _cancel(job.id),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (!job.isTerminal)
            JobProgressBar(
                progress: job.progress,
                stage: job.stage,
                etaSeconds: job.etaSeconds)
          else if (job.status == AppConstants.statusFailed &&
              job.error.isNotEmpty)
            Text(job.error,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.red, fontSize: 12.5)),
        ],
      ),
    );
  }

  Widget _scriptView(RecapScript script) {
    final hasClips = script.paragraphs
        .any((p) => (p['clip'] ?? '').toString().trim().isNotEmpty);
    final chars = <String>{};
    for (final p in script.paragraphs) {
      final c = p['characters'];
      if (c is List) {
        for (final e in c) {
          final name = e is Map ? (e['name'] ?? '').toString() : e.toString();
          if (name.trim().isNotEmpty) chars.add(name.trim());
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.panel,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            'Style: ${script.style.isEmpty ? '—' : script.style} · '
            'Length: ${script.length.isEmpty ? '—' : script.length} · '
            '${script.paragraphs.length} paragraphs',
            style: const TextStyle(
                color: AppColors.textSecondary, fontSize: 12),
          ),
        ),
        if (hasClips) _charactersCard(chars),
        for (var i = 0; i < script.paragraphs.length; i++)
          _paragraphCard(script, i),
      ],
    );
  }

  Widget _charactersCard(Set<String> chars) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cyan.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cyan.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.groups, size: 17, color: AppColors.cyan),
              SizedBox(width: 8),
              Text('Characters detected',
                  style: TextStyle(
                      color: AppColors.cyan,
                      fontSize: 13,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          if (chars.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in chars)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.panel,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Text(c,
                        style: const TextStyle(
                            color: AppColors.textPrimary, fontSize: 12)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _paragraphCard(RecapScript script, int i) {
    final p = script.paragraphs[i];
    final index = p['index'] is int ? p['index'] as int : i;
    final text = _pending[index] ??
        (p['text'] ?? p['content'] ?? '').toString();
    return KiksmaCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Paragraph ${i + 1}',
                  style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
              const Spacer(),
              if (_regenIndex == index)
                const SizedBox(
                    width: 18,
                    height: 18,
                    child:
                        CircularProgressIndicator(strokeWidth: 2))
              else
                IconButton(
                  icon: const Icon(Icons.auto_fix_high, size: 18),
                  color: AppColors.amber,
                  tooltip: 'Regenerate with AI',
                  onPressed: () => _regenerate(index),
                ),
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                color: AppColors.cyan,
                tooltip: 'Edit paragraph',
                onPressed: () => _editParagraph(index, text),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(text, style: AppTheme.khmer(size: 14.5)),
        ],
      ),
    );
  }
}
