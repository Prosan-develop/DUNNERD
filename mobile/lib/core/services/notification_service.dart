/// Local notifications for job completion (Phase 14).
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  static final NotificationService instance = NotificationService._();
  NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(
      const InitializationSettings(android: android),
    );
    _initialized = true;
  }

  Future<void> showJobDone(String title, String body, {bool failed = false}) async {
    await init();
    await _plugin.show(
      DateTime.now().millisecondsSinceEpoch % 100000,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'kiksma_jobs',
          'Processing Jobs',
          channelDescription: 'Video translation and recap job status',
          importance: Importance.high,
          priority: Priority.high,
          color: failed ? const Color(0xFFEF4444) : const Color(0xFF22C55E),
        ),
      ),
    );
  }
}
