import 'package:flutter/material.dart';

import '../core/constants/app_constants.dart';

class Formatters {
  static String duration(double seconds) {
    if (seconds <= 0) return '0:00';
    final d = Duration(seconds: seconds.round());
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}';
  }

  static String bytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
    return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  static String jobType(String t) => switch (t) {
        'translate' => 'Video Translation',
        'recap' => 'Story Recap',
        'render' => 'Render',
        'tts' => 'AI Voice',
        _ => t,
      };

  static String stageLabel(String stage) =>
      AppConstants.stages[stage] ?? (stage.isEmpty ? 'Waiting' : stage.replaceAll('_', ' '));

  static String timestamp(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return iso;
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }
}

class Validators {
  static String? url(String? v) {
    if (v == null || v.trim().isEmpty) return 'Backend URL is required';
    final u = Uri.tryParse(v.trim());
    if (u == null || !(u.scheme == 'http' || u.scheme == 'https')) {
      return 'Must start with http:// or https://';
    }
    return null;
  }

  static String? apiKey(String? v) {
    if (v == null || v.trim().length < 8) return 'API key looks too short';
    return null;
  }

  static String? projectName(String? v) {
    if (v == null || v.trim().isEmpty) return 'Project name is required';
    if (v.length > 120) return 'Name is too long (max 120)';
    return null;
  }
}
