class ApiException implements Exception {
  const ApiException({required this.message, this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      'ApiException(statusCode: $statusCode, message: $message)';
}

class UnauthorizedException extends ApiException {
  const UnauthorizedException({required super.message})
    : super(statusCode: 401);
}

class ForbiddenException extends ApiException {
  const ForbiddenException({required super.message}) : super(statusCode: 403);
}

class NotFoundException extends ApiException {
  const NotFoundException({required super.message}) : super(statusCode: 404);
}

class ConflictException extends ApiException {
  const ConflictException({required super.message}) : super(statusCode: 409);
}

class ValidationException extends ApiException {
  const ValidationException({required super.message, super.statusCode});
}

class NetworkException extends ApiException {
  const NetworkException({required super.message, super.statusCode});
}

class ServerException extends ApiException {
  const ServerException({required super.message, super.statusCode});
}
