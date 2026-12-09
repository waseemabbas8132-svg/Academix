import 'package:flutter/foundation.dart';

class ApiConstants {
  const ApiConstants._();

  static const String _configuredBaseUrl = String.fromEnvironment(
    'ACADEMIX_API_BASE_URL',
  );

  static String get baseUrl {
    if (_configuredBaseUrl.trim().isNotEmpty) {
      return _configuredBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  static const String apiPrefix = '/api/v1';
}
