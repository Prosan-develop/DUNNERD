import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'core/background_service.dart';
import 'core/config/app_config.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await AppConfig().load();
  await NotificationService.init();

  // Background job watcher (Phase 14): periodic check every 20 minutes.
  try {
    await Workmanager().initialize(callbackDispatcher, isInDebugMode: false);
    await Workmanager().registerPeriodicTask(
      backgroundJobCheck,
      backgroundJobCheck,
      frequency: const Duration(minutes: 20),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingWorkPolicy.keep,
    );
  } catch (_) {
    // Background tasks unavailable on this device — foreground polling still works.
  }

  // Khmer + Latin typography (bundled fallback keeps Khmer offline).
  GoogleFonts.config.allowRuntimeFetching = true;

  runApp(const ProviderScope(child: KiksmaApp()));
}
