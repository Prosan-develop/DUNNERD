/// Dio-based API client for the KIKSMA backend. All screens talk to the backend
/// exclusively through this class.
import 'dart:io';

import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../../models/models.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, [this.statusCode]);

  @override
  String toString() => message;
}

class ApiClient {
  static final ApiClient instance = ApiClient._();
  ApiClient._() {
    _dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(minutes: 10),
      sendTimeout: const Duration(minutes: 30),
    ));
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        options.baseUrl = AppConfig().baseUrl;
        final token = AppConfig().token;
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (e, handler) {
        if (e.response?.statusCode == 401) {
          // Expired/invalid token: forget it so the next login succeeds instead
          // of every request failing with the stale token.
          AppConfig().setToken(null);
        }
        handler.next(e);
      },
    ));
  }

  late final Dio _dio;

  Future<dynamic> _get(String path, {Map<String, dynamic>? query}) async {
    try {
      final r = await _dio.get(path, queryParameters: query);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<dynamic> _post(String path, {Object? data, Map<String, dynamic>? query}) async {
    try {
      final r = await _dio.post(path, data: data, queryParameters: query);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<dynamic> _put(String path, {Object? data}) async {
    try {
      final r = await _dio.put(path, data: data);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<dynamic> _patch(String path, {Object? data}) async {
    try {
      final r = await _dio.patch(path, data: data);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  Future<dynamic> _delete(String path, {Map<String, dynamic>? query}) async {
    try {
      final r = await _dio.delete(path, queryParameters: query);
      return r.data;
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  ApiException _wrap(DioException e) {
    final code = e.response?.statusCode;
    String msg;
    final data = e.response?.data;
    if (data is Map && data['error'] != null) {
      msg = data['error'].toString();
    } else if (data is Map && data['detail'] != null) {
      msg = data['detail'].toString();
    } else {
      switch (e.type) {
        case DioExceptionType.connectionError:
        case DioExceptionType.connectionTimeout:
          msg = 'Cannot reach the backend. Check your connection and the backend URL in Settings.';
          break;
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          msg = 'The server took too long to respond.';
          break;
        default:
          msg = 'Request failed${code != null ? ' ($code)' : ''}';
      }
    }
    return ApiException(msg, code);
  }

  // ============================ projects & videos ============================
  Future<List<Project>> listProjects() async {
    final data = await _get('/api/projects');
    return ((data['projects'] as List?) ?? [])
        .map((e) => Project.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Project> createProject(String name, {String targetLang = 'km'}) async {
    final data = await _post('/api/projects', data: {'name': name, 'target_lang': targetLang});
    return Project.fromJson(data['project'] as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> getProject(int id) async {
    return (await _get('/api/projects/$id')).cast<String, dynamic>();
  }

  Future<void> updateProject(int id, Map<String, dynamic> settings,
      {String? name}) async {
    await _patch('/api/projects/$id', data: {
      'name': name ?? 'project',
      'settings': settings,
    });
  }

  Future<void> deleteProject(int id, {bool confirm = false}) async {
    await _delete('/api/projects/$id', query: {'confirm': confirm});
  }

  Future<VideoAsset> uploadVideo(int projectId, String filePath,
      {void Function(int, int)? onProgress}) async {
    final form = FormData.fromMap({
      'project_id': projectId,
      'file': await MultipartFile.fromFile(filePath),
    });
    try {
      final r = await _dio.post('/api/videos/upload', data: form,
          onSendProgress: onProgress);
      return VideoAsset.fromJson(r.data['video'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _wrap(e);
    }
  }

  /// Chunked upload with resume support (Phase 14): init → chunks (8 MB) → complete.
  /// A network drop mid-upload retries with the SAME upload_id (the server keeps
  /// received chunks), and missing-chunk reports are re-sent until accepted.
  Future<VideoAsset> uploadResumable(int projectId, String filePath,
      {void Function(int, int)? onProgress}) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw ApiException('File not found: $filePath');
    }
    final total = file.lengthSync();
    const chunkSize = 8 * 1024 * 1024;
    final totalChunks = (total / chunkSize).ceil();
    final init = await initUpload(projectId, file.uri.pathSegments.last, total, totalChunks);
    final uploadId = init['upload_id'] as String;

    Future<void> sendChunks(List<int> indexes, void Function(int) mark) async {
      final raf = file.openSync();
      try {
        for (final i in indexes) {
          final start = i * chunkSize;
          final end = (start + chunkSize).clamp(0, total).toInt();
          raf.setPositionSync(start);
          await uploadChunk(uploadId, i, raf.readSync(end - start));
          mark(end);
        }
      } finally {
        raf.closeSync();
      }
    }

    // Round 0 sends everything; later rounds complete → re-send only the chunks
    // the server reports missing (also recovering from dropped connections).
    for (var round = 0; round < 5; round++) {
      try {
        if (round == 0) {
          await sendChunks(List.generate(totalChunks, (i) => i), (sent) {
            if (onProgress != null) onProgress(sent, total);
          });
        }
        final result = await completeUpload(uploadId);
        if (result['ok'] == true) {
          return VideoAsset.fromJson((result['video'] as Map).cast<String, dynamic>());
        }
        final missing = ((result['missing_chunks'] as List?) ?? const []).cast<int>();
        if (missing.isEmpty) {
          throw ApiException(result['message']?.toString() ?? 'Upload failed to complete');
        }
        await sendChunks(missing, (_) {});
      } on ApiException {
        rethrow; // server definitively refused: retrying cannot help
      } catch (_) {
        // network drop mid-round: same upload_id survives server-side
        if (round == 4) rethrow;
        await Future.delayed(const Duration(seconds: 2));
      }
    }
    throw ApiException('Upload failed after repeated resume attempts');
  }

  Future<Map<String, dynamic>> initUpload(int projectId, String filename,
      int totalSize, int totalChunks) async {
    return (await _post('/api/videos/upload/init', data: {
      'project_id': projectId,
      'filename': filename,
      'total_size': totalSize,
      'total_chunks': totalChunks,
    })).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> uploadChunk(
      String uploadId, int index, List<int> bytes) async {
    final form = FormData.fromMap({
      'upload_id': uploadId,
      'index': index,
      'chunk': MultipartFile.fromBytes(bytes, filename: 'chunk'),
    });
    return (await _dio.post('/api/videos/upload/chunk', data: form))
        .data
        .cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> completeUpload(String uploadId) async {
    final form = FormData.fromMap({'upload_id': uploadId});
    return (await _dio.post('/api/videos/upload/complete', data: form))
        .data
        .cast<String, dynamic>();
  }

  // ============================ transcription / translation ============================
  Future<Job> startTranslation(Map<String, dynamic> options) async {
    final data = await _post('/api/translation/start', data: options);
    return Job.fromJson(data['job'] as Map<String, dynamic>);
  }

  Future<List<SubtitleSegment>> getSegments(int projectId) async {
    final data = await _get('/api/translation/segments/$projectId');
    return ((data['segments'] as List?) ?? [])
        .map((e) => SubtitleSegment.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<String> exportSubtitles(int projectId, String fmt) async {
    final data = await _get('/api/translation/subtitles/$projectId', query: {'fmt': fmt});
    return data['content'] as String;
  }

  // ============================ subtitle studio ============================
  Future<List<SubtitleSegment>> getStudioSubtitles(int projectId) async {
    final data = await _get('/api/subtitles/$projectId');
    return ((data['segments'] as List?) ?? [])
        .map((e) => SubtitleSegment.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> updateSegment(int projectId, int idx, Map<String, dynamic> body) async {
    await _patch('/api/subtitles/$projectId/segment/$idx', data: body);
  }

  Future<void> shiftSubtitles(int projectId, int deltaMs) async {
    await _post('/api/subtitles/$projectId/shift', data: {'delta_ms': deltaMs});
  }

  Future<void> mergeSegments(int projectId, List<int> idxs) async {
    await _post('/api/subtitles/$projectId/merge', data: {'idxs': idxs});
  }

  Future<void> splitSegment(int projectId, int idx, {int? atMs}) async {
    await _post('/api/subtitles/$projectId/split',
        data: {'idx': idx, if (atMs != null) 'at_ms': atMs});
  }

  Future<void> setSubtitleStyle(int projectId, Map<String, dynamic> style) async {
    await _put('/api/subtitles/$projectId/style', data: style);
  }

  Future<String> previewSubtitles(int projectId, String fmt) async {
    final data = await _get('/api/subtitles/$projectId/preview', query: {'fmt': fmt});
    return data['content'] as String;
  }

  Future<int> importSubtitles(int projectId, String content, String fmt) async {
    final data = await _post('/api/subtitles/$projectId/import',
        data: {'content': content, 'fmt': fmt});
    return data['imported'] as int;
  }

  // ============================ speakers ============================
  Future<List<Speaker>> listSpeakers(int projectId) async {
    final data = await _get('/api/speakers/$projectId');
    return ((data['speakers'] as List?) ?? [])
        .map((e) => Speaker.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> updateSpeaker(int speakerId, {String? voiceId, String? gender}) async {
    await _patch('/api/speakers/segment/$speakerId',
        data: {if (voiceId != null) 'voice_id': voiceId, if (gender != null) 'gender': gender});
  }

  Future<void> reassignSegment(int segmentId, int speakerId) async {
    await _post('/api/speakers/reassign',
        data: {'segment_id': segmentId, 'speaker_id': speakerId});
  }

  // ============================ voices / TTS ============================
  Future<List<Voice>> voiceCatalog() async {
    final data = await _get('/api/voices/catalog');
    return ((data['voices'] as List?) ?? [])
        .map((e) => Voice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<String> previewVoice(String voiceId, String text) async {
    final data = await _post(
        '/api/voices/preview',
        query: {'voice_id': voiceId, 'text': text});
    return data['audio_base64'] as String;
  }

  Future<int> generateVoice({
    int? projectId,
    required String text,
    required String voiceId,
    String gender = 'female',
    String ttsProvider = 'edge',
    double speed = 1.0,
    double pitch = 0.0,
    double volume = 1.0,
    String label = 'Generated',
  }) async {
    final data = await _post('/api/voices/generate', data: {
      'project_id': projectId,
      'text': text,
      'voice_id': voiceId,
      'gender': gender,
      'tts_provider': ttsProvider,
      'speaking_speed': speed,
      'pitch': pitch,
      'volume': volume,
      'export_mp3': true,
      'label': label,
    });
    return data['job_id'] as int;
  }

  // ============================ recap ============================
  Future<Job> startRecap(Map<String, dynamic> options) async {
    final data = await _post('/api/recap/start', data: options);
    return Job.fromJson(data['job'] as Map<String, dynamic>);
  }

  Future<RecapScript?> getRecapScript(int projectId) async {
    try {
      final data = await _get('/api/recap/script/$projectId');
      return RecapScript.fromJson(data.cast<String, dynamic>());
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<void> updateRecapParagraph(int projectId, int index, String text) async {
    await _put('/api/recap/script/$projectId/paragraph',
        data: {'index': index, 'text': text});
  }

  Future<String> regenerateRecapParagraph(int projectId, int index) async {
    final data = await _post('/api/recap/script/$projectId/regenerate',
        data: {'index': index});
    return data['text'] as String;
  }

  // ============================ render ============================
  Future<Job> startRender(Map<String, dynamic> options) async {
    final data = await _post('/api/render/start', data: options);
    return Job.fromJson(data['job'] as Map<String, dynamic>);
  }

  // ============================ jobs ============================
  Future<List<Job>> listJobs({int? projectId, String? status}) async {
    final data = await _get('/api/jobs', query: {
      if (projectId != null) 'project_id': projectId,
      if (status != null) 'status': status,
    });
    return ((data['jobs'] as List?) ?? [])
        .map((e) => Job.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Job> getJob(int jobId) async {
    final data = await _get('/api/jobs/$jobId');
    return Job.fromJson(data['job'] as Map<String, dynamic>);
  }

  Future<void> cancelJob(int jobId) async {
    await _post('/api/jobs/$jobId/cancel');
  }

  Future<void> retryJob(int jobId) async {
    await _post('/api/jobs/$jobId/retry');
  }

  Future<void> retryFailedJobs({int? projectId}) async {
    await _post('/api/jobs/retry-failed',
        query: {if (projectId != null) 'project_id': projectId});
  }

  Future<void> pauseQueue() async => _post('/api/jobs/queue/pause');
  Future<void> resumeQueue() async => _post('/api/jobs/queue/resume');

  // ============================ settings / providers / history ============================
  Future<Map<String, dynamic>> getEngineSettings() async {
    return (await _get('/api/settings')).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> saveEngineSettings(Map<String, dynamic> partial) async {
    return (await _put('/api/settings', data: {'settings': partial}))
        .cast<String, dynamic>();
  }

  Future<StorageInfo> storageInfo() async {
    return StorageInfo.fromJson((await _get('/api/settings/storage')).cast<String, dynamic>());
  }

  Future<List<ProviderKeyInfo>> listProviderKeys() async {
    final data = await _get('/api/providers/keys');
    return ((data['keys'] as List?) ?? [])
        .map((e) => ProviderKeyInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int> addProviderKey(String provider, String value, {String label = ''}) async {
    final data = await _post('/api/providers/keys',
        data: {'provider': provider, 'value': value, 'label': label});
    return data['id'] as int;
  }

  Future<void> deleteProviderKey(int keyId) async {
    await _delete('/api/providers/keys/$keyId');
  }

  Future<bool> testProviderKey(int keyId) async {
    final data = await _post('/api/providers/keys/$keyId/test');
    return data['ok'] == true;
  }

  Future<Map<String, dynamic>> providerStatus() async {
    return (await _get('/api/providers/status')).cast<String, dynamic>();
  }

  Future<List<HistoryItem>> listHistory({int? projectId}) async {
    final data = await _get('/api/history',
        query: {if (projectId != null) 'project_id': projectId});
    return ((data['history'] as List?) ?? [])
        .map((e) => HistoryItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ============================ auth / health ============================
  Future<bool> ping() async {
    try {
      await _dio.get('${AppConfig().baseUrl}/health',
          options: Options(sendTimeout: const Duration(seconds: 5)));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> login(String email, String password) async {
    final data = await _post('/api/auth/login', data: {'email': email, 'password': password});
    return data['token'] as String;
  }

  Future<String> register(String email, String password) async {
    final data = await _post('/api/auth/register', data: {'email': email, 'password': password});
    return data['token'] as String;
  }

  void dispose() => _dio.close();
}
