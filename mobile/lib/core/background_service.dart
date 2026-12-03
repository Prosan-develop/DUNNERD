/// Background job watcher (Phase 14): a periodic Workmanager task that polls
/// the backend while the app is backgrounded and notifies on completion.
///
/// Registered in main.dart; the callback is a top-level function (required by
/// workmanager). It only shows notifications — heavy work stays on the backend.
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'config/app_config.dart';
import 'network/api_client.dart';
import 'services/notification_service.dart';

const backgroundJobCheck = 'kiksma.background.jobcheck';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await AppConfig().load();
      final api = ApiClient.instance;
      final jobs = await api.listJobs(status: 'processing');
      final sp = await SharedPreferences.getInstance();
      final notifiedKey = 'kiksma.notified_jobs';
      final notified = sp.getStringList(notifiedKey) ?? <String>[];

      // Completed jobs we have not notified about yet.
      final all = await api.listJobs();
      for (final j in all) {
        if (j.isTerminal && j.projectId != null) {
          final key = '${j.id}:${j.status}';
          if (!notified.contains(key) &&
              (j.status == 'completed' || j.status == 'failed')) {
            await NotificationService.showJobDone(
              j.status == 'completed'
                  ? 'KIKSMA — Job Completed'
                  : 'KIKSMA — Job Failed',
              j.status == 'completed'
                  ? '${_typeLabel(j.type)} finished. Open the app to view outputs.'
                  : '${_typeLabel(j.type)} failed: ${j.error.isEmpty ? 'unknown error' : j.error}',
              failed: j.status != 'completed',
            );
            notified.add(key);
            if (notified.length > 200) notified.removeRange(0, 100);
          }
        }
      }
      await sp.setStringList(notifiedKey, notified);
      // ignore: avoid_print
      print('KIKSMA background check: ${jobs.length} active jobs');
      return true;
    } catch (_) {
      return true; // never crash the background isolate
    }
  });
}

String _typeLabel(String t) => switch (t) {
      'translate' => 'Video translation',
      'recap' => 'Story recap',
      'render' => 'Rendering',
      'tts' => 'Voice generation',
      _ => 'Job',
    };
