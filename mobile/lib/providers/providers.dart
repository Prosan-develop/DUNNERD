/// Global Riverpod providers: connection, projects, jobs (WS + polling), settings.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/database/local_db.dart';
import '../core/network/api_client.dart';
import '../core/network/ws_service.dart';
import '../models/models.dart';

final apiProvider = Provider<ApiClient>((ref) => ApiClient.instance);

// ---------------------------------------------------------------- connection
final connectionProvider =
    NotifierProvider<ConnectionNotifier, AsyncValue<bool>>(ConnectionNotifier.new);

class ConnectionNotifier extends Notifier<AsyncValue<bool>> {
  @override
  AsyncValue<bool> build() {
    _check();
    return const AsyncValue.loading();
  }

  Future<void> _check() async {
    try {
      final ok = await ref.read(apiProvider).ping();
      state = AsyncValue.data(ok);
    } catch (e) {
      state = AsyncValue.data(false);
    }
  }

  Future<void> setBaseUrl(String url) async {
    await AppConfig().setBaseUrl(url);
    await _check();
  }

  Future<void> recheck() => _check();
}

// ---------------------------------------------------------------- projects
final projectsProvider =
    NotifierProvider<ProjectsNotifier, AsyncValue<List<Project>>>(ProjectsNotifier.new);

class ProjectsNotifier extends Notifier<AsyncValue<List<Project>>> {
  @override
  AsyncValue<List<Project>> build() {
    _load();
    return const AsyncValue.loading();
  }

  Future<void> _load({bool fromCacheFirst = true}) async {
    if (fromCacheFirst) {
      try {
        final cached = await LocalDb.instance.loadProjects();
        if (cached.isNotEmpty && state is AsyncLoading) {
          state = AsyncValue.data(
              cached.map((s) => Project.fromJson(jsonDecode(s))).toList());
        }
      } catch (_) {}
    }
    try {
      final projects = await ref.read(apiProvider).listProjects();
      state = AsyncValue.data(projects);
      await LocalDb.instance.saveProjects(
          projects.map((p) => {'id': p.id, 'payload': jsonEncode(p.toJson()), 'updated_at': p.updatedAt}).toList());
    } catch (e, st) {
      if (state is! AsyncData) state = AsyncValue.error(e, st);
    }
  }

  Future<Project> create(String name, {String targetLang = 'km'}) async {
    final p = await ref.read(apiProvider).createProject(name, targetLang: targetLang);
    await _load(fromCacheFirst: false);
    return p;
  }

  Future<void> refresh() => _load(fromCacheFirst: false);

  Future<void> delete(int id, {bool confirm = false}) async {
    await ref.read(apiProvider).deleteProject(id, confirm: confirm);
    await _load(fromCacheFirst: false);
  }
}

// ---------------------------------------------------------------- jobs
final jobsProvider =
    NotifierProvider<JobsNotifier, AsyncValue<List<Job>>>(JobsNotifier.new);

class JobsNotifier extends Notifier<AsyncValue<List<Job>>> {
  StreamSubscription? _wsSub;
  Timer? _poll;

  @override
  AsyncValue<List<Job>> build() {
    ref.onDispose(() {
      _wsSub?.cancel();
      _poll?.cancel();
    });
    _load();
    _listenWs();
    _startPolling();
    return const AsyncValue.loading();
  }

