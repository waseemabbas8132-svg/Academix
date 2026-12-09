import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../constants/api_constants.dart';
import 'api_exceptions.dart';

class ApiClient {
  ApiClient({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl = (baseUrl ?? ApiConstants.baseUrl).replaceFirst(
        RegExp(r'/+$'),
        '',
      );

  final http.Client _client;
  final String _baseUrl;
  static const Duration _requestTimeout = Duration(seconds: 45);

  Future<http.Response> get(
    String path, {
    Map<String, String>? headers,
    Map<String, dynamic>? queryParameters,
  }) => _send(
    () => _client.get(
      _buildUri(path, queryParameters),
      headers: headers,
    ),
  );

  Future<http.Response> post(
    String path, {
    Object? body,
    Map<String, String>? headers,
    Map<String, dynamic>? queryParameters,
  }) => _send(
    () => _client.post(
      _buildUri(path, queryParameters),
      headers: _jsonHeaders(headers),
      body: jsonEncode(body ?? const <String, Object?>{}),
    ),
  );

  Future<http.Response> put(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) => _send(
    () => _client.put(
      _buildUri(path, null),
      headers: _jsonHeaders(headers),
      body: jsonEncode(body ?? const <String, Object?>{}),
    ),
  );

  Future<http.Response> patch(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) => _send(
    () => _client.patch(
      _buildUri(path, null),
      headers: _jsonHeaders(headers),
      body: jsonEncode(body ?? const <String, Object?>{}),
    ),
  );

  Future<http.Response> delete(
    String path, {
    Map<String, String>? headers,
  }) => _send(
    () => _client.delete(
      _buildUri(path, null),
      headers: headers,
    ),
  );

  Future<http.Response> multipartPost(
    String path, {
    required Map<String, String> fields,
    required List<http.MultipartFile> files,
    Map<String, String>? headers,
  }) async {
    final request = http.MultipartRequest('POST', _buildUri(path, null))
      ..fields.addAll(fields)
      ..files.addAll(files);
    if (headers != null) {
      request.headers.addAll(headers);
    }

    try {
      final streamed = await _client.send(request).timeout(_requestTimeout);
      return _validate(await http.Response.fromStream(streamed));
    } on TimeoutException {
      throw const NetworkException(message: 'The request timed out.');
    } on http.ClientException {
      throw const NetworkException(
        message: 'The server could not be reached. Check the API URL and try again.',
      );
    }
  }

  Future<Uint8List> getBytes(
    String path, {
    Map<String, String>? headers,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await get(
      path,
      headers: headers,
      queryParameters: queryParameters,
    );
    return response.bodyBytes;
  }

  Future<http.Response> _send(
    Future<http.Response> Function() send,
  ) async {
    try {
      return _validate(await send().timeout(_requestTimeout));
    } on TimeoutException {
      throw const NetworkException(message: 'The request timed out.');
    } on http.ClientException {
      throw const NetworkException(
        message: 'The server could not be reached. Check the API URL and try again.',
      );
    }
  }

  Uri _buildUri(String path, Map<String, dynamic>? queryParameters) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$_baseUrl$normalizedPath');
    if (queryParameters == null || queryParameters.isEmpty) return uri;
    return uri.replace(
      queryParameters: queryParameters.map(
        (key, value) => MapEntry(key, value.toString()),
      ),
    );
  }

  Map<String, String> _jsonHeaders(Map<String, String>? headers) => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    ...?headers,
  };

  http.Response _validate(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }

    final detail = _errorDetail(response.body);
    switch (response.statusCode) {
      case 401:
        throw UnauthorizedException(message: detail);
      case 403:
        throw ForbiddenException(message: detail);
      case 404:
        throw NotFoundException(message: detail);
      case 409:
        throw ConflictException(message: detail);
      case 400:
      case 413:
      case 415:
      case 422:
        throw ValidationException(
          message: detail,
          statusCode: response.statusCode,
        );
      default:
        if (response.statusCode >= 500) {
          throw ServerException(
            message: detail,
            statusCode: response.statusCode,
          );
        }
        throw ApiException(message: detail, statusCode: response.statusCode);
    }
  }

  String _errorDetail(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String && detail.trim().isNotEmpty) {
          final message = detail.trim();
          return message.length > 2048 ? message.substring(0, 2048) : message;
        }
        if (detail is List && detail.isNotEmpty) {
          final messages = detail
              .whereType<Map>()
              .map((item) => item['msg'])
              .whereType<String>()
              .toList();
          if (messages.isNotEmpty) return messages.join('; ');
        }
      }
    } on FormatException {
      // The response body may not be JSON.
    }
    return 'The server returned an error. Please try again.';
  }

  void close() => _client.close();
}
