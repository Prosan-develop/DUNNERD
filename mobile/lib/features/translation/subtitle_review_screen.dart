/// Subtitle review (Phase 7): edit translated Khmer segments before rendering.
/// Supports per-segment editing (text + start/end ms), consecutive merge,
/// split at a custom time and a global timing shift, then hands off to render.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../widgets/widgets.dart';

class SubtitleReviewScreen extends ConsumerStatefulWidget {
  final int projectId;

  const SubtitleReviewScreen({super.key, required this.projectId});

  @override
  ConsumerState<SubtitleReviewScreen> createState() =>
      _SubtitleReviewScreenState();
}

class _SubtitleReviewScreenState extends ConsumerState<SubtitleReviewScreen> {
  List<SubtitleSegment>? _segments;
  bool _loading = true;
  String? _error;
  bool _mergeMode = false;
  final Set<int> _selected = {};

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
      final segments =
          await ref.read(apiProvider).getSegments(widget.projectId);
      if (!mounted) return;
      setState(() {
        _segments = segments;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  static String _ts(int ms) {
    final totalSeconds = ms < 0 ? 0 : ms ~/ 1000;
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    final millis = (ms < 0 ? 0 : ms % 1000).toString().padLeft(3, '0');
    return '$minutes:$seconds.$millis';
  }

  // ------------------------------------------------------------------- edit

  Future<void> _editSegment(SubtitleSegment seg) async {
    final textCtrl = TextEditingController(text: seg.translatedText);
    final startCtrl = TextEditingController(text: '${seg.startMs}');
    final endCtrl = TextEditingController(text: '${seg.endMs}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit segment #${seg.idx}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.panel,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  seg.originalText.isEmpty ? '—' : seg.originalText,
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 12, height: 1.35),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: textCtrl,
                maxLines: 4,
                style: AppTheme.khmer(size: 14),
                decoration: const InputDecoration(
                  labelText: 'Translated text (Khmer)',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: startCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Start (ms)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: endCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'End (ms)'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    final translated = textCtrl.text.trim();
    final startMs = int.tryParse(startCtrl.text.trim()) ?? seg.startMs;
    final endMs = int.tryParse(endCtrl.text.trim()) ?? seg.endMs;
    textCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();

    if (saved != true || !mounted) return;
    try {
      await ref.read(apiProvider).updateSegment(widget.projectId, seg.idx, {
        'translated_text': translated,
        'start_ms': startMs,
        'end_ms': endMs,
      });
      await _load();
      if (mounted) showSnack(context, 'Segment #${seg.idx} updated');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  // ------------------------------------------------------------------ split

  Future<void> _splitSegment(SubtitleSegment seg) async {
    final ctrl =
        TextEditingController(text: '${(seg.startMs + seg.endMs) ~/ 2}');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Split segment #${seg.idx}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Split into two segments at the given time (milliseconds).',
              style: TextStyle(
                  color: AppColors.textSecondary, fontSize: 12.5, height: 1.35),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Split time (ms)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Split'),
          ),
        ],
      ),
    );
    final atMs = int.tryParse(ctrl.text.trim());
    ctrl.dispose();
    if (confirmed != true || atMs == null || !mounted) return;
    try {
      await ref
          .read(apiProvider)
          .splitSegment(widget.projectId, seg.idx, atMs: atMs);
      await _load();
      if (mounted) showSnack(context, 'Segment #${seg.idx} split');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  // ------------------------------------------------------------------ merge

  Future<void> _mergeSelected() async {
    final idxs = _selected.toList()..sort();
    if (idxs.length < 2) return;
    final consecutive = idxs.last - idxs.first == idxs.length - 1;
    if (!consecutive) {
      showSnack(context, 'Select consecutive segments to merge', error: true);
      return;
    }
    try {
      await ref.read(apiProvider).mergeSegments(widget.projectId, idxs);
      if (!mounted) return;
      setState(() {
        _mergeMode = false;
        _selected.clear();
      });
      await _load();
      if (mounted) showSnack(context, 'Merged ${idxs.length} segments');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  // ------------------------------------------------------------------ shift

  Future<void> _shiftAll() async {
    final ctrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Shift all timings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Move every segment by a positive or negative amount '
              '(milliseconds).',
              style: TextStyle(
                  color: AppColors.textSecondary, fontSize: 12.5, height: 1.35),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType:
                  const TextInputType.numberWithOptions(signed: true),
              decoration: const InputDecoration(labelText: 'Delta (ms)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Shift'),
          ),
        ],
      ),
    );
    final delta = int.tryParse(ctrl.text.trim());
    ctrl.dispose();
    if (ok != true || delta == null || delta == 0 || !mounted) return;
    try {
      await ref.read(apiProvider).shiftSubtitles(widget.projectId, delta);
      await _load();
      if (mounted) showSnack(context, 'Shifted all segments by $delta ms');
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  // ----------------------------------------------------------------- render

  Future<void> _openRenderDialog() async {
    final started = await showDialog<bool>(
      context: context,
      builder: (_) => _RenderOptionsDialog(projectId: widget.projectId),
    );
    if (started != true || !mounted) return;
    showSnack(context, 'Render job started');
    Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final segments = _segments;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Subtitle Review'),
        actions: [
          IconButton(
            tooltip: _mergeMode ? 'Exit merge mode' : 'Merge segments',
            icon: const Icon(Icons.merge),
            onPressed: () => setState(() {
              _mergeMode = !_mergeMode;
              _selected.clear();
            }),
          ),
          if (_mergeMode)
            IconButton(
              tooltip: 'Merge selected segments',
              icon: const Icon(Icons.check),
              onPressed: _selected.length >= 2 ? _mergeSelected : null,
            ),
          IconButton(
            tooltip: 'Shift all timings',
            icon: const Icon(Icons.schedule),
            onPressed: segments == null || segments.isEmpty ? null : _shiftAll,
          ),
          IconButton(
            tooltip: 'Proceed to render',
            icon: const Icon(Icons.movie_creation_outlined),
            onPressed:
                segments == null || segments.isEmpty ? null : _openRenderDialog,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? EmptyState(
                  icon: Icons.error_outline,
                  title: 'Could not load subtitles',
                  subtitle: _error!,
                  action: GhostButton(
                    'Retry',
                    icon: Icons.refresh,
                    onPressed: _load,
                  ),
                )
              : segments == null || segments.isEmpty
                  ? EmptyState(
                      icon: Icons.subtitles_outlined,
                      title: 'No subtitle segments',
                      subtitle:
                          'Run a translation first — segments appear here for review.',
                      action: GhostButton(
                        'Go to AI Studio',
                        onPressed: () => context.go('/studio/translation'),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Row(
                              children: [
                                Text(
                                  '${segments.length} segments',
                                  style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12),
                                ),
                                const Spacer(),
                                if (_mergeMode)
                                  Text(
                                    '${_selected.length} selected',
                                    style: const TextStyle(
                                      color: AppColors.cyan,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding:
                                  const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: segments.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, i) =>
                                  _segmentRow(segments[i]),
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }

  Widget _segmentRow(SubtitleSegment seg) {
    return KiksmaCard(
      onTap: _mergeMode ? null : () => _editSegment(seg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_mergeMode)
            Checkbox(
              value: _selected.contains(seg.idx),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _selected.add(seg.idx);
                } else {
                  _selected.remove(seg.idx);
                }
              }),
            )
          else
            SizedBox(
              width: 44,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#${seg.idx}',
                    style: const TextStyle(
                      color: AppColors.cyan,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_ts(seg.startMs)}\n→ ${_ts(seg.endMs)}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 9.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  seg.originalText.isEmpty ? '—' : seg.originalText,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                      height: 1.35),
                ),
                const SizedBox(height: 5),
                Text(
                  seg.translatedText.isEmpty ? '—' : seg.translatedText,
                  style: AppTheme.khmer(size: 14),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (seg.uncertain)
                      StatusChip(
                        'uncertain',
                        kind: JobStatusKind.waiting,
                        small: true,
                      ),
                    if (seg.edited)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit,
                              size: 11, color: AppColors.textMuted),
                          const SizedBox(width: 3),
                          Text(
                            'edited',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (!_mergeMode)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Split segment',
              icon: const Icon(Icons.call_split, size: 18),
              color: AppColors.textSecondary,
              onPressed: () => _splitSegment(seg),
            ),
        ],
      ),
    );
  }
}

/// Render options dialog — payload keys mirror the backend RenderIn schema.
class _RenderOptionsDialog extends ConsumerStatefulWidget {
  final int projectId;

  const _RenderOptionsDialog({required this.projectId});

  @override
  ConsumerState<_RenderOptionsDialog> createState() =>
      _RenderOptionsDialogState();
}

class _RenderOptionsDialogState extends ConsumerState<_RenderOptionsDialog> {
  String _resolution = 'original';
  String _aspect = 'original';
  String _codec = 'h264';
  String _encoder = 'cpu';
  bool _burnSubtitles = true;
  bool _starting = false;

  Map<String, String> _opts(List<String> values) =>
      {for (final v in values) v: v};

  Future<void> _start() async {
    setState(() => _starting = true);
    try {
      await ref.read(jobsProvider.notifier).startRender({
        'project_id': widget.projectId,
        'resolution': _resolution,
        'aspect': _aspect,
        'encoder': _encoder,
        'codec': _codec,
        'burn_subtitles': _burnSubtitles,
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _starting = false);
      showSnack(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Render video'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownSetting<String>(
              title: 'Resolution',
              value: _resolution,
              options: _opts(AppConstants.resolutions),
              onChanged: (v) =>
                  setState(() => _resolution = v ?? 'original'),
            ),
            const SizedBox(height: 12),
            DropdownSetting<String>(
              title: 'Aspect ratio',
              value: _aspect,
              options: _opts(AppConstants.aspects),
              onChanged: (v) => setState(() => _aspect = v ?? 'original'),
            ),
            const SizedBox(height: 12),
            DropdownSetting<String>(
              title: 'Codec',
              value: _codec,
              options: _opts(AppConstants.codecs),
              onChanged: (v) => setState(() => _codec = v ?? 'h264'),
            ),
            const SizedBox(height: 12),
            DropdownSetting<String>(
              title: 'Encoder',
              value: _encoder,
              options: AppConstants.encoders,
              onChanged: (v) => setState(() => _encoder = v ?? 'cpu'),
            ),
            const SizedBox(height: 4),
            SwitchSetting(
              title: 'Burn subtitles',
              subtitle: 'Overlay translated subtitles onto the video.',
              value: _burnSubtitles,
              onChanged: (v) => setState(() => _burnSubtitles = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        PrimaryActionButton(
          label: _starting ? 'Starting…' : 'Start Render',
          icon: Icons.play_circle_outline,
          onPressed: _starting ? null : _start,
        ),
      ],
    );
  }
}
