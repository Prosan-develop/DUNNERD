/// Phases 4+5 — Backend connection, account auth and engine configuration.
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/app_constants.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../utils/utils.dart';
import '../../widgets/widgets.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const Map<String, dynamic> _stemDefaults = {
    'vocals': true,
    'background_music': true,
    'drums': false,
    'bass': false,
    'other': false,
  };

  late final TextEditingController _urlCtrl =
      TextEditingController(text: AppConfig().baseUrl);
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _geminiCtrl = TextEditingController();
  final FocusNode _geminiFocus = FocusNode();

  Map<String, dynamic> _draft = {};
  Map<String, dynamic> _lastRemote = {};
  Map<String, dynamic> _stemParts = Map<String, dynamic>.from(_stemDefaults);
  bool _saving = false;
  bool _testing = false;
  bool _obscure = true;
  String? _authBusy;
  String? _token;

  @override
  void initState() {
    super.initState();
    _token = AppConfig().token;
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _geminiCtrl.dispose();
    _geminiFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ draft helpers

  String _s(String key, String def) {
    final v = _draft[key];
    if (v == null) return def;
    final s = v.toString();
    return s.isEmpty ? def : s;
  }

  bool _b(String key, bool def) {
    final v = _draft[key];
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v == 'true' || v == '1' || v == 'yes';
    return def;
  }

  void _set(String key, Object value) => _draft[key] = value;

  String _speedKey() {
    final raw = _draft['speaking_speed'];
    final v = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 1.0;
    for (final s in AppConstants.speakingSpeeds) {
      if ((s - v).abs() < 0.01) return '$s';
    }
    return '1.0';
  }

  double _offsetValue() {
    final raw = _draft['audio_offset_ms'];
    final v = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0;
    return v.clamp(-2000.0, 2000.0).toDouble();
  }

  // ================================================================== build

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(engineSettingsProvider);
    final storageAsync = ref.watch(storageInfoProvider);

    // Sync a local editable draft whenever fresh settings arrive.
    final remote = settingsAsync.valueOrNull;
    if (remote != null && !mapEquals(remote, _lastRemote)) {
      _lastRemote = Map<String, dynamic>.from(remote);
      _draft = Map<String, dynamic>.from(remote);
      final sp = _draft['stem_parts'];
      _stemParts = sp is Map
          ? Map<String, dynamic>.from(sp)
          : Map<String, dynamic>.from(_stemDefaults);
      _draft['stem_parts'] = _stemParts;
      final gm = _s('gemini_model', '');
      if (_geminiCtrl.text != gm && !_geminiFocus.hasFocus) {
        _geminiCtrl.text = gm;
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _connectionCard(),
          _authCard(),
          if (_draft.isEmpty) ...[
            if (settingsAsync.isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (settingsAsync.hasError) ...[
              Text('Failed to load engine settings: ${settingsAsync.error}',
                  style: const TextStyle(color: AppColors.red, fontSize: 13)),
              const SizedBox(height: 10),
              GhostButton('Retry',
                  icon: Icons.refresh,
                  onPressed: () =>
                      ref.read(engineSettingsProvider.notifier).refresh()),
            ],
          ] else ...[
            _section('Translator', [
              DropdownSetting<String>(
                title: 'Translator Engine',
                value: _s('translator', 'gemini_high'),
                options: AppConstants.translators,
                onChanged: (v) =>
                    setState(() => _set('translator', v ?? 'gemini_high')),
              ),
              SwitchSetting(
                title: 'Auto-Switch Model',
                subtitle: 'Fall back to another model when quality drops',
                value: _b('auto_switch_model', true),
                onChanged: (v) =>
                    setState(() => _set('auto_switch_model', v)),
              ),
              TextField(
                controller: _geminiCtrl,
                focusNode: _geminiFocus,
                decoration: const InputDecoration(
                    labelText: 'Gemini Model (optional custom)'),
                onChanged: (v) => _set('gemini_model', v),
              ),
            ]),
            _section('Quality', [
              DropdownSetting<String>(
                title: 'Quality Mode',
                value: _s('quality_mode', 'standard'),
                options: AppConstants.qualityModes,
                onChanged: (v) =>
                    setState(() => _set('quality_mode', v ?? 'standard')),
              ),
              DropdownSetting<String>(
                title: 'Whisper Mode',
                value: _s('whisper_mode', 'auto_rescue'),
                options: AppConstants.whisperModes,
                onChanged: (v) =>
                    setState(() => _set('whisper_mode', v ?? 'auto_rescue')),
              ),
              DropdownSetting<String>(
                title: 'Whisper Diagnostics',
                value: _s('whisper_diagnostics', 'basic'),
                options: AppConstants.whisperDiagnostics,
                onChanged: (v) =>
                    setState(() => _set('whisper_diagnostics', v ?? 'basic')),
              ),
            ]),
            _section('Translation', [
              DropdownSetting<String>(
                title: 'Translation Mode',
                value: _s('translation_mode', 'natural'),
                options: AppConstants.translationModes,
                onChanged: (v) =>
                    setState(() => _set('translation_mode', v ?? 'natural')),
              ),
              DropdownSetting<String>(
                title: 'Target Language',
                value: _s('target_lang', 'km'),
                options: AppConstants.supportedLanguages,
                onChanged: (v) => setState(() => _set('target_lang', v ?? 'km')),
              ),
            ]),
            _section('TTS & Voice', [
              DropdownSetting<String>(
                title: 'TTS Provider',
                value: _s('tts_provider', 'edge'),
                options: AppConstants.ttsProviders,
                onChanged: (v) => setState(() => _set('tts_provider', v ?? 'edge')),
              ),
              DropdownSetting<String>(
                title: 'Voice Gender',
                value: _s('voice_gender', 'auto'),
                options: AppConstants.voiceGenders,
                onChanged: (v) => setState(() => _set('voice_gender', v ?? 'auto')),
              ),
              DropdownSetting<String>(
                title: 'Diarization',
                value: _s('diarization', 'speaker_diarization'),
                options: AppConstants.diarizationOptions,
                onChanged: (v) => setState(
                    () => _set('diarization', v ?? 'speaker_diarization')),
              ),
              SwitchSetting(
                title: 'Review Uncertain Speakers',
                subtitle: 'Flag low-confidence speaker assignments for review',
                value: _b('review_uncertain_speakers', false),
                onChanged: (v) =>
                    setState(() => _set('review_uncertain_speakers', v)),
              ),
            ]),
            _section('Audio & Timing', [
              DropdownSetting<String>(
                title: 'Speaking Speed',
                value: _speedKey(),
                options: {
                  for (final v in AppConstants.speakingSpeeds) '$v': '${v}x',
                },
                onChanged: (v) => setState(
                    () => _set('speaking_speed', double.tryParse(v ?? '1.0') ?? 1.0)),
              ),
              DropdownSetting<String>(
                title: 'Timing Sync',
                value: _s('timing_sync', 'auto_match'),
                options: AppConstants.timingSyncModes,
                onChanged: (v) =>
                    setState(() => _set('timing_sync', v ?? 'auto_match')),
              ),
              SwitchSetting(
                title: 'Fix Rushed Lines',
                subtitle: 'Stretch lines that are too fast to be natural',
                value: _b('fix_rushed_lines', true),
                onChanged: (v) => setState(() => _set('fix_rushed_lines', v)),
              ),
              DropdownSetting<String>(
                title: 'Recap Flow Mode',
                value: _s('recap_flow_mode', 'recap_only'),
                options: AppConstants.recapFlowModes,
                onChanged: (v) =>
                    setState(() => _set('recap_flow_mode', v ?? 'recap_only')),
              ),
              LabeledSlider(
                title: 'Audio Offset',
                value: _offsetValue(),
                min: -2000,
                max: 2000,
                divisions: 40,
                display: (v) =>
                    '${v >= 0 ? '+' : ''}${v.toStringAsFixed(0)} ms',
                onChanged: (v) => setState(() => _set('audio_offset_ms', v.round())),
              ),
              SwitchSetting(
                title: 'Merge Segments',
                subtitle: 'Automatically merge tiny adjacent segments',
                value: _b('merge_segments', true),
                onChanged: (v) => setState(() => _set('merge_segments', v)),
              ),
              DropdownSetting<String>(
                title: 'Separate Mode',
                value: _s('separate_mode', 'cpu'),
                options: AppConstants.separateModes,
                onChanged: (v) => setState(() => _set('separate_mode', v ?? 'cpu')),
              ),
            ]),
            _section('Stems — AI Stem Separator', [
              for (final key in _stemDefaults.keys)
                SwitchSetting(
                  title: _stemLabel(key),
                  subtitle: 'Keep this stem in the separated audio bundle',
                  value: _stemParts[key] == true,
                  onChanged: (v) => setState(() => _stemParts[key] = v),
                ),
            ]),
            _section('Render', [
              DropdownSetting<String>(
                title: 'Resolution',
                value: _s('resolution', '1080p'),
                options: {
                  for (final r in AppConstants.resolutions) r: r.toUpperCase(),
                },
                onChanged: (v) => setState(() => _set('resolution', v ?? '1080p')),
              ),
              DropdownSetting<String>(
                title: 'Aspect Ratio',
                value: _s('aspect', 'original'),
                options: {
                  for (final a in AppConstants.aspects) a: a,
                },
                onChanged: (v) => setState(() => _set('aspect', v ?? 'original')),
              ),
              DropdownSetting<String>(
                title: 'Video Codec',
                value: _s('codec', 'h264'),
                options: {
                  for (final c in AppConstants.codecs) c: c.toUpperCase(),
                },
                onChanged: (v) => setState(() => _set('codec', v ?? 'h264')),
              ),
              DropdownSetting<String>(
                title: 'Encoder',
                value: _s('encoder', 'hardware'),
                options: AppConstants.encoders,
                onChanged: (v) =>
                    setState(() => _set('encoder', v ?? 'hardware')),
              ),
              SwitchSetting(
                title: 'Burn Subtitles',
                subtitle: 'Render translated subtitles into the video',
                value: _b('burn_subtitles', false),
                onChanged: (v) => setState(() => _set('burn_subtitles', v)),
              ),
            ]),
            const SizedBox(height: 14),
            PrimaryActionButton(
              label: _saving ? 'Saving…' : 'Save Engine Settings',
              icon: Icons.save,
              onPressed: _saving ? null : _saveSettings,
              expanded: true,
            ),
          ],

          _integrationsTile(),
          _storageCard(storageAsync),
          _aboutCard(),
        ],
      ),
    );
  }

  // ================================================================ cards

  Widget _section(String title, List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title),
          KiksmaCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      );

  Widget _connectionCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Backend Connection',
            subtitle: 'KIKSMA server URL on this network'),
        KiksmaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Backend URL',
                  hintText: 'http://10.0.2.2:8000',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _testing
                        ? const Center(
                            child: SizedBox(
                                width: 22,
                                height: 22,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2)))
                        : GhostButton('Test',
                            icon: Icons.wifi_tethering,
                            onPressed: _testConnection),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GhostButton('Save',
                        icon: Icons.save_outlined, onPressed: _saveUrl),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'The app talks to the backend over HTTP + WebSocket for live job progress.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _authCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Account', subtitle: 'Optional multi-device sync'),
        KiksmaCard(
          child: _token == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                          labelText: 'Email', hintText: 'you@example.com'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passwordCtrl,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        suffixIcon: IconButton(
                          icon: Icon(_obscure
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined),
                          onPressed: () =>
                              setState(() => _obscure = !_obscure),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _authBusy == 'login'
                              ? const Center(
                                  child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2)))
                              : GhostButton('Login',
                                  icon: Icons.login, onPressed: () => _auth('login')),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _authBusy == 'register'
                              ? const Center(
                                  child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2)))
                              : GhostButton('Register',
                                  icon: Icons.person_add_alt_1_outlined,
                                  onPressed: () => _auth('register')),
                        ),
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    const Icon(Icons.verified_user_outlined,
                        color: AppColors.green, size: 20),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Signed in — token stored securely on this device.',
                        style: TextStyle(
                            color: AppColors.textSecondary, fontSize: 12.5),
                      ),
                    ),
                    GhostButton('Logout',
                        icon: Icons.logout,
                        color: AppColors.red,
                        onPressed: _logout),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _integrationsTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Integrations'),
        KiksmaCard(
          onTap: () => context.push('/settings/api'),
          child: Row(
            children: [
              const Icon(Icons.vpn_key_outlined, color: AppColors.cyan),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('API Management',
                        style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                    SizedBox(height: 2),
                    Text('Gemini, Google TTS and Pyannote keys',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 12)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ],
    );
  }

  Widget _storageCard(AsyncValue<StorageInfo> storageAsync) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Storage', subtitle: 'Backend disk usage'),
        storageAsync.when(
          data: (s) => KiksmaCard(
            child: Column(
              children: [
                _storageRow('Disk Total', s.totalHuman),
                const Divider(),
                _storageRow('Disk Free', s.freeHuman),
                const Divider(),
                _storageRow('Outputs Used', s.outputsHuman),
              ],
            ),
          ),
          loading: () => const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Column(
            children: [
              Text('Storage info unavailable: $e',
                  style: const TextStyle(color: AppColors.red, fontSize: 12.5)),
              const SizedBox(height: 8),
              GhostButton('Retry',
                  icon: Icons.refresh,
                  onPressed: () => ref.invalidate(storageInfoProvider)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _storageRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Text(label,
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13)),
            const Spacer(),
            Text(value,
                style: const TextStyle(
                    color: AppColors.cyan,
                    fontSize: 13,
                    fontWeight: FontWeight.w700)),
          ],
        ),
      );

  Widget _aboutCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('About'),
        KiksmaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppConstants.appName,
                  style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'Version ${AppConstants.appVersion} · Khmer AI Video Translator & Story Recap',
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 12.5),
              ),
              const SizedBox(height: 4),
              const Text(
                'Theme: Midnight Blue dark (Material 3) with bundled Noto Sans Khmer.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // =============================================================== actions

  Future<void> _testConnection() async {
    final err = Validators.url(_urlCtrl.text);
    if (err != null) {
      showSnack(context, err, error: true);
      return;
    }
    setState(() => _testing = true);
    try {
      await AppConfig().setBaseUrl(_urlCtrl.text.trim());
      final ok = await ref.read(apiProvider).ping();
      showSnack(context, ok ? 'Backend reachable ✓' : 'Backend did not respond',
          error: !ok);
    } catch (e) {
      showSnack(context, 'Test failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _saveUrl() async {
    final err = Validators.url(_urlCtrl.text);
    if (err != null) {
      showSnack(context, err, error: true);
      return;
    }
    try {
      await ref.read(connectionProvider.notifier).setBaseUrl(_urlCtrl.text.trim());
      showSnack(context, 'Backend URL saved');
    } catch (e) {
      showSnack(context, 'Save failed: $e', error: true);
    }
  }

  Future<void> _auth(String mode) async {
    final email = _emailCtrl.text.trim();
    final pass = _passwordCtrl.text;
    if (email.isEmpty || pass.isEmpty) {
      showSnack(context, 'Email and password are required', error: true);
      return;
    }
    setState(() => _authBusy = mode);
    try {
      final api = ref.read(apiProvider);
      final token =
          mode == 'login' ? await api.login(email, pass) : await api.register(email, pass);
      await AppConfig().setToken(token);
      if (!mounted) return;
      setState(() => _token = token);
      ref.read(engineSettingsProvider.notifier).refresh();
      showSnack(context, mode == 'login' ? 'Logged in' : 'Account created');
    } on ApiException catch (e) {
      showSnack(context, e.message, error: true);
    } catch (e) {
      showSnack(context, 'Authentication failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _authBusy = null);
    }
  }

  Future<void> _logout() async {
    await AppConfig().setToken(null);
    if (!mounted) return;
    setState(() => _token = null);
    showSnack(context, 'Logged out');
  }

  Future<void> _saveSettings() async {
    setState(() => _saving = true);
    try {
      final payload = Map<String, dynamic>.from(_draft);
      payload['stem_parts'] = Map<String, dynamic>.from(_stemParts);
      payload['gemini_model'] = _geminiCtrl.text.trim();
      await ref.read(engineSettingsProvider.notifier).update(payload);
      showSnack(context, 'Engine settings saved');
    } on ApiException catch (e) {
      showSnack(context, e.message, error: true);
    } catch (e) {
      showSnack(context, 'Save failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _stemLabel(String key) => switch (key) {
        'vocals' => 'Vocals',
        'background_music' => 'Background Music',
        'drums' => 'Drums',
        'bass' => 'Bass',
        'other' => 'Other',
        _ => key,
      };
}
