/// Phase 12 — Provider status overview + encrypted API key management.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../utils/utils.dart';
import '../../widgets/widgets.dart';

final providerStatusProvider = FutureProvider<Map<String, dynamic>>(
    (ref) => ref.watch(apiProvider).providerStatus());

class ApiManagementScreen extends ConsumerStatefulWidget {
  const ApiManagementScreen({super.key});

  @override
  ConsumerState<ApiManagementScreen> createState() =>
      _ApiManagementScreenState();
}

class _ApiManagementScreenState extends ConsumerState<ApiManagementScreen> {
  static const List<(String, String, IconData)> _services = [
    ('gemini', 'Gemini Translator', Icons.auto_awesome),
    ('edge_tts', 'Edge TTS', Icons.record_voice_over),
    ('google_tts', 'Google Cloud TTS', Icons.graphic_eq),
    ('pyannote', 'Pyannote Diarization', Icons.groups),
  ];

  int? _testingId;

  void _refresh() {
    ref.invalidate(providerStatusProvider);
    ref.read(providerKeysProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final statusAsync = ref.watch(providerStatusProvider);
    final keysAsync = ref.watch(providerKeysProvider);
    final keys = keysAsync.valueOrNull ?? const <ProviderKeyInfo>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('API Management'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _refresh,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          statusAsync.when(
            data: _statusSection,
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Column(
              children: [
                Text('Failed to load provider status: $e',
                    style:
                        const TextStyle(color: AppColors.red, fontSize: 13)),
                const SizedBox(height: 10),
                GhostButton('Retry',
                    icon: Icons.refresh,
                    onPressed: () => ref.invalidate(providerStatusProvider)),
              ],
            ),
          ),

          SectionHeader('API Keys', subtitle: '${keys.length} stored'),
          keysAsync.when(
            data: (list) => list.isEmpty
                ? const EmptyState(
                    icon: Icons.key_off,
                    title: 'No API keys',
                    subtitle:
                        'Add a Gemini, Google TTS or Pyannote key to unlock premium features.',
                  )
                : Column(
                    children: [for (final k in list) _keyCard(k)],
                  ),
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Column(
              children: [
                Text('Failed to load keys: $e',
                    style:
                        const TextStyle(color: AppColors.red, fontSize: 13)),
                const SizedBox(height: 10),
                GhostButton('Retry',
                    icon: Icons.refresh,
                    onPressed: () =>
                        ref.read(providerKeysProvider.notifier).refresh()),
              ],
            ),
          ),
          const SizedBox(height: 8),
          PrimaryActionButton(
            label: 'Add API Key',
            icon: Icons.add,
            color: AppColors.cyan,
            onPressed: _addKeySheet,
            expanded: true,
          ),

          // Optional recent-usage feed straight from the status payload.
          if (statusAsync.valueOrNull != null)
            ..._recentUsage(statusAsync.valueOrNull!),
        ],
      ),
    );
  }

  // ============================================================= widgets

  Widget _statusSection(Map<String, dynamic> status) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader('Provider Status'),
        KiksmaCard(
          child: Column(
            children: [
              for (var i = 0; i < _services.length; i++) ...[
                if (i > 0) const Divider(),
                _serviceRow(status, _services[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _serviceRow(
      Map<String, dynamic> status, (String, String, IconData) svc) {
    final name = svc.$1;
    final label = svc.$2;
    final icon = svc.$3;
    final known = status.containsKey(name);
    final v = status[name];
    final ok = _svcOk(v);
    final source = _svcSource(v);
    final dotColor = !known
        ? AppColors.amber
        : ok
            ? AppColors.green
            : AppColors.red;
    final stateLabel = !known
        ? 'UNKNOWN'
        : ok
            ? 'ONLINE'
            : 'OFFLINE';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
                border: Border.all(
                    color: dotColor.withValues(alpha: 0.5), width: 1.5)),
          ),
          const SizedBox(width: 10),
          Icon(icon, size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
                Text(
                  source.isNotEmpty
                      ? source
                      : (known ? (ok ? 'Ready' : 'Not configured') : 'No data from backend'),
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          Text(stateLabel,
              style: TextStyle(
                  color: dotColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6)),
        ],
      ),
    );
  }

  Widget _keyCard(ProviderKeyInfo k) {
    final kind = switch (k.status) {
      'ok' => JobStatusKind.success,
      'failed' => JobStatusKind.error,
      _ => JobStatusKind.waiting,
    };
    final title = k.label.isEmpty ? 'Key #${k.id}' : k.label;
    return KiksmaCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _providerBadge(k.provider),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
              ),
              StatusChip(k.status.isEmpty ? 'untested' : k.status,
                  kind: kind, small: true),
            ],
          ),
          const SizedBox(height: 8),
          Text(k.masked.isEmpty ? '••••••••' : k.masked,
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  letterSpacing: 0.5)),
          const SizedBox(height: 8),
          Row(
            children: [
              if (k.isActive)
                const Text('ACTIVE',
                    style: TextStyle(
                        color: AppColors.cyan,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800)),
              const Spacer(),
              if (_testingId == k.id)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                IconButton(
                  icon: const Icon(Icons.bolt, size: 20),
                  color: AppColors.amber,
                  tooltip: 'Test key against the backend',
                  onPressed: () => _testKey(k),
                ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                color: AppColors.red,
                tooltip: 'Delete key',
                onPressed: () => _deleteKey(k),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _providerBadge(String provider) {
    final color = switch (provider) {
      'gemini' => AppColors.blue,
      'google_tts' => AppColors.green,
      'pyannote' => AppColors.amber,
      _ => AppColors.cyan,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(provider.toUpperCase(),
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.w800)),
    );
  }

  List<Widget> _recentUsage(Map<String, dynamic> status) {
    final ru = status['recent_usage'];
    if (ru is! List || ru.isEmpty) return [];
    return [
      SectionHeader('Recent Usage'),
      KiksmaCard(
        child: Column(
          children: [
            for (final e in ru) _usageRow(e),
          ],
        ),
      ),
    ];
  }

  Widget _usageRow(dynamic e) {
    if (e is! Map) return const SizedBox.shrink();
    final provider = (e['provider'] ?? '').toString();
    final kind = (e['kind'] ?? e['event'] ?? '').toString();
    final tokens = (e['tokens'] ?? e['token_count'] ?? '').toString();
    final at = Formatters.timestamp((e['at'] ?? e['created_at'] ?? '').toString());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.receipt_long, size: 15, color: AppColors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text('$provider · $kind',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textPrimary, fontSize: 13)),
          ),
          Text(tokens.isEmpty ? '—' : '$tokens tok',
              style: const TextStyle(
                  color: AppColors.cyan,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
          const SizedBox(width: 10),
          Text(at,
              style:
                  const TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ],
      ),
    );
  }

  // ============================================================== actions

  Future<void> _testKey(ProviderKeyInfo k) async {
    setState(() => _testingId = k.id);
    try {
      final ok = await ref.read(apiProvider).testProviderKey(k.id);
      await ref.read(providerKeysProvider.notifier).refresh();
      if (mounted) {
        showSnack(context,
            ok ? 'Key #${k.id} works' : 'Key #${k.id} failed the backend test',
            error: !ok);
      }
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _testingId = null);
    }
  }

  Future<void> _deleteKey(ProviderKeyInfo k) async {
    final title = k.label.isEmpty ? 'Key #${k.id}' : k.label;
    final ok = await confirmDialog(
      context,
      'Delete API Key',
      'Delete the ${k.provider} key "$title"? This cannot be undone.',
      confirmLabel: 'Delete',
      dangerous: true,
    );
    if (!ok) return;
    try {
      await ref.read(providerKeysProvider.notifier).delete(k.id);
      if (mounted) showSnack(context, 'Key deleted');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _addKeySheet() async {
    String provider = 'gemini';
    final labelCtrl = TextEditingController();
    final valueCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setS) => Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.vpn_key_outlined,
                        size: 20, color: AppColors.cyan),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('Add API Key',
                          style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                DropdownSetting<String>(
                  title: 'Provider',
                  value: provider,
                  options: const {
                    'gemini': 'Gemini (translation & recap)',
                    'google_tts': 'Google Cloud TTS',
                    'pyannote': 'Pyannote (speaker diarization)',
                  },
                  onChanged: (v) => setS(() => provider = v ?? 'gemini'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Label (optional)',
                    hintText: 'e.g. Personal Gemini key',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: valueCtrl,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  validator: Validators.apiKey,
                  decoration: const InputDecoration(
                    labelText: 'API Key',
                    hintText: 'Paste the secret key',
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Keys are encrypted at rest on the backend and never returned in full.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
                const SizedBox(height: 14),
                PrimaryActionButton(
                  label: 'Save Key',
                  icon: Icons.check,
                  onPressed: () async {
                    if (!(formKey.currentState?.validate() ?? false)) return;
                    try {
                      await ref
                          .read(providerKeysProvider.notifier)
                          .add(provider, valueCtrl.text.trim(), labelCtrl.text.trim());
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) showSnack(context, 'API key added');
                    } on ApiException catch (e) {
                      if (mounted) showSnack(context, e.message, error: true);
                    } catch (e) {
                      if (mounted) showSnack(context, '$e', error: true);
                    }
                  },
                  expanded: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    labelCtrl.dispose();
    valueCtrl.dispose();
  }

  // ============================================================== helpers

  bool _svcOk(dynamic v) {
    if (v == true) return true;
    if (v is Map) {
      return v['configured'] == true ||
          v['available'] == true ||
          v['ok'] == true ||
          v['active'] == true ||
          v['status'] == 'ok';
    }
    return false;
  }

  String _svcSource(dynamic v) {
    if (v is Map) {
      return (v['source'] ?? v['via'] ?? '').toString();
    }
    return '';
  }
}
