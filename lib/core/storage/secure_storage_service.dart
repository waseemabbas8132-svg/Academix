import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorageService {
  SecureStorageService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String accessTokenKey = 'academix_access_token';

  final FlutterSecureStorage _storage;

  Future<String?> readAccessToken() =>
      _storage.read(key: accessTokenKey);

  Future<void> saveAccessToken(String token) =>
      _storage.write(key: accessTokenKey, value: token);

  Future<void> clearAccessToken() => _storage.delete(key: accessTokenKey);
}
