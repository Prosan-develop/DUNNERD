/// Data models matching the backend API responses.
library models;

class Project {
  final int id;
  final String name;
  final String safeFolder;
  final String videoTitle;
  final String sourceLang;
  final String targetLang;
  final String status;
  final Map<String, dynamic> settings;
  final String createdAt;
  final String updatedAt;
  final List<VideoAsset> videos;

  Project({
    required this.id,
    required this.name,
    required this.safeFolder,
    required this.videoTitle,
    required this.sourceLang,
    required this.targetLang,
    required this.status,
    required this.settings,
    required this.createdAt,
    required this.updatedAt,
    required this.videos,
  });

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j['id'] as int,
        name: (j['name'] ?? '') as String,
        safeFolder: (j['safe_folder'] ?? '') as String,
        videoTitle: (j['video_title'] ?? '') as String,
        sourceLang: (j['source_lang'] ?? 'auto') as String,
        targetLang: (j['target_lang'] ?? 'km') as String,
        status: (j['status'] ?? 'created') as String,
        settings: (j['settings'] ?? <String, dynamic>{}) as Map<String, dynamic>,
        createdAt: (j['created_at'] ?? '') as String,
        updatedAt: (j['updated_at'] ?? '') as String,
        videos: ((j['videos'] as List?) ?? [])
            .map((v) => VideoAsset.fromJson(v as Map<String, dynamic>))
            .toList(),
      );

  VideoAsset? get mainVideo => videos.isNotEmpty ? videos.first : null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'safe_folder': safeFolder,
        'video_title': videoTitle,
        'source_lang': sourceLang,
        'target_lang': targetLang,
        'status': status,
        'settings': settings,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'videos': videos.map((v) => {
              'id': v.id,
              'filename': v.filename,
              'size_bytes': v.sizeBytes,
              'size_human': v.sizeHuman,
              'duration_s': v.durationS,
              'width': v.width,
              'height': v.height,
              'language': v.language,
            }).toList(),
      };
}

class VideoAsset {
  final int id;
  final String filename;
  final int sizeBytes;
  final String sizeHuman;
  final double durationS;
  final int width;
  final int height;
  final String language;

  VideoAsset({
    required this.id,
    required this.filename,
    required this.sizeBytes,
    required this.sizeHuman,
    required this.durationS,
    required this.width,
    required this.height,
    required this.language,
  });

  factory VideoAsset.fromJson(Map<String, dynamic> j) => VideoAsset(
        id: j['id'] as int,
        filename: (j['filename'] ?? j['original_filename'] ?? '') as String,
        sizeBytes: (j['size_bytes'] ?? 0) as int,
        sizeHuman: (j['size_human'] ?? '') as String,
        durationS: _d(j['duration_s']),
        width: (j['width'] ?? 0) as int,
        height: (j['height'] ?? 0) as int,
        language: (j['language'] ?? 'auto') as String,
      );

  String get resolutionLabel => width > 0 ? '${width}x$height' : '—';
}

class Job {
  final int id;
  final int? projectId;
  final int? videoId;
  final String type; // translate|recap|render|tts
  final String status;
  final String stage;
  final double progress;
  final String error;
  final double? etaSeconds;
  final Map<String, dynamic> options;
  final Map<String, dynamic> artifacts;
  final String createdAt;
  final String startedAt;
  final String finishedAt;

  Job({
    required this.id,
    required this.projectId,
    required this.videoId,
    required this.type,
    required this.status,
    required this.stage,
    required this.progress,
    required this.error,
    required this.etaSeconds,
    required this.options,
    required this.artifacts,
    required this.createdAt,
    required this.startedAt,
    required this.finishedAt,
  });

  factory Job.fromJson(Map<String, dynamic> j) => Job(
        id: j['id'] as int,
        projectId: j['project_id'] as int?,
        videoId: j['video_id'] as int?,
        type: (j['type'] ?? '') as String,
        status: (j['status'] ?? '') as String,
        stage: (j['stage'] ?? '') as String,
        progress: _d(j['progress']),
        error: (j['error'] ?? '') as String,
        etaSeconds: j['eta_seconds'] == null ? null : _d(j['eta_seconds']),
        options: (j['options'] ?? <String, dynamic>{}) as Map<String, dynamic>,
        artifacts: (j['artifacts'] ?? <String, dynamic>{}) as Map<String, dynamic>,
        createdAt: (j['created_at'] ?? '') as String,
        startedAt: (j['started_at'] ?? '') as String,
        finishedAt: (j['finished_at'] ?? '') as String,
      );

  bool get isTerminal =>
      status == 'completed' || status == 'failed' || status == 'cancelled';
}

class SubtitleSegment {
  final int idx;
  final int id;
  final int startMs;
  final int endMs;
  final String originalText;
  final String translatedText;
  final int? speakerId;
  final String voiceId;
  final bool uncertain;
  final bool edited;

  SubtitleSegment({
    required this.idx,
    this.id = 0,
    required this.startMs,
    required this.endMs,
    required this.originalText,
    required this.translatedText,
    this.speakerId,
    this.voiceId = '',
    this.uncertain = false,
    this.edited = false,
  });

