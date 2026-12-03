/// App-wide configuration: backend connection, stored securely on device.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  static const _kBaseUrl = 'kiksma_backend_url';
  static const _kToken = 'kiksma_auth_token';
  static const defaultUrl = 'http://10.0.2.2:8000'; // Android emulator → host

  final FlutterSecureStorage _secure = const FlutterSecureStorage();

  String baseUrl = defaultUrl;
  String? token;

  static AppConfig instance = AppConfig._();
  AppConfig._();
  factory AppConfig() => instance;

  Future<void> load() async {
    baseUrl = await _secure.read(key: _kBaseUrl) ?? defaultUrl;
    token = await _secure.read(key: _kToken);
  }

  Future<void> setBaseUrl(String url) async {
    baseUrl = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    await _secure.write(key: _kBaseUrl, value: baseUrl);
  }

  Future<void> setToken(String? value) async {
    token = value;
    if (value == null) {
      await _secure.delete(key: _kToken);
    } else {
      await _secure.write(key: _kToken, value: value);
    }
  }

  static Future<bool> wasConfiguredBefore() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getBool('kiksma_configured') ?? false;
  }

  static Future<void> markConfigured() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool('kiksma_configured', true);
  }
}
