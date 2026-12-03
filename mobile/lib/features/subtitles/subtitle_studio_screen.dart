/// Phase 9 — Subtitle Studio: timeline, fine-tuning, merge/split, style & export.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../widgets/widgets.dart';

class SubtitleStudioScreen extends ConsumerStatefulWidget {
  final int? projectId;
  const SubtitleStudioScreen({super.key, this.projectId});

  @override
  ConsumerState<SubtitleStudioScreen> createState() =>
      _SubtitleStudioScreenState();
}

class _SubtitleStudioScreenState extends ConsumerState<SubtitleStudioScreen> {
  int? _pickedPid;
  bool _loading = false;
  bool _busy = false;
  String? _error;
  List<SubtitleSegment> _segments = [];
  final Set<int> _selected = {};

  int? get _pidNow => widget.projectId ?? _pickedPid;

  @override
  void initState() {
    super.initState();
    if (widget.projectId != null) _load();
  }

  Future<void> _load() async {
    final pid = _pidNow;
    if (pid == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _selected.clear();
    });
    try {
      final segs = await ref.read(apiProvider).getStudioSubtitles(pid);
      if (mounted) {
        setState(() {
          _segments = segs;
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

  /// Runs a mutation, snacks the returned message and reloads the segments.
  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    try {
      final msg = await action();
      if (mounted) showSnack(context, msg);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final projectsAsync = ref.watch(projectsProvider);
    final projects = projectsAsync.valueOrNull ?? const <Project>[];
    final pid = _pidNow;

    Widget body;
    if (pid == null) {
      if (projectsAsync.isLoading && projects.isEmpty) {
        body = const Center(child: CircularProgressIndicator());
      } else if (projects.isEmpty) {
        body = const EmptyState(
          icon: Icons.folder_off_outlined,
          title: 'No projects yet',
          subtitle:
              'Create a project in the Projects tab first, then come back to fine-tune its subtitles.',
        );
      } else {
        body = ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const EmptyState(
              icon: Icons.subtitles_outlined,
              title: 'Pick a project',
              subtitle: 'Choose which project\u2019s subtitles you want to edit.',
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.panel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: DropdownButton<int?>(
                value: projects.any((p) => p.id == _pickedPid)
                    ? _pickedPid
                    : null,
                hint: const Text('Select a project'),
                isExpanded: true,
                dropdownColor: AppColors.surface,
                underline: const SizedBox.shrink(),
                items: [
                  for (final p in projects)
                    DropdownMenuItem<int?>(
                        value: p.id,
                        child: Text(p.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) {
                  setState(() => _pickedPid = v);
                  _load();
                },
              ),
            ),
          ],
        );
      }
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 8),
            _timeline(),
            const SizedBox(height: 4),
            SectionHeader('Segments (${_segments.length})',
                subtitle: 'Tap a row to edit · long-press to select'),
            _toolbar(),
            const SizedBox(height: 6),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null) ...[
              Text('Failed to load subtitles: $_error',
                  style: const TextStyle(color: AppColors.red, fontSize: 13)),
              const SizedBox(height: 10),
              GhostButton('Retry', icon: Icons.refresh, onPressed: _load),
            ] else if (_segments.isEmpty)
              const EmptyState(
                icon: Icons.subtitles,
                title: 'No subtitles yet',
                subtitle:
                    'Run a translation job first — segments will appear here for fine-tuning.',
              )
            else
              for (final s in _segments) _segmentRow(s),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Subtitle Studio')),
      body: body,
    );
  }

  // ============================================================= toolbar

  Widget _toolbar() {
    final n = _selected.length;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        GhostButton(
          n >= 2 ? 'Merge ($n)' : 'Merge',
          icon: Icons.merge,
          onPressed: _loading || _segments.isEmpty ? null : _merge,
        ),
        GhostButton('Shift', icon: Icons.schedule, onPressed: _shiftDialog),
        GhostButton('Import', icon: Icons.upload_file, onPressed: _importDialog),
        GhostButton('Style', icon: Icons.palette_outlined, onPressed: _styleDialog),
        GhostButton('Export', icon: Icons.ios_share, onPressed: _exportDialog),
        GhostButton('Preview SRT',
            icon: Icons.visibility_outlined, onPressed: _livePreview),
      ],
    );
  }

