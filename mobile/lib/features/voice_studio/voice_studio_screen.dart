/// Phase 6 — Khmer Voice Studio: catalogue, preview and standalone TTS generation.
import 'dart:convert';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../widgets/widgets.dart';

const String _previewText = 'សួស្តី! នេះគឺជាការសាកល្បងសំឡេង។';
const Color _femaleColor = Color(0xFFF472B6);

class VoiceStudioScreen extends ConsumerStatefulWidget {
  const VoiceStudioScreen({super.key});

  @override
  ConsumerState<VoiceStudioScreen> createState() => _VoiceStudioScreenState();
}

class _VoiceStudioScreenState extends ConsumerState<VoiceStudioScreen> {
  final TextEditingController _textCtrl = TextEditingController();
  final AudioPlayer _player = AudioPlayer();
  String? _voiceId;
  String? _previewingId;
  int? _projectId;
  int? _lastJobId;
  bool _generating = false;
  double _speed = 1.0;
  double _pitch = 0;
  double _volume = 1.0;
  String _gender = 'female';

  @override
  void dispose() {
    _textCtrl.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final voicesAsync = ref.watch(voicesProvider);
    final projectsAsync = ref.watch(projectsProvider);
    final projects = projectsAsync.valueOrNull ?? const <Project>[];
    final jobsAsync = ref.watch(jobsProvider);
    final jobs = jobsAsync.valueOrNull ?? const <Job>[];

    // Keep the optional project selector valid.
    if (_projectId != null && !projects.any((p) => p.id == _projectId)) {
      _projectId = null;
    }

    final allVoices = voicesAsync.valueOrNull ?? const <Voice>[];
    final khmerVoices =
        allVoices.where((v) => v.language == 'km-KH').toList();

    Job? lastJob;
    if (_lastJobId != null) {
      for (final j in jobs) {
        if (j.id == _lastJobId) {
          lastJob = j;
          break;
        }
      }
    }

    String folder = '';
    if (_projectId != null) {
      for (final p in projects) {
        if (p.id == _projectId) {
          folder = p.safeFolder;
          break;
        }
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Khmer Voice Studio')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // ------------------------------------------------ voice catalogue
          SectionHeader('Khmer Voices',
              subtitle: 'Tap a card to select · play to preview'),
          if (voicesAsync.isLoading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (voicesAsync.hasError)
            Column(
              children: [
                Text('Failed to load the voice catalogue: ${voicesAsync.error}',
                    style:
                        const TextStyle(color: AppColors.red, fontSize: 13)),
                const SizedBox(height: 10),
                GhostButton('Retry',
                    icon: Icons.refresh,
                    onPressed: () => ref.invalidate(voicesProvider)),
              ],
            )
          else if (khmerVoices.isEmpty)
            const EmptyState(
              icon: Icons.record_voice_over_outlined,
              title: 'No Khmer voices',
              subtitle:
                  'The backend voice catalogue returned no km-KH voices. Check the TTS settings in Settings.',
            )
          else
            for (final v in khmerVoices) _voiceCard(v),

          // ---------------------------------------------------- text input
          SectionHeader('Text to Speak'),
          KiksmaCard(
            child: TextField(
              controller: _textCtrl,
              maxLines: 5,
              style: AppTheme.khmer(size: 14),
              decoration: const InputDecoration(
                hintText: 'Type Khmer text here…',
                alignLabelWithHint: true,
              ),
            ),
          ),

          // ------------------------------------------------------ controls
          SectionHeader('Voice Controls'),
          KiksmaCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LabeledSlider(
                  title: 'Speaking Speed',
                  value: _speed,
                  min: 0.75,
                  max: 1.5,
                  divisions: 15,
                  display: (v) => '${v.toStringAsFixed(2)}x',
                  onChanged: (v) => setState(() => _speed = v),
                ),
                LabeledSlider(
                  title: 'Pitch',
                  value: _pitch,
                  min: -10,
                  max: 10,
                  divisions: 20,
                  display: (v) =>
                      '${v >= 0 ? '+' : ''}${v.toStringAsFixed(0)} Hz',
                  onChanged: (v) => setState(() => _pitch = v),
                ),
                LabeledSlider(
                  title: 'Volume',
                  value: _volume,
                  min: 0,
                  max: 2,
                  divisions: 10,
                  display: (v) => v.toStringAsFixed(1),
                  onChanged: (v) => setState(() => _volume = v),
                ),
                const SizedBox(height: 6),
                DropdownSetting<String>(
                  title: 'Gender Fallback',
                  value: _gender,
                  options: AppConstants.voiceGenders,
                  onChanged: (v) => setState(() => _gender = v ?? _gender),
                ),
              ],
            ),
          ),

          // ----------------------------------------------- project selector
          SectionHeader('Save To Project (optional)',
              subtitle: 'Outputs are grouped under the selected project'),
          KiksmaCard(
            child: Row(
              children: [
                Expanded(
                  child: Container(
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
                      hint: const Text('No project — save globally'),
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
                ),
                if (_projectId != null)
                  IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    color: AppColors.textMuted,
                    tooltip: 'Clear project',
                    onPressed: () => setState(() => _projectId = null),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrimaryActionButton(
            label: _generating ? 'Generating…' : 'Generate Voice',
            icon: Icons.graphic_eq,
            onPressed: _generating ? null : _generate,
            expanded: true,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.info_outline,
                  size: 14, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Text('Exported as WAV + MP3',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 12)),
            ],
          ),

          // ------------------------------------------------------- job card
          if (_lastJobId != null) ...[
            SectionHeader('Generation Job', subtitle: 'Tap Generate again to regenerate'),
            if (lastJob == null)
              KiksmaCard(
                child: Row(
                  children: [
                    const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('Job #$_lastJobId queued — tracking…',
                          style: const TextStyle(
                              color: AppColors.textSecondary, fontSize: 13)),
                    ),
                  ],
                ),
              )
            else
              KiksmaCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.record_voice_over,
                            size: 18, color: AppColors.cyan),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('AI Voice Job · #${lastJob.id}',
                              style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700)),
                        ),
                        StatusChip(lastJob.status,
                            kind: StatusChip.kindOf(
                                lastJob.status, lastJob.stage),
                            small: true),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (!lastJob.isTerminal)
                      JobProgressBar(
                          progress: lastJob.progress,
                          stage: lastJob.stage,
                          etaSeconds: lastJob.etaSeconds)
                    else if (lastJob.status == AppConstants.statusFailed &&
                        lastJob.error.isNotEmpty)
                      Text(lastJob.error,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.red, fontSize: 12.5)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(Icons.folder_outlined,
                            size: 15, color: AppColors.textMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'File will appear in the project output folder '
                            '(KIKSMA_OUTPUT/${folder.isEmpty ? "<Project>" : folder})',
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 12),
                          ),
                        ),
                      ],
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

  Future<void> _preview(Voice v) async {
    setState(() => _previewingId = v.id);
    try {
      final b64 =
          await ref.read(apiProvider).previewVoice(v.id, _previewText);
      final bytes = Uint8List.fromList(base64Decode(b64));
      await _player.stop();
      await _player.play(BytesSource(bytes));
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not play preview: $e', error: true);
    } finally {
      if (mounted) setState(() => _previewingId = null);
    }
  }

  Future<void> _generate() async {
    final voiceId = _voiceId;
    final text = _textCtrl.text.trim();
    if (voiceId == null) {
      showSnack(context, 'Select a Khmer voice first', error: true);
      return;
    }
    if (text.isEmpty) {
      showSnack(context, 'Enter the text to speak', error: true);
      return;
    }
    setState(() => _generating = true);
    try {
      final jobId = await ref.read(apiProvider).generateVoice(
            projectId: _projectId,
            text: text,
            voiceId: voiceId,
            gender: _gender,
            ttsProvider: 'edge',
            speed: _speed,
            pitch: _pitch,
            volume: _volume,
            label: 'Voice_${DateTime.now().millisecondsSinceEpoch % 10000}',
          );
      if (!mounted) return;
      setState(() => _lastJobId = jobId);
      await ref.read(jobsProvider.notifier).refresh();
      showSnack(context, 'Voice generation job #$jobId started');
    } on ApiException catch (e) {
      showSnack(context, e.message, error: true);
    } catch (e) {
      showSnack(context, 'Generation failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  // ============================================================== widgets

  Widget _badge(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(label,
            style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w700)),
      );

  Widget _voiceCard(Voice v) {
    final selected = _voiceId == v.id;
    return KiksmaCard(
      margin: const EdgeInsets.only(bottom: 10),
      onTap: () => setState(() => _voiceId = v.id),
      child: Row(
        children: [
          Icon(
            selected ? Icons.check_circle : Icons.radio_button_unchecked,
            color: selected ? AppColors.cyan : AppColors.textMuted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(v.name,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _badge(
                        v.gender == 'male' ? 'MALE' : 'FEMALE',
                        v.gender == 'male' ? AppColors.cyan : _femaleColor),
                    const SizedBox(width: 6),
                    _badge(v.provider.toUpperCase(), AppColors.blue),
                    if (v.supportsPitch) ...[
                      const SizedBox(width: 6),
                      const Text('PITCH',
                          style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (_previewingId == v.id)
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              icon: const Icon(Icons.play_circle_outline, size: 26),
              color: AppColors.cyan,
              tooltip: 'Preview voice',
              onPressed: () => _preview(v),
            ),
        ],
      ),
    );
  }
}