  factory SubtitleSegment.fromJson(Map<String, dynamic> j) => SubtitleSegment(
        idx: (j['idx'] ?? 0) as int,
        id: (j['id'] ?? 0) as int,
        startMs: (j['start_ms'] ?? 0) as int,
        endMs: (j['end_ms'] ?? 0) as int,
        originalText: (j['original_text'] ?? '') as String,
        translatedText: (j['translated_text'] ?? '') as String,
        speakerId: j['speaker_id'] as int?,
        voiceId: (j['voice_id'] ?? '') as String,
        uncertain: (j['uncertain'] ?? false) as bool,
        edited: (j['edited'] ?? false) as bool,
      );

  SubtitleSegment copyWith({
    int? startMs,
    int? endMs,
    String? translatedText,
    String? originalText,
  }) =>
      SubtitleSegment(
        idx: idx,
        id: id,
        startMs: startMs ?? this.startMs,
        endMs: endMs ?? this.endMs,
        originalText: originalText ?? this.originalText,
        translatedText: translatedText ?? this.translatedText,
        speakerId: speakerId,
        voiceId: voiceId,
        uncertain: uncertain,
        edited: true,
      );
}

class Speaker {
  final int id;
  final String label;
  final String gender;
  final String voiceId;
  final double confidence;
  final bool reviewFlag;
  final int segments;

  Speaker({
    required this.id,
    required this.label,
    required this.gender,
    required this.voiceId,
    required this.confidence,
    required this.reviewFlag,
    required this.segments,
  });

  factory Speaker.fromJson(Map<String, dynamic> j) => Speaker(
        id: j['id'] as int,
        label: (j['label'] ?? '') as String,
        gender: (j['gender'] ?? 'unknown') as String,
        voiceId: (j['voice_id'] ?? '') as String,
        confidence: _d(j['confidence']),
        reviewFlag: (j['review_flag'] ?? false) as bool,
        segments: (j['segments'] ?? 0) as int,
      );
}

class Voice {
  final String id;
  final String name;
  final String language;
  final String gender;
  final String provider;
  final bool supportsPitch;

  Voice({
    required this.id,
    required this.name,
    required this.language,
    required this.gender,
    required this.provider,
    required this.supportsPitch,
  });

  factory Voice.fromJson(Map<String, dynamic> j) => Voice(
        id: j['id'] as String,
        name: (j['name'] ?? '') as String,
        language: (j['language'] ?? '') as String,
        gender: (j['gender'] ?? '') as String,
        provider: (j['provider'] ?? '') as String,
        supportsPitch: (j['supports_pitch'] ?? false) as bool,
      );
}

class ProviderKeyInfo {
  final int id;
  final String provider;
  final String label;
  final String masked;
  final String status;
  final bool isActive;

  ProviderKeyInfo({
    required this.id,
    required this.provider,
    required this.label,
    required this.masked,
    required this.status,
    required this.isActive,
  });

  factory ProviderKeyInfo.fromJson(Map<String, dynamic> j) => ProviderKeyInfo(
        id: j['id'] as int,
        provider: (j['provider'] ?? '') as String,
        label: (j['label'] ?? '') as String,
        masked: (j['masked'] ?? '') as String,
        status: (j['status'] ?? '') as String,
        isActive: (j['is_active'] ?? false) as bool,
      );
}

class HistoryItem {
  final int id;
  final int? projectId;
  final int? jobId;
  final String event;
  final Map<String, dynamic> detail;
  final String createdAt;

  HistoryItem({
    required this.id,
    this.projectId,
    this.jobId,
    required this.event,
    required this.detail,
    required this.createdAt,
  });

  factory HistoryItem.fromJson(Map<String, dynamic> j) => HistoryItem(
        id: j['id'] as int,
        projectId: j['project_id'] as int?,
        jobId: j['job_id'] as int?,
        event: (j['event'] ?? '') as String,
        detail: (j['detail'] ?? <String, dynamic>{}) as Map<String, dynamic>,
        createdAt: (j['created_at'] ?? '') as String,
      );
}

class RecapScript {
  final int recapId;
  final String style;
  final String length;
  final String scriptText;
  final List<Map<String, dynamic>> paragraphs;

  RecapScript({
    required this.recapId,
    required this.style,
    required this.length,
    required this.scriptText,
    required this.paragraphs,
  });

  factory RecapScript.fromJson(Map<String, dynamic> j) => RecapScript(
        recapId: (j['recap_id'] ?? 0) as int,
        style: (j['style'] ?? '') as String,
        length: (j['length'] ?? '') as String,
        scriptText: (j['script_text'] ?? '') as String,
        paragraphs: ((j['paragraphs'] as List?) ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList(),
      );
}

class StorageInfo {
  final String totalHuman;
  final String freeHuman;
  final String outputsHuman;

  StorageInfo({
    required this.totalHuman,
    required this.freeHuman,
    required this.outputsHuman,
  });

  factory StorageInfo.fromJson(Map<String, dynamic> j) {
    final disk = (j['disk'] ?? {}) as Map<String, dynamic>;
    final outputs = (j['outputs'] ?? {}) as Map<String, dynamic>;
    return StorageInfo(
      totalHuman: (disk['total_human'] ?? '') as String,
      freeHuman: (disk['free_human'] ?? '') as String,
      outputsHuman: (outputs['human'] ?? '0 GB') as String,
    );
  }
}

double _d(dynamic v) => v == null ? 0.0 : (v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0);
