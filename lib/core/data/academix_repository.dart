import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../network/api_client.dart';
import '../network/api_exceptions.dart';

class UploadPayload {
  const UploadPayload({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class AcademixRepository {
  AcademixRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
  };

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await _apiClient.post(
      '/api/v1/auth/login',
      body: {'email': email, 'password': password},
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> register({
    required String fullName,
    required String email,
    required String password,
    required String role,
  }) async {
    final response = await _apiClient.post(
      '/api/v1/auth/register',
      body: {
        'full_name': fullName,
        'email': email,
        'password': password,
        'password_confirmation': password,
        'role': role,
      },
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> currentUser(String token) async {
    final response = await _apiClient.get(
      '/api/v1/auth/me',
      headers: _headers(token),
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> dashboard(String token, String role) async {
    final endpoint = role == 'teacher'
        ? '/api/v1/teacher/dashboard'
        : '/api/v1/student/dashboard';
    final response = await _apiClient.get(
      endpoint,
      headers: _headers(token),
    );
    return _object(response);
  }

  Future<List<Map<String, dynamic>>> listClasses(String token) async {
    final response = await _apiClient.get(
      '/api/v1/classes',
      headers: _headers(token),
    );
    return _objects(response);
  }

  Future<Map<String, dynamic>> createClass(
    String token,
    Map<String, Object?> values,
  ) async {
    final response = await _apiClient.post(
      '/api/v1/classes',
      headers: _headers(token),
      body: values,
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> updateClass(
    String token,
    String classId,
    Map<String, Object?> values,
  ) async {
    final response = await _apiClient.patch(
      '/api/v1/classes/$classId',
      headers: _headers(token),
      body: values,
    );
    return _object(response);
  }

  Future<void> archiveClass(String token, String classId) async {
    await _apiClient.delete(
        '/api/v1/classes/$classId',
        headers: _headers(token),
      );
  }

  Future<void> joinClass(String token, String code) async {
    await _apiClient.post(
      '/api/v1/classes/join',
      headers: _headers(token),
      body: {'class_code': code},
    );
  }

  Future<void> leaveClass(String token, String classId) async {
    await _apiClient.delete(
        '/api/v1/classes/$classId/leave',
        headers: _headers(token),
      );
  }

  Future<void> removeStudent(
    String token,
    String classId,
    String studentId,
  ) async {
    await _apiClient.delete(
      '/api/v1/classes/$classId/students/$studentId',
      headers: _headers(token),
    );
  }

  Future<List<Map<String, dynamic>>> listClassStudents(
    String token,
    String classId,
  ) async {
    final response = await _apiClient.get(
      '/api/v1/classes/$classId/students',
      headers: _headers(token),
    );
    return _objects(response);
  }

  Future<List<Map<String, dynamic>>> listClassAssignments(
    String token,
    String classId,
  ) async {
    final response = await _apiClient.get(
      '/api/v1/classes/$classId/assignments',
      headers: _headers(token),
    );
    return _objects(response);
  }

  Future<List<Map<String, dynamic>>> listStudentAssignments(
    String token,
  ) async {
    final response = await _apiClient.get(
      '/api/v1/student/assignments',
      headers: _headers(token),
    );
    return _objects(response);
  }

  Future<Map<String, dynamic>> createAssignment(
    String token,
    String classId,
    Map<String, Object?> values,
  ) async {
    final response = await _apiClient.post(
      '/api/v1/classes/$classId/assignments',
      headers: _headers(token),
      body: values,
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> updateAssignment(
    String token,
    String assignmentId,
    Map<String, Object?> values,
  ) async {
    final response = await _apiClient.put(
      '/api/v1/assignments/$assignmentId',
      headers: _headers(token),
      body: values,
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> publishAssignment(
    String token,
    String assignmentId,
    bool published,
  ) async {
    final response = await _apiClient.patch(
      '/api/v1/assignments/$assignmentId/publish',
      headers: _headers(token),
      body: {'is_published': published},
    );
    return _object(response);
  }

  Future<void> archiveAssignment(String token, String assignmentId) async {
    await _apiClient.delete(
        '/api/v1/assignments/$assignmentId',
        headers: _headers(token),
      );
  }

  Future<List<Map<String, dynamic>>> uploadAssignmentFiles(
    String token,
    String assignmentId,
    List<UploadPayload> files,
  ) async {
    if (files.isEmpty) return [];
    final response = await _apiClient.multipartPost(
      '/api/v1/assignments/$assignmentId/attachments',
      headers: _headers(token),
      fields: const {},
      files: files.map(_multipartFile).toList(),
    );
    return _objects(response);
  }

  Future<List<Map<String, dynamic>>> listSubmissions(
    String token,
    String assignmentId,
  ) async {
    final response = await _apiClient.get(
      '/api/v1/assignments/$assignmentId/submissions',
      headers: _headers(token),
    );
    return _objects(response);
  }

  Future<List<Map<String, dynamic>>> listMySubmissions(String token) async {
    final response = await _apiClient.get(
      '/api/v1/student/submissions',
      headers: _headers(token),
    );
    return _objects(response);
  }

  Future<Map<String, dynamic>> submitAssignment(
    String token,
    String assignmentId, {
    String? text,
    required bool isDraft,
    required List<UploadPayload> files,
  }) async {
    final fields = <String, String>{'is_draft': isDraft.toString()};
    if (text != null && text.trim().isNotEmpty) {
      fields['submission_text'] = text.trim();
    }
    final response = await _apiClient.multipartPost(
      '/api/v1/assignments/$assignmentId/submissions',
      headers: _headers(token),
      fields: fields,
      files: files.map(_multipartFile).toList(),
    );
    return _object(response);
  }

  Future<Uint8List> downloadFile(
    String token,
    String downloadUrl,
  ) => _apiClient.getBytes(
    downloadUrl,
    headers: _headers(token),
  );

  Future<List<Map<String, dynamic>>> listAnnouncements(
    String token,
    String classId,
  ) async {
    final response = await _apiClient.get(
      '/api/v1/classes/$classId/announcements',
      headers: _headers(token),
    );
    return _objects(response);
  }

  Future<Map<String, dynamic>> createAnnouncement(
    String token,
    String classId, {
    required String title,
    required String content,
  }) async {
    final response = await _apiClient.post(
      '/api/v1/classes/$classId/announcements',
      headers: _headers(token),
      body: {'title': title, 'content': content},
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> updateAnnouncement(
    String token,
    String announcementId, {
    required String title,
    required String content,
  }) async {
    final response = await _apiClient.put(
      '/api/v1/announcements/$announcementId',
      headers: _headers(token),
      body: {'title': title, 'content': content},
    );
    return _object(response);
  }

  Future<void> deleteAnnouncement(String token, String announcementId) async {
    await _apiClient.delete(
        '/api/v1/announcements/$announcementId',
        headers: _headers(token),
      );
  }

  Future<Map<String, dynamic>> pinAnnouncement(
    String token,
    String announcementId,
    bool pinned,
  ) async {
    final response = await _apiClient.patch(
      '/api/v1/announcements/$announcementId/pin',
      headers: _headers(token),
      body: {'is_pinned': pinned},
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> getAssignmentRubric(
    String token,
    String assignmentId,
  ) async {
    final response = await _apiClient.get(
      '/api/v1/assignments/$assignmentId/rubric',
      headers: _headers(token),
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> saveAssignmentRubric(
    String token,
    String assignmentId,
    Map<String, Object?> values,
  ) async {
    final response = await _apiClient.put(
      '/api/v1/assignments/$assignmentId/rubric',
      headers: _headers(token),
      body: values,
    );
    return _object(response);
  }

  Future<Map<String, dynamic>?> latestEvaluation(
    String token,
    String submissionId,
  ) async {
    try {
      final response = await _apiClient.get(
        '/api/v1/submissions/$submissionId/evaluations',
        headers: _headers(token),
      );
      return _object(response);
    } on NotFoundException {
      return null;
    }
  }

  Future<Map<String, dynamic>> requestEvaluation(
    String token,
    String submissionId, {
    bool force = false,
  }) async {
    final response = await _apiClient.post(
      '/api/v1/submissions/$submissionId/evaluations',
      headers: _headers(token),
      body: const {},
      queryParameters: {'force': force},
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> retryEvaluation(
    String token,
    String jobId,
  ) async {
    final response = await _apiClient.post(
      '/api/v1/evaluation-jobs/$jobId/retry',
      headers: _headers(token),
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> saveEvaluationReview(
    String token,
    String evaluationId, {
    String? teacherFeedback,
    required Map<String, double?> questionMarks,
    required Map<String, String> questionFeedback,
  }) async {
    final response = await _apiClient.put(
      '/api/v1/evaluations/$evaluationId/review',
      headers: _headers(token),
      body: {
        'teacher_feedback': teacherFeedback,
        'question_marks': questionMarks,
        'question_feedback': questionFeedback,
      },
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> approveEvaluation(
    String token,
    String evaluationId, {
    required double marks,
    required String feedback,
    required Map<String, double> questionMarks,
    required Map<String, String> questionFeedback,
  }) async {
    final response = await _apiClient.post(
      '/api/v1/evaluations/$evaluationId/approve',
      headers: _headers(token),
      body: {
        'marks_obtained': marks,
        'teacher_feedback': feedback,
        'question_marks': questionMarks,
        'question_feedback': questionFeedback,
      },
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> publishEvaluation(
    String token,
    String evaluationId,
  ) async {
    final response = await _apiClient.post(
      '/api/v1/evaluations/$evaluationId/publish',
      headers: _headers(token),
    );
    return _object(response);
  }

  Future<Map<String, dynamic>> rejectEvaluation(
    String token,
    String evaluationId,
    String reason,
  ) async {
    final response = await _apiClient.post(
      '/api/v1/evaluations/$evaluationId/reject',
      headers: _headers(token),
      body: {'reason': reason},
    );
    return _object(response);
  }

  Future<Uint8List> exportGrades(String token, {String? classId}) =>
      _apiClient.getBytes(
        '/api/v1/teacher/grades/export',
        headers: _headers(token),
        queryParameters: classId == null ? null : {'class_id': classId},
      );

  http.MultipartFile _multipartFile(UploadPayload upload) {
    final extension = upload.name.split('.').last.toLowerCase();
    final contentType = switch (extension) {
      'pdf' => MediaType('application', 'pdf'),
      'png' => MediaType('image', 'png'),
      'jpg' || 'jpeg' => MediaType('image', 'jpeg'),
      'doc' => MediaType('application', 'msword'),
      'docx' => MediaType(
        'application',
        'vnd.openxmlformats-officedocument.wordprocessingml.document',
      ),
      _ => MediaType('application', 'octet-stream'),
    };
    return http.MultipartFile.fromBytes(
      'files',
      upload.bytes,
      filename: upload.name,
      contentType: contentType,
    );
  }

  Map<String, dynamic> _object(http.Response response) =>
      jsonDecode(response.body) as Map<String, dynamic>;

  List<Map<String, dynamic>> _objects(http.Response response) =>
      (jsonDecode(response.body) as List<dynamic>)
          .cast<Map<String, dynamic>>();

  void close() => _apiClient.close();
}
