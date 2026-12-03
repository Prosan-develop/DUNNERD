/// WebSocket service for live job progress (Phase 13/14).
import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/app_config.dart';

class JobProgressEvent {
  final int jobId;
  final String? status;
  final String? stage;
  final double? progress;
  final double? eta;
  final String? error;
  final Map<String, dynamic> raw;

  JobProgressEvent({required this.jobId, required this.raw})
      : status = raw['status'] as String?,
        stage = raw['stage'] as String?,
        progress = (raw['progress'] as num?)?.toDouble(),
        eta = (raw['eta'] as num?)?.toDouble(),
        error = raw['error'] as String?;
}

class WsService {
  static final WsService instance = WsService._();
  WsService._();

  WebSocketChannel? _channel;
  final _controller = StreamController<JobProgressEvent>.broadcast();
  Timer? _reconnect;
  Timer? _liveness;
  DateTime _lastFrame = DateTime.now();
  int _failures = 0;
  int _gen = 0; // guard: events from a superseded channel are ignored
  bool _disposed = false;

  Stream<JobProgressEvent> get stream => _controller.stream;

  void connect() {
    if (_disposed) return;
    final gen = ++_gen;
    _reconnect?.cancel();
    _lastFrame = DateTime.now();
    final base = AppConfig().baseUrl;
    final wsUrl = base.replaceFirst(RegExp(r'^http'), 'ws');
    final token = AppConfig().token;
    final auth = (token != null && token.isNotEmpty) ? '?token=$token' : '';
    try {
      _channel?.sink.close();
      _channel = WebSocketChannel.connect(Uri.parse('$wsUrl/ws/jobs$auth'));
      _startLiveness();
      _channel!.stream.listen(
        (data) {
          if (gen != _gen) return;
          _failures = 0;
          _lastFrame = DateTime.now();
          try {
            final map = jsonDecode(data as String) as Map<String, dynamic>;
            if (map.containsKey('job_id') && map['ping'] == null) {
              _controller.add(JobProgressEvent(
                  jobId: (map['job_id'] as num).toInt(), raw: map));
            }
          } catch (_) {/* ignore malformed frames */}
        },
        onDone: () {
          if (gen == _gen) _onDown();
        },
        onError: (_) {
          if (gen == _gen) _onDown();
        },
      );
    } catch (_) {
      if (gen == _gen) _scheduleReconnect();
    }
  }

  /// The server pings every 15 s; no frame for 45 s means a silently-dead
  /// connection (Wi-Fi handoff, NAT timeout): drop it and reconnect now.
  void _startLiveness() {
    _liveness?.cancel();
    _liveness = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_disposed || _channel == null) return;
      if (DateTime.now().difference(_lastFrame).inSeconds > 45) {
        _channel?.sink.close();
        _channel = null;
        connect();
      }
    });
  }

  void _onDown() {
    _failures++;
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    _liveness?.cancel();
    _reconnect?.cancel();
    if (_disposed) return;
    // Exponential backoff capped at 60 s so a rejected/expired session does
    // not hammer the server every 4 s forever.
    final shift = _failures > 4 ? 4 : _failures;
    final delay = (4 << shift).clamp(4, 60).toInt();
    _reconnect = Timer(Duration(seconds: delay), connect);
  }

  void dispose() {
    _disposed = true;
    _reconnect?.cancel();
    _liveness?.cancel();
    _channel?.sink.close();
    _controller.close();
  }
}
