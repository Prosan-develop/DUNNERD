/// Phase 11 — Output management for a project: files, folder, rename & delete.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/providers.dart';
import '../../utils/utils.dart';
import '../../widgets/widgets.dart';

class OutputScreen extends ConsumerStatefulWidget {
  final int projectId;
  const OutputScreen({super.key, required this.projectId});

  @override
  ConsumerState<OutputScreen> createState() => _OutputScreenState();
}

class _OutputScreenState extends ConsumerState<OutputScreen> {
  Map<String, dynamic>? _project;
  List<Map<String, dynamic>> _outputs = [];
  bool _loading = true;
  bool _renaming = false;
  bool _deleting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(apiProvider).getProject(widget.projectId);
      final outputs = ((data['outputs'] as List?) ?? [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
      final raw = data['project'];
      final project =
          raw is Map ? Map<String, dynamic>.from(raw) : Map<String, dynamic>.from(data);
      if (mounted) {
        setState(() {
          _project = project;
          _outputs = outputs;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final safe = (_project?['safe_folder'] ?? '').toString();
    final name = (_project?['name'] ?? 'Project').toString();
    final created = Formatters.timestamp((_project?['created_at'] ?? '').toString());
    final updated = Formatters.timestamp((_project?['updated_at'] ?? '').toString());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Outputs'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off,
                          size: 44, color: AppColors.red),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text('Failed to load project: $_error',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: AppColors.textSecondary, fontSize: 13)),
                      ),
                      const SizedBox(height: 14),
                      GhostButton('Retry', icon: Icons.refresh, onPressed: _load),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      // -------------------------------------- project header
                      KiksmaCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.folder_special,
                                    color: AppColors.amber),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: AppColors.textPrimary,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            GestureDetector(
                              onTap: () => copyToClipboard(
                                  context, 'KIKSMA_OUTPUT/$safe'),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: AppColors.panel,
                                  borderRadius: BorderRadius.circular(10),
                                  border:
                                      Border.all(color: AppColors.cardBorder),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        safe.isEmpty
                                            ? 'KIKSMA_OUTPUT/'
                                            : 'KIKSMA_OUTPUT/$safe/',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: AppColors.cyan,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(Icons.copy,
                                        size: 15, color: AppColors.textMuted),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                                'Created $created · Updated $updated',
                                style: const TextStyle(
                                    color: AppColors.textMuted, fontSize: 11.5)),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _renaming
                                      ? const Center(
                                          child: SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2)))
                                      : GhostButton('Rename',
                                          icon: Icons.edit_outlined,
                                          onPressed: _rename),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _deleting
                                      ? const Center(
                                          child: SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2)))
                                      : GhostButton('Delete',
                                          icon: Icons.delete_outline,
                                          color: AppColors.red,
                                          onPressed: _deleteProject),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // ---------------------------------------- output files
                      SectionHeader('Output Files (${_outputs.length})',
                          subtitle: 'Tap a file for details'),
                      if (_outputs.isEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.inbox_outlined,
                                  size: 20, color: AppColors.textMuted),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'No output files yet — run a render job from the project page, then refresh here.',
                                  style: TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 12.5),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        for (final f in _outputs) _fileRow(f, safe),

                      const SizedBox(height: 12),
                      const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline,
                              size: 15, color: AppColors.textMuted),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Files live on the KIKSMA backend machine. Copy the folder or file names above to locate them on the server or a shared drive.',
                              style: TextStyle(
                                  color: AppColors.textMuted, fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
    );
  }

  // ============================================================= widgets

  Widget _fileRow(Map<String, dynamic> f, String safe) {
    final fileName =
        (f['name'] ?? f['filename'] ?? f['path'] ?? 'file').toString();
    final baseName =
        fileName.contains('/') ? fileName.substring(fileName.lastIndexOf('/') + 1) : fileName;
    final sizeHuman = (f['size_human'] ?? f['sizeHuman'] ?? '').toString();
    final sb = f['size_bytes'];
    final sizeBytes = sb is num ? sb.toInt() : 0;
    final sizeLabel =
        sizeHuman.isNotEmpty ? sizeHuman : Formatters.bytes(sizeBytes);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: ListTile(
        onTap: () => _fileDialog(baseName, sizeLabel, safe),
        leading: Icon(_iconFor(baseName), color: AppColors.cyan),
        title: Text(baseName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600)),
        subtitle: Text(sizeLabel.isEmpty ? '—' : sizeLabel,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
        trailing: IconButton(
          icon: const Icon(Icons.copy_all, size: 18),
          color: AppColors.textMuted,
          tooltip: 'Copy file name',
          onPressed: () => copyToClipboard(context, baseName),
        ),
      ),
    );
  }

  void _fileDialog(String baseName, String sizeLabel, String safe) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(baseName, style: const TextStyle(fontSize: 15)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_iconFor(baseName), size: 20, color: AppColors.cyan),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Output file',
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 13.5)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Size: ${sizeLabel.isEmpty ? '—' : sizeLabel}',
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 6),
            Text(
              safe.isEmpty ? 'Location: KIKSMA_OUTPUT/' : 'Location: KIKSMA_OUTPUT/$safe/',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy_all, size: 16),
            label: const Text('Copy name'),
            onPressed: () => copyToClipboard(context, baseName),
          ),
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  // =============================================================== actions

  Future<void> _rename() async {
    final current = (_project?['name'] ?? '').toString();
    final ctrl = TextEditingController(text: current);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Project'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Project name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Rename')),
        ],
      ),
    );
    final newName = ctrl.text.trim();
    ctrl.dispose();
    if (saved != true || newName.isEmpty || newName == current) return;
    setState(() => _renaming = true);
    try {
      // The backend may refuse renames once outputs exist — surface its message.
      await ref.read(apiProvider).updateProject(widget.projectId, {}, name: newName);
      await ref.read(projectsProvider.notifier).refresh();
      if (mounted) showSnack(context, 'Project renamed to "$newName"');
      await _load();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, 'Rename failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _renaming = false);
    }
  }

  Future<void> _deleteProject() async {
    final name = (_project?['name'] ?? 'this project').toString();
    final ok = await confirmDialog(
      context,
      'Delete Project',
      'Delete "$name" and all of its outputs? This cannot be undone.',
      confirmLabel: 'Delete forever',
      dangerous: true,
    );
    if (!ok) return;
    setState(() => _deleting = true);
    try {
      await ref.read(projectsProvider.notifier).delete(widget.projectId, confirm: true);
      if (!mounted) return;
      showSnack(context, 'Project deleted');
      context.go('/projects');
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _deleting = false);
        showSnack(context, e.message, error: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _deleting = false);
        showSnack(context, 'Delete failed: $e', error: true);
      }
    }
  }

  // ============================================================== helpers

  IconData _iconFor(String name) {
    final e = name.toLowerCase();
    if (e.endsWith('.mp4') || e.endsWith('.mkv') || e.endsWith('.mov')) {
      return Icons.movie;
    }
    if (e.endsWith('.srt') || e.endsWith('.vtt') || e.endsWith('.ass')) {
      return Icons.subtitles;
    }
    if (e.endsWith('.wav') || e.endsWith('.mp3') || e.endsWith('.m4a')) {
      return Icons.audiotrack;
    }
    if (e.endsWith('.txt')) return Icons.description;
    if (e.endsWith('.json')) return Icons.code;
    return Icons.insert_drive_file;
  }
}
