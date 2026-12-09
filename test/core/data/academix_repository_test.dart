import 'dart:convert';
import 'dart:typed_data';

import 'package:academix/core/data/academix_repository.dart';
import 'package:academix/core/network/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('login sends credentials to the configured API and parses the response', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/auth/login');
      expect(request.headers['Content-Type'], 'application/json');
      expect(
        jsonDecode(request.body),
        {'email': 'student@example.test', 'password': 'test-password'},
      );
      return http.Response(
        jsonEncode({
          'token': 'test-jwt',
          'user': {
            'id': 'student-1',
            'name': 'Test Student',
            'email': 'student@example.test',
            'role': 'student',
          },
        }),
        200,
      );
    });
    final repository = AcademixRepository(
      apiClient: ApiClient(
        client: client,
        baseUrl: 'http://academix.test',
      ),
    );
    addTearDown(repository.close);

    final response = await repository.login(
      email: 'student@example.test',
      password: 'test-password',
    );

    expect(response['token'], 'test-jwt');
    expect((response['user'] as Map<String, dynamic>)['role'], 'student');
  });

  test('submission upload sends authenticated multipart file bytes', () async {
    final client = MockClient((request) async {
      expect(request, isA<http.Request>());
      expect(request.method, 'POST');
      expect(
        request.url.path,
        '/api/v1/assignments/assignment-1/submissions',
      );
      expect(request.headers['authorization'], 'Bearer test-jwt');
      expect(
        request.headers['content-type'],
        startsWith('multipart/form-data; boundary='),
      );
      expect(request.body, contains('name="is_draft"'));
      expect(request.body, contains('name="submission_text"'));
      expect(request.body, contains('Written response'));
      expect(request.body, contains('filename="answer.png"'));
      expect(request.body, contains('png-file-bytes'));
      return http.Response(
        jsonEncode({
          'id': 'submission-1',
          'assignment_id': 'assignment-1',
          'student_id': 'student@example.test',
          'status': 'submitted',
          'submitted_at': '2026-12-06T10:00:00Z',
          'attachments': [],
        }),
        201,
      );
    });
    final repository = AcademixRepository(
      apiClient: ApiClient(
        client: client,
        baseUrl: 'http://academix.test',
      ),
    );
    addTearDown(repository.close);

    final response = await repository.submitAssignment(
      'test-jwt',
      'assignment-1',
      text: 'Written response',
      isDraft: false,
      files: [
        UploadPayload(
          name: 'answer.png',
          bytes: Uint8List.fromList(utf8.encode('png-file-bytes')),
        ),
      ],
    );

    expect(response['id'], 'submission-1');
  });

  test('grade export includes teacher authorization and optional class scope', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/teacher/grades/export');
      expect(request.url.queryParameters['class_id'], 'class-1');
      expect(request.headers['Authorization'], 'Bearer teacher-jwt');
      return http.Response.bytes([80, 75, 3, 4], 200);
    });
    final repository = AcademixRepository(
      apiClient: ApiClient(
        client: client,
        baseUrl: 'http://academix.test',
      ),
    );
    addTearDown(repository.close);

    final bytes = await repository.exportGrades(
      'teacher-jwt',
      classId: 'class-1',
    );

    expect(bytes, [80, 75, 3, 4]);
  });
}