  Future<void> _load() async {
    try {
      final jobs = await ref.read(apiProvider).listJobs();
      state = AsyncValue.data(_sort(jobs));
    } catch (e, st) {
      try {
        final cached = await LocalDb.instance.loadJobs();
        if (cached.isNotEmpty) {
          state = AsyncValue.data(
              _sort(cached.map((s) => Job.fromJson(jsonDecode(s))).toList()));
        } else {
          state = AsyncValue.error(e, st);
        }
      } catch (_) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  void _listenWs() {
    _wsSub?.cancel();
    _wsSub = WsService.instance.stream.listen((event) {
      _applyEvent(event);
    });
    WsService.instance.connect();
  }

  void _startPolling() {
    _poll?.cancel();
    // Poll as a resilient fallback alongside WebSocket: while any job is
    // in flight the list stays fresh even when the WS is unavailable.
    _poll = Timer.periodic(const Duration(seconds: 5), (_) async {
      final jobs = state.valueOrNull;
      final hasActive = jobs != null && jobs.any((j) => !j.isTerminal);
      if (hasActive || state is AsyncError) {
        try {
          final fresh = await ref.read(apiProvider).listJobs();
          state = AsyncValue.data(_sort(fresh));
        } catch (_) {}
      }
    });
  }

  void _applyEvent(JobProgressEvent event) async {
    // Upsert re-reads the current state at write time: no lost updates when
    // two events race (e.g. the unknown-job branch awaited a fetch earlier).
    void upsert(Job job) {
      final now = state.valueOrNull ?? <Job>[];
      state = AsyncValue.data(_sort([job, ...now.where((x) => x.id != job.id)]));
    }

    final existing = (state.valueOrNull ?? <Job>[])
        .where((j) => j.id == event.jobId)
        .toList();
    if (existing.isEmpty) {
      // Unknown job: fetch details once.
      try {
        upsert(await ref.read(apiProvider).getJob(event.jobId));
      } catch (_) {}
      return;
    }
    final j = existing.first;
    // The wire carries per-stage progress; keep what we show monotonic.
    final progress = event.progress != null && (event.progress! > j.progress)
        ? event.progress!
        : j.progress;
    final updated = Job(
      id: j.id,
      projectId: j.projectId,
      videoId: j.videoId,
      type: j.type,
      status: event.status ?? j.status,
      stage: event.stage ?? j.stage,
      progress: progress,
      error: event.error ?? j.error,
      etaSeconds: event.eta ?? j.etaSeconds,
      options: j.options,
      artifacts: event.raw['artifacts'] ?? j.artifacts,
      createdAt: j.createdAt,
      startedAt: j.startedAt,
      finishedAt: j.finishedAt,
    );
    if (updated.isTerminal && !j.isTerminal) {
      // Terminal transition: fetch the authoritative row (artifacts, eta,
      // finished_at are not part of the completion broadcast).
      try {
        final fresh = await ref.read(apiProvider).getJob(event.jobId);
        upsert(fresh);
        await LocalDb.instance.upsertJob(_payload(fresh));
        return;
      } catch (_) {/* fall through to the local merge */}
    }
    upsert(updated);
    if (updated.isTerminal) {
      await LocalDb.instance.upsertJob(_payload(updated));
    }
  }

  Map<String, dynamic> _payload(Job j) => {
        'id': j.id,
        'project_id': j.projectId,
        'type': j.type,
        'status': j.status,
        'stage': j.stage,
        'progress': j.progress,
        'payload': '',
      };

  List<Job> _sort(List<Job> jobs) {
    final list = [...jobs]..sort((a, b) => b.id.compareTo(a.id));
    return list.take(100).toList();
  }

  Future<void> refresh() => _load();

  Future<Job> startTranslation(Map<String, dynamic> options) async {
    final job = await ref.read(apiProvider).startTranslation(options);
    final current = state.valueOrNull ?? <Job>[];
    state = AsyncValue.data(_sort([job, ...current]));
    return job;
  }

  Future<Job> startRecap(Map<String, dynamic> options) async {
    final job = await ref.read(apiProvider).startRecap(options);
    final current = state.valueOrNull ?? <Job>[];
    state = AsyncValue.data(_sort([job, ...current]));
    return job;
  }

  Future<Job> startRender(Map<String, dynamic> options) async {
    final job = await ref.read(apiProvider).startRender(options);
    final current = state.valueOrNull ?? <Job>[];
    state = AsyncValue.data(_sort([job, ...current]));
    return job;
  }

  Future<void> cancel(int jobId) async {
    await ref.read(apiProvider).cancelJob(jobId);
    await _load();
  }

  Future<void> retry(int jobId) async {
    await ref.read(apiProvider).retryJob(jobId);
    await _load();
  }

  Future<void> retryFailed({int? projectId}) async {
    await ref.read(apiProvider).retryFailedJobs(projectId: projectId);
    await _load();
  }
}

// ---------------------------------------------------------------- engine settings
final engineSettingsProvider = NotifierProvider<EngineSettingsNotifier,
    AsyncValue<Map<String, dynamic>>>(EngineSettingsNotifier.new);

class EngineSettingsNotifier extends Notifier<AsyncValue<Map<String, dynamic>>> {
  @override
  AsyncValue<Map<String, dynamic>> build() {
    _load();
    return const AsyncValue.loading();
  }

  Future<void> _load() async {
    try {
      final data = await ref.read(apiProvider).getEngineSettings();
      state = AsyncValue.data((data['settings'] ?? {}) as Map<String, dynamic>);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> update(Map<String, dynamic> partial) async {
    final data = await ref.read(apiProvider).saveEngineSettings(partial);
    state = AsyncValue.data((data['settings'] ?? {}) as Map<String, dynamic>);
  }

  Future<void> refresh() => _load();
}

// ---------------------------------------------------------------- storage
final storageInfoProvider = FutureProvider<StorageInfo>((ref) {
  return ref.watch(apiProvider).storageInfo();
});

// ---------------------------------------------------------------- voices
final voicesProvider =
    FutureProvider<List<Voice>>((ref) => ref.watch(apiProvider).voiceCatalog());

// ---------------------------------------------------------------- provider keys
final providerKeysProvider = NotifierProvider<ProviderKeysNotifier,
    AsyncValue<List<ProviderKeyInfo>>>(ProviderKeysNotifier.new);

class ProviderKeysNotifier
    extends Notifier<AsyncValue<List<ProviderKeyInfo>>> {
  @override
  AsyncValue<List<ProviderKeyInfo>> build() {
    _load();
    return const AsyncValue.loading();
  }

  Future<void> _load() async {
    try {
      state = AsyncValue.data(await ref.read(apiProvider).listProviderKeys());
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> add(String provider, String value, String label) async {
    await ref.read(apiProvider).addProviderKey(provider, value, label: label);
    await _load();
  }

  Future<void> delete(int id) async {
    await ref.read(apiProvider).deleteProviderKey(id);
    await _load();
  }

  Future<void> refresh() => _load();
}

// ---------------------------------------------------------------- history
final historyProvider = NotifierProvider<HistoryNotifier,
    AsyncValue<List<HistoryItem>>>(HistoryNotifier.new);

class HistoryNotifier extends Notifier<AsyncValue<List<HistoryItem>>> {
  @override
  AsyncValue<List<HistoryItem>> build() {
    _load();
    return const AsyncValue.loading();
  }

  Future<void> _load() async {
    try {
      final items = await ref.read(apiProvider).listHistory();
      state = AsyncValue.data(items);
      await LocalDb.instance
          .saveHistory(items.map((h) => jsonEncode(h.detail)).toList());
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> refresh() => _load();
}