  Future<void> _merge() async {
    final pid = _pidNow;
    if (pid == null) return;
    if (_selected.length < 2) {
      showSnack(context, 'Select at least 2 segments in the timeline first',
          error: true);
      return;
    }
    final idxs = _selected.toList()..sort();
    final ok = await confirmDialog(
      context,
      'Merge segments',
      'Merge ${idxs.length} selected segments into one? This cannot be undone.',
      confirmLabel: 'Merge',
    );
    if (!ok) return;
    await _run(() async {
      await ref.read(apiProvider).mergeSegments(pid, idxs);
      return 'Merged ${idxs.length} segments';
    });
  }

  Future<void> _shiftDialog() async {
    final pid = _pidNow;
    if (pid == null) return;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Shift All Subtitles'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Delta (ms)',
            hintText: 'e.g. -500 or 1200',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Shift')),
        ],
      ),
    );
    final delta = int.tryParse(ctrl.text.trim()) ?? 0;
    ctrl.dispose();
    if (ok != true || delta == 0) return;
    await _run(() async {
      await ref.read(apiProvider).shiftSubtitles(pid, delta);
      return 'Subtitles shifted by $delta ms';
    });
  }

  Future<void> _importDialog() async {
    final pid = _pidNow;
    if (pid == null) return;
    String fmt = 'srt';
    final contentCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Import Subtitles'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownSetting<String>(
                  title: 'Format',
                  value: fmt,
                  options: {
                    for (final f in AppConstants.subtitleFormats)
                      f: f.toUpperCase(),
                  },
                  onChanged: (v) => setD(() => fmt = v ?? 'srt'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: contentCtrl,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Subtitle content',
                    hintText: 'Paste SRT / VTT / ASS content here…',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Import')),
          ],
        ),
      ),
    );
    final content = contentCtrl.text;
    contentCtrl.dispose();
    if (ok != true || content.trim().isEmpty) return;
    await _run(() async {
      final n = await ref.read(apiProvider).importSubtitles(pid, content, fmt);
      return 'Imported $n cues';
    });
  }

  Future<void> _styleDialog() async {
    final pid = _pidNow;
    if (pid == null) return;
    double fontSize = 42, outline = 2, shadow = 1, marginV = 60;
    bool background = false;
    String position = 'bottom';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Subtitle Style'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LabeledSlider(
                  title: 'Font Size',
                  value: fontSize,
                  min: 20,
                  max: 80,
                  divisions: 30,
                  display: (v) => v.toStringAsFixed(0),
                  onChanged: (v) => setD(() => fontSize = v),
                ),
                LabeledSlider(
                  title: 'Outline Width',
                  value: outline,
                  min: 0,
                  max: 6,
                  divisions: 6,
                  display: (v) => v.toStringAsFixed(1),
                  onChanged: (v) => setD(() => outline = v),
                ),
                LabeledSlider(
                  title: 'Shadow Strength',
                  value: shadow,
                  min: 0,
                  max: 4,
                  divisions: 4,
                  display: (v) => v.toStringAsFixed(1),
                  onChanged: (v) => setD(() => shadow = v),
                ),
                SwitchSetting(
                  title: 'Background Box',
                  subtitle: 'Draw a solid box behind the text',
                  value: background,
                  onChanged: (v) => setD(() => background = v),
                ),
                DropdownSetting<String>(
                  title: 'Position',
                  value: position,
                  options: const {
                    'bottom': 'Bottom',
                    'top': 'Top',
                    'center': 'Center',
                  },
                  onChanged: (v) => setD(() => position = v ?? 'bottom'),
                ),
                LabeledSlider(
                  title: 'Vertical Margin',
                  value: marginV,
                  min: 0,
                  max: 200,
                  divisions: 40,
                  display: (v) => '${v.toStringAsFixed(0)} px',
                  onChanged: (v) => setD(() => marginV = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save Style')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    await _run(() async {
      await ref.read(apiProvider).setSubtitleStyle(pid, {
        'font_size': fontSize.round(),
        'outline': outline.round(),
        'shadow': shadow.round(),
        'background': background,
        'position': position,
        'margin_v': marginV.round(),
      });
      return 'Subtitle style saved';
    });
  }

  Future<void> _exportDialog() async {
    final pid = _pidNow;
    if (pid == null) return;
    String fmt = 'srt';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Export Subtitles'),
          content: DropdownSetting<String>(
            title: 'Format',
            value: fmt,
            options: {
              for (final f in AppConstants.subtitleFormats) f: f.toUpperCase(),
            },
            onChanged: (v) => setD(() => fmt = v ?? 'srt'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Preview')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final content = await ref.read(apiProvider).previewSubtitles(pid, fmt);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Export (${fmt.toUpperCase()})'),
          content: SizedBox(
            width: double.maxFinite,
            height: 380,
            child: SingleChildScrollView(
              child: SelectableText(
                content.isEmpty ? '(empty)' : content,
                style: const TextStyle(fontSize: 12.5, height: 1.4),
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.copy_all, size: 16),
              label: const Text('Copy'),
              onPressed: () => copyToClipboard(context, content),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close')),
          ],
        ),
      );
    } on ApiException catch (e) {
      showSnack(context, e.message, error: true);
    } catch (e) {
      showSnack(context, 'Export failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _livePreview() {
    if (_segments.isEmpty) {
      showSnack(context, 'No subtitles to preview yet', error: true);
      return;
    }
    final cues = _segments.take(10).toList();
    final buf = StringBuffer();
    for (var i = 0; i < cues.length; i++) {
      final s = cues[i];
      buf.writeln('${i + 1}');
      buf.writeln('${_srtTime(s.startMs)} --> ${_srtTime(s.endMs)}');
      buf.writeln(
          s.translatedText.isNotEmpty ? s.translatedText : s.originalText);
      buf.writeln();
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.visibility_outlined,
                      size: 18, color: AppColors.cyan),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        'Preview SRT — first ${cues.length} cues',
                        style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 380,
                child: SingleChildScrollView(
                  child: Text(
                    buf.toString(),
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        height: 1.45),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editDialog(SubtitleSegment s) async {
    final pid = _pidNow;
    if (pid == null) return;
    final textCtrl = TextEditingController(text: s.translatedText);
    final startCtrl = TextEditingController(text: '${s.startMs}');
    final endCtrl = TextEditingController(text: '${s.endMs}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit Segment ${s.idx + 1}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: textCtrl,
                maxLines: 4,
                style: AppTheme.khmer(),
                decoration: const InputDecoration(
                    labelText: 'Translated text', alignLabelWithHint: true),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: startCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Start (ms)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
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
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    final text = textCtrl.text.trim();
    final start = int.tryParse(startCtrl.text.trim()) ?? s.startMs;
    final end = int.tryParse(endCtrl.text.trim()) ?? s.endMs;
    textCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
    if (saved != true) return;
    if (end < start) {
      showSnack(context, 'End time must not be before start time', error: true);
      return;
    }
    await _run(() async {
      await ref.read(apiProvider).updateSegment(pid, s.idx, {
        'translated_text': text,
        'start_ms': start,
        'end_ms': end,
      });
      return 'Segment ${s.idx + 1} saved';
    });
  }

  Future<void> _splitDialog(SubtitleSegment s) async {
    final pid = _pidNow;
    if (pid == null) return;
    final mid = (s.startMs + s.endMs) ~/ 2;
    final ctrl = TextEditingController(text: '$mid');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Split Segment ${s.idx + 1}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Current range: ${_mmss(s.startMs)} → ${_mmss(s.endMs)}',
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 12.5)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Split at (ms)',
                  hintText: 'Defaults to the midpoint'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Split')),
        ],
      ),
    );
    final at = int.tryParse(ctrl.text.trim()) ?? mid;
    ctrl.dispose();
    if (ok != true) return;
    if (at <= s.startMs || at >= s.endMs) {
      showSnack(context, 'Split point must be inside the segment range',
          error: true);
      return;
    }
    await _run(() async {
      await ref.read(apiProvider).splitSegment(pid, s.idx, atMs: at);
      return 'Segment ${s.idx + 1} split';
    });
  }

  // ============================================================= widgets

  Widget _timeline() {
    if (_segments.isEmpty) return const SizedBox.shrink();
    final span =
        _segments.map((s) => s.endMs).fold<int>(0, (a, b) => b > a ? b : a);
    if (span <= 0) return const SizedBox.shrink();
    final blocks = <Widget>[];
    for (final s in _segments) {
      final dur = (s.endMs - s.startMs).clamp(1, 1000000).toInt();
      final sel = _selected.contains(s.idx);
      blocks.add(
        Expanded(
          flex: dur,
          child: GestureDetector(
            onTap: () => setState(() {
              if (sel) {
                _selected.remove(s.idx);
              } else {
                _selected.add(s.idx);
              }
            }),
            child: Container(
              height: 36,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: sel
                    ? AppColors.cyan.withValues(alpha: 0.35)
                    : AppColors.panel,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                    color: sel ? AppColors.cyan : AppColors.cardBorder),
              ),
              alignment: Alignment.center,
              child: Text(
                '${s.idx + 1}',
                style: TextStyle(
                    color: sel ? AppColors.cyan : AppColors.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      );
    }
    return KiksmaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timeline, size: 16, color: AppColors.cyan),
              const SizedBox(width: 8),
              Text('Timeline — tap blocks to select for merge',
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 12)),
              const Spacer(),
              Text('${_durationLabel(span)} total',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: MediaQuery.of(context).size.width - 64,
              child: Row(children: blocks),
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmentRow(SubtitleSegment s) {
    final sel = _selected.contains(s.idx);
    return GestureDetector(
      onTap: () => _editDialog(s),
      onLongPress: () => setState(() {
        if (sel) {
          _selected.remove(s.idx);
        } else {
          _selected.add(s.idx);
        }
      }),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: sel ? AppColors.cyan : AppColors.cardBorder,
              width: sel ? 1.4 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('${_mmss(s.startMs)} → ${_mmss(s.endMs)}',
                    style: const TextStyle(
                        color: AppColors.cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
                const Spacer(),
                if (s.uncertain)
                  const Text('UNCERTAIN',
                      style: TextStyle(
                          color: AppColors.amber,
                          fontSize: 10,
                          fontWeight: FontWeight.w700)),
                if (s.edited) ...[
                  if (s.uncertain) const SizedBox(width: 8),
                  const Text('EDITED',
                      style: TextStyle(
                          color: AppColors.green,
                          fontSize: 10,
                          fontWeight: FontWeight.w700)),
                ],
                IconButton(
                  icon: const Icon(Icons.call_split, size: 17),
                  color: AppColors.amber,
                  tooltip: 'Split segment',
                  onPressed: () => _splitDialog(s),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  color: AppColors.cyan,
                  tooltip: 'Edit segment',
                  onPressed: () => _editDialog(s),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(s.originalText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textMuted, fontSize: 12)),
            const SizedBox(height: 4),
            Text(
              s.translatedText.isEmpty ? '(no translation)' : s.translatedText,
              style: AppTheme.khmer(
                  size: 14,
                  color: s.translatedText.isEmpty
                      ? AppColors.textMuted
                      : AppColors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================== helpers

  String _mmss(int ms) {
    final total = (ms / 1000).round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _srtTime(int ms) {
    final h = ms ~/ 3600000;
    final m = (ms % 3600000) ~/ 60000;
    final s = (ms % 60000) ~/ 1000;
    final mm = ms % 1000;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')},'
        '${mm.toString().padLeft(3, '0')}';
  }

  String _durationLabel(int ms) {
    final d = Duration(milliseconds: ms);
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60);
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
