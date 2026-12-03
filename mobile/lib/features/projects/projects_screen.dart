/// Projects list (Phase 2): async feed of projects with create sheet,
/// long-press delete, safe-folder + language meta and pull-to-refresh.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../utils/utils.dart';
import '../../widgets/widgets.dart';

class ProjectsScreen extends ConsumerStatefulWidget {
  const ProjectsScreen({super.key});

  @override
  ConsumerState<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends ConsumerState<ProjectsScreen> {
  Future<void> _refresh() => ref.read(projectsProvider.notifier).refresh();

  void _openCreateSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CreateProjectSheet(),
    );
  }

  Future<void> _deleteProject(Project p) async {
    final ok = await confirmDialog(
      context,
      'Delete "${p.name}"?',
      'The project and all of its files will be permanently removed from the backend.',
      confirmLabel: 'Delete',
      dangerous: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(projectsProvider.notifier).delete(p.id, confirm: true);
      if (mounted) showSnack(context, 'Project "${p.name}" deleted');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(projectsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Projects'),
        actions: [
          IconButton(
            tooltip: 'New project',
            icon: const Icon(Icons.add),
            onPressed: _openCreateSheet,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: state.when(
          loading: () => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              for (var i = 0; i < 5; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _skeletonRow(),
                ),
            ],
          ),
          error: (e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 180),
              EmptyState(
                icon: Icons.error_outline,
                title: 'Could not load projects',
                subtitle: e.toString(),
                action: GhostButton(
                  'Retry',
                  icon: Icons.refresh,
                  onPressed: _refresh,
                ),
              ),
            ],
          ),
          data: (projects) {
            if (projects.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 200),
                  EmptyState(
                    icon: Icons.folder_open,
                    title: 'No projects yet',
                    subtitle:
                        'Create a project, then import a video to start translating it into Khmer.',
                    action: PrimaryActionButton(
                      label: 'New Project',
                      icon: Icons.add,
                      onPressed: _openCreateSheet,
                    ),
                  ),
                ],
              );
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: projects.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final p = projects[i];
                return GestureDetector(
                  onLongPress: () => _deleteProject(p),
                  child: KiksmaCard(
                    onTap: () => context.go('/projects/${p.id}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusChip(
                              p.status.isEmpty ? 'created' : p.status,
                              kind: StatusChip.kindOf(p.status, ''),
                              small: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Folder: ${p.safeFolder}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 11.5),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _langBadge(p.targetLang),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.movie_outlined,
                                    size: 13, color: AppColors.textMuted),
                                const SizedBox(width: 4),
                                Text(
                                  '${p.videos.length} video${p.videos.length == 1 ? '' : 's'}',
                                  style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 11.5),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.schedule,
                                    size: 13, color: AppColors.textMuted),
                                const SizedBox(width: 4),
                                Text(
                                  Formatters.timestamp(p.createdAt),
                                  style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 11.5),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _langBadge(String code) {
    final label = AppConstants.supportedLanguages[code] ?? code;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: AppColors.cyan,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _skeletonRow() {
    return KiksmaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 150,
            height: 14,
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            height: 10,
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: 90,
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
}

/// Bottom sheet form for creating a new project (name + target language).
class _CreateProjectSheet extends ConsumerStatefulWidget {
  const _CreateProjectSheet();

  @override
  ConsumerState<_CreateProjectSheet> createState() =>
      _CreateProjectSheetState();
}

class _CreateProjectSheetState extends ConsumerState<_CreateProjectSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  String _targetLang = 'km';
  bool _creating = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _creating = true);
    try {
      final project = await ref
          .read(projectsProvider.notifier)
          .create(_nameCtrl.text.trim(), targetLang: _targetLang);
      if (!mounted) return;
      showSnack(context, 'Project "${project.name}" created');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      showSnack(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'New Project',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nameCtrl,
              autofocus: true,
              validator: Validators.projectName,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _create(),
              decoration: const InputDecoration(
                labelText: 'Project name',
                hintText: 'e.g. My first video',
              ),
            ),
            const SizedBox(height: 14),
            DropdownSetting<String>(
              title: 'Target language',
              value: _targetLang,
              options: AppConstants.supportedLanguages,
              onChanged: (v) => setState(() => _targetLang = v ?? 'km'),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: PrimaryActionButton(
                label: _creating ? 'Creating…' : 'Create Project',
                icon: Icons.add,
                onPressed: _creating ? null : _create,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
