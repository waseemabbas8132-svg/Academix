import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/data/academix_repository.dart';
import '../../core/network/api_exceptions.dart';
import '../../core/storage/secure_storage_service.dart';
import '../../models/ai_evaluation_model.dart';
import '../../models/announcement_model.dart';
import '../../models/assignment_model.dart';
import '../../models/assignment_rubric_model.dart';
import '../../models/class_model.dart';
import '../../models/feedback_model.dart';
import '../../models/notification_model.dart';
import '../../models/submission_model.dart';
import '../../models/user_model.dart';

class AcademiXProvider extends ChangeNotifier {
  AcademiXProvider({
    AcademixRepository? repository,
    SecureStorageService? storage,
  }) : _repository = repository ?? AcademixRepository(),
       _storage = storage ?? SecureStorageService();

  final AcademixRepository _repository;
  final SecureStorageService _storage;
  final List<UserModel> _users = [];
  final List<ClassModel> _classes = [];
  final List<AssignmentModel> _assignments = [];
  final List<SubmissionModel> _submissions = [];
  final Map<String, List<AnnouncementModel>> _announcements = {};
  final Map<String, EvaluationJobModel?> _evaluationJobs = {};

  UserModel? _currentUser;
  String? _accessToken;
  Map<String, dynamic> _dashboardData = const {};
  bool _isInitialized = false;
  int _activeOperations = 0;
  int _feedbackVersion = 0;
  String? _lastError;
  String? _lastSuccess;
  String? _lastWarning;

  UserModel? get currentUser => _currentUser;
  bool get isInitialized => _isInitialized;
  bool get isLoading => _activeOperations > 0;
  int get feedbackVersion => _feedbackVersion;
  String? get lastError => _lastError;
  String? get lastSuccess => _lastSuccess;
  String? get lastWarning => _lastWarning;
  Map<String, dynamic> get dashboardData => Map.unmodifiable(_dashboardData);
  List<ClassModel> get classes => List.unmodifiable(_classes);
  List<AssignmentModel> get assignments => List.unmodifiable(_assignments);
  List<SubmissionModel> get submissions => List.unmodifiable(_submissions);
  List<UserModel> get users => List.unmodifiable(_users);
  Map<String, List<AnnouncementModel>> get announcementsByClass =>
      Map.unmodifiable(_announcements);

  List<NotificationModel> get currentNotifications => const [];
  int get unreadNotificationCount => 0;

  Future<void> initialize() async {
    if (_isInitialized) return;
    _activeOperations++;
    notifyListeners();
    try {
      final token = await _storage.readAccessToken();
      if (token != null && token.isNotEmpty) {
        _accessToken = token;
        try {
          final userData = await _repository.currentUser(token);
          _currentUser = _userFromApi(userData);
          await _loadData();
        } on UnauthorizedException {
          await _storage.clearAccessToken();
          _clearSessionData();
        } on ApiException catch (error) {
          _setError(error.message);
        }
      }
    } on ApiException catch (error) {
      _setError(error.message);
    } finally {
      _isInitialized = true;
      _activeOperations--;
      notifyListeners();
    }
  }

  Future<void> refreshData() async {
    await _execute<void>(() async {
      await _loadData();
    });
  }

  Future<String?> login({
    required String email,
    required String password,
    UserRole? selectedRole,
  }) async {
    _beginOperation();
    try {
      final result = await _repository.login(
        email: email.trim(),
        password: password,
      );
      final token = result['token'];
      final userData = result['user'];
      if (token is! String ||
          token.isEmpty ||
          userData is! Map<String, dynamic>) {
        throw const FormatException('The login response was incomplete.');
      }
      final user = _userFromApi(userData);
      if (selectedRole != null && user.role != selectedRole) {
        return 'This account belongs to the ${_roleLabel(user.role)} Portal.';
      }
      await _storage.saveAccessToken(token);
      _accessToken = token;
      _currentUser = user;
      _clearData();
      notifyListeners();
      try {
        await _loadData();
      } on ApiException catch (error) {
        _setError(
          'Signed in, but Academix data could not be loaded: ${error.message}',
        );
      }
      _lastError = null;
      _lastSuccess = 'Signed in successfully.';
      _feedbackVersion++;
      return null;
    } on ApiException catch (error) {
      _setError(error.message);
      return error.message;
    } on FormatException {
      const message = 'The server returned an invalid login response.';
      _setError(message);
      return message;
    } finally {
      _endOperation();
    }
  }

  Future<void> quickLogin(UserRole role) async {
    _setUnavailable(
      'Quick demo accounts are disabled. Register a ${role == UserRole.teacher ? 'teacher' : 'student'} account with the backend.',
    );
  }

  Future<String?> registerUser({
    required String fullName,
    required String email,
    required String password,
    required UserRole role,
    required String academicId,
    required String department,
    required String semesterOrDesignation,
  }) async {
    _beginOperation();
    try {
      final result = await _repository.register(
        fullName: fullName.trim(),
        email: email.trim(),
        password: password,
        role: role == UserRole.teacher ? 'teacher' : 'student',
      );
      final token = result['token'];
      final userData = result['user'];
      if (token is! String ||
          token.isEmpty ||
          userData is! Map<String, dynamic>) {
        throw const FormatException(
          'The registration response was incomplete.',
        );
      }
      await _storage.saveAccessToken(token);
      _accessToken = token;
      _currentUser = _userFromApi(userData);
      _clearData();
      await _loadData();
      _lastError = null;
      _lastSuccess = 'Account created successfully.';
      _feedbackVersion++;
      return null;
    } on ApiException catch (error) {
      _setError(error.message);
      return error.message;
    } on FormatException {
      const message = 'The server returned an invalid registration response.';
      _setError(message);
      return message;
    } finally {
      _endOperation();
    }
  }

  String? resetPasswordByEmail(String email, String newPassword) {
    const message =
        'Password reset is not available in the configured backend. '
        'Contact your institution to reset your password.';
    _setError(message);
    return message;
  }

  Future<void> logout() async {
    _beginOperation();
    _accessToken = null;
    _currentUser = null;
    _clearData();
    notifyListeners();
    try {
      await _storage.clearAccessToken();
      _setSuccess('Signed out.');
    } on ApiException catch (error) {
      _setError(error.message);
    } finally {
      _endOperation();
    }
  }

  Future<void> updateProfile({
    required String fullName,
    required String department,
    required String semesterOrDesignation,
    required String phone,
  }) async {
    _setUnavailable('Profile updates are not supported by the backend API.');
  }

  String? changePassword({
    required String currentPassword,
    required String newPassword,
  }) {
    const message = 'Password changes are not supported by the backend API.';
    _setError(message);
    return message;
  }

  void updateNotificationPreferences(NotificationPreferences prefs) {
    _setUnavailable(
      'Notification preferences are not saved by the backend API.',
    );
  }

  AssignmentModel? getAssignmentById(String id) {
    for (final assignment in _assignments) {
      if (assignment.id == id) return assignment;
    }
    return null;
  }

  Future<AssignmentRubricModel> loadAssignmentRubric(
    String assignmentId,
  ) async {
    _beginOperation();
    try {
      final response = await _repository.getAssignmentRubric(
        _requireToken(),
        assignmentId,
      );
      return AssignmentRubricModel.fromJson(response);
    } on UnauthorizedException {
      await _expireSession();
      rethrow;
    } finally {
      _endOperation();
    }
  }

  Future<AssignmentModel?> createAssignment({
    String? classId,
    String? className,
    required String title,
    required String subject,
    required String courseCode,
    required String description,
    required List<String> instructions,
    required int totalMarks,
    required DateTime deadline,
    required List<String> allowedFormats,
    DateTime? evaluationTimeline,
    String? rubricType,
    String? rubricFileName,
    String? rubricContent,
    List<UploadPayload> attachments = const [],
  }) async {
    if (classId == null || classId.isEmpty) {
      _setError('Select a class before creating an assignment.');
      return null;
    }
    final rubric = _parseRubric(rubricContent);
    if (rubricContent != null &&
        rubricContent.trim().isNotEmpty &&
        rubric == null) {
      _setError(
        'The rubric must be valid JSON with a questions array before it can be saved.',
      );
      return null;
    }
    final bodyInstructions = [
      description.trim(),
      ...instructions
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty),
    ].where((line) => line.isNotEmpty).join('\n\n');
    final result = await _execute<Map<String, dynamic>>(() async {
      final created = await _repository.createAssignment(
        _requireToken(),
        classId,
        {
          'title': title.trim(),
          'instructions': bodyInstructions,
          'total_marks': totalMarks,
          'due_date': deadline.toUtc().toIso8601String(),
        },
      );
      final id = created['id'] as String;
      await _repository.uploadAssignmentFiles(_requireToken(), id, attachments);
      if (rubric != null) {
        await _repository.saveAssignmentRubric(_requireToken(), id, rubric);
      }
      final published = await _repository.publishAssignment(
        _requireToken(),
        id,
        true,
      );
      await _loadData();
      return published;
    }, successMessage: 'Assignment published.');
    if (result == null) return null;
    return getAssignmentById(result['id'] as String);
  }

  Future<void> updateAssignment(AssignmentModel updated) async {
    final rubric = _parseRubric(updated.rubricContent);
    if (updated.rubricContent != null &&
        updated.rubricContent!.trim().isNotEmpty &&
        rubric == null) {
      _setError(
        'The rubric must be valid JSON with a questions array before it can be saved.',
      );
      return;
    }
    await _execute<void>(() async {
      await _repository.updateAssignment(_requireToken(), updated.id, {
        'title': updated.title,
        'instructions': updated.description,
        'total_marks': updated.totalMarks,
        'due_date': updated.deadline.toUtc().toIso8601String(),
      });
      if (rubric != null) {
        await _repository.saveAssignmentRubric(
          _requireToken(),
          updated.id,
          rubric,
        );
      }
      await _loadData();
    }, successMessage: 'Assignment updated.');
  }

  Future<void> publishAssignment(String assignmentId, bool published) async {
    await _execute<void>(
      () async {
        await _repository.publishAssignment(
          _requireToken(),
          assignmentId,
          published,
        );
        await _loadData();
      },
      successMessage: published
          ? 'Assignment published.'
          : 'Assignment unpublished.',
    );
  }

  Future<void> deleteAssignment(String assignmentId) async {
    await _execute<void>(() async {
      await _repository.archiveAssignment(_requireToken(), assignmentId);
      await _loadData();
    }, successMessage: 'Assignment archived.');
  }

  SubmissionModel? getStudentSubmissionForAssignment(String assignmentId) {
    final studentId = _currentUser?.id;
    if (studentId == null) return null;
    return getStudentSubmission(assignmentId, studentId);
  }

  SubmissionModel? getSubmissionById(String submissionId) {
    for (final submission in _submissions) {
      if (submission.id == submissionId) return submission;
    }
    return null;
  }

  List<SubmissionModel> getSubmissionsForAssignment(String assignmentId) =>
      _submissions
          .where((submission) => submission.assignmentId == assignmentId)
          .toList();

  List<SubmissionModel> get studentSubmissions {
    final studentId = _currentUser?.id;
    return _submissions
        .where((submission) => submission.studentId == studentId)
        .toList()
      ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
  }

  List<SubmissionModel> get flaggedSubmissions => _submissions
      .where((submission) => submission.status == SubmissionStatus.flagged)
      .toList();

  Future<SubmissionModel?> submitAssignment({
    required AssignmentModel assignment,
    required String fileName,
    required String fileFormat,
    required int fileSizeKb,
    String? extractedText,
    required List<UploadPayload> files,
    String? submissionText,
  }) async {
    final result = await _execute<Map<String, dynamic>>(() async {
      final response = await _repository.submitAssignment(
        _requireToken(),
        assignment.id,
        text: submissionText,
        isDraft: false,
        files: files,
      );
      await _loadData();
      return response;
    }, successMessage: 'Submission uploaded successfully.');
    if (result == null) return null;
    final submission = SubmissionModel.fromApiJson(
      result,
      currentStudentName: _currentUser?.fullName,
    );
    final index = _submissions.indexWhere((item) => item.id == submission.id);
    if (index == -1) {
      _submissions.insert(0, submission);
    } else {
      _submissions[index] = submission;
    }
    notifyListeners();
    return submission;
  }

  Future<void> runBatchEvaluation({required String assignmentId}) async {
    final targets = getSubmissionsForAssignment(assignmentId)
        .where((submission) => submission.status != SubmissionStatus.evaluated)
        .toList();
    if (targets.isEmpty) {
      _setUnavailable('There are no ungraded submissions to evaluate.');
      return;
    }
    await _execute<void>(() async {
      for (final submission in targets) {
        await _repository.requestEvaluation(_requireToken(), submission.id);
      }
      _setSuccess(
        'AI evaluation jobs were requested; no grades were published.',
      );
    });
  }

  Future<void> approveGrade({
    required String submissionId,
    required double finalMarks,
    required String finalComment,
    Map<String, double>? questionMarks,
    Map<String, String> questionFeedback = const {},
  }) async {
    await _execute<void>(
      () async {
        final job = await _loadEvaluation(submissionId);
        final evaluation = job?.evaluation;
        if (evaluation == null) {
          throw const ConflictException(
            message: 'A completed AI evaluation is required before approval.',
          );
        }
        final matchesSuggestion =
            evaluation.suggestedTotal != null &&
            (evaluation.suggestedTotal! - finalMarks).abs() < 0.005;
        if (!matchesSuggestion &&
            (questionMarks == null ||
                questionMarks.length != evaluation.questions.length)) {
          throw const ValidationException(
            message: 'Provide final marks for every question when changing the total.',
          );
        }
        await _repository.approveEvaluation(
          _requireToken(),
          evaluation.id,
          marks: finalMarks,
          feedback: finalComment.trim(),
          questionMarks: questionMarks ?? const {},
          questionFeedback: questionFeedback,
        );
        await _loadEvaluation(submissionId);
      },
      successMessage: 'Teacher approval saved. The grade is not published yet.',
    );
  }

  Future<void> publishGrade(String submissionId) async {
    await _execute<void>(() async {
      final job = await _loadEvaluation(submissionId);
      final evaluation = job?.evaluation;
      if (evaluation == null || evaluation.reviewStatus != 'approved') {
        throw const ConflictException(
          message: 'Approve the evaluation before publishing the grade.',
        );
      }
      await _repository.publishEvaluation(_requireToken(), evaluation.id);
      await _loadData();
      await _loadEvaluation(submissionId);
    }, successMessage: 'Official grade published to the student.');
  }

  Future<void> saveFeedback({
    required String submissionId,
    required String message,
    required FeedbackStatus status,
    String? editingFeedbackId,
  }) async {
    await _execute<void>(() async {
      final job = await _loadEvaluation(submissionId);
      final evaluation = job?.evaluation;
      if (evaluation == null || evaluation.reviewStatus != 'pending') {
        throw const ConflictException(
          message: 'Feedback can only be saved while an AI evaluation awaits review.',
        );
      }
      await _repository.saveEvaluationReview(
        _requireToken(),
        evaluation.id,
        teacherFeedback: message.trim(),
        questionMarks: const {},
        questionFeedback: const {},
      );
      await _loadEvaluation(submissionId);
    }, successMessage: 'Teacher feedback saved as private review notes.');
  }

  Future<void> markPlagiarismReviewed(
    String submissionId, {
    bool flagIntegrity = false,
  }) async {
    _setUnavailable(
      'The backend does not provide plagiarism review or integrity-flag actions.',
    );
  }

  Future<EvaluationJobModel?> loadEvaluationForSubmission(
    String submissionId,
  ) async {
    final job = await _execute<EvaluationJobModel?>(() async {
      return _loadEvaluation(submissionId);
    });
    return job;
  }

  Future<void> requestEvaluation(
    String submissionId, {
    bool force = false,
  }) async {
    await _execute<void>(() async {
      final raw = await _repository.requestEvaluation(
        _requireToken(),
        submissionId,
        force: force,
      );
      _evaluationJobs[submissionId] = EvaluationJobModel.fromJson(raw);
      notifyListeners();
    }, successMessage: 'AI evaluation job requested.');
  }

  Future<void> retryEvaluation(String submissionId, String jobId) async {
    await _execute<void>(() async {
      final response = await _repository.retryEvaluation(
        _requireToken(),
        jobId,
      );
      final raw = response['job'];
      if (raw is! Map<String, dynamic>) {
        throw const FormatException(
          'The retry response did not contain a job.',
        );
      }
      _evaluationJobs[submissionId] = EvaluationJobModel.fromJson(raw);
      notifyListeners();
    }, successMessage: 'Evaluation retry requested.');
  }

  Future<void> rejectEvaluation(String submissionId, String reason) async {
    await _execute<void>(() async {
      final job = await _loadEvaluation(submissionId);
      final evaluation = job?.evaluation;
      if (evaluation == null) {
        throw const ConflictException(
          message: 'There is no completed AI evaluation to reject.',
        );
      }
      final raw = await _repository.rejectEvaluation(
        _requireToken(),
        evaluation.id,
        reason,
      );
      final old = _evaluationJobs[submissionId]!;
      _evaluationJobs[submissionId] = EvaluationJobModel(
        id: old.id,
        submissionId: old.submissionId,
        status: old.status,
        attemptCount: old.attemptCount,
        errorSummary: old.errorSummary,
        extractedAnswers: old.extractedAnswers,
        evaluation: AIEvaluationModel.fromJson(raw),
      );
      notifyListeners();
    }, successMessage: 'AI evaluation rejected; no grade was published.');
  }

  EvaluationJobModel? evaluationForSubmission(String submissionId) =>
      _evaluationJobs[submissionId];

  Future<List<AnnouncementModel>> loadAnnouncements(String classId) async {
    final result = await _execute<List<AnnouncementModel>>(() async {
      final rows = await _repository.listAnnouncements(
        _requireToken(),
        classId,
      );
      final announcements = rows.map(AnnouncementModel.fromJson).toList();
      _announcements[classId] = announcements;
      return announcements;
    });
    return result ?? const [];
  }

  Future<void> createAnnouncement(
    String classId, {
    required String title,
    required String content,
  }) async {
    await _execute<void>(() async {
      await _repository.createAnnouncement(
        _requireToken(),
        classId,
        title: title,
        content: content,
      );
      await loadAnnouncements(classId);
    }, successMessage: 'Announcement published.');
  }

  Future<void> updateAnnouncement(
    String classId,
    String announcementId, {
    required String title,
    required String content,
  }) async {
    await _execute<void>(() async {
      await _repository.updateAnnouncement(
        _requireToken(),
        announcementId,
        title: title,
        content: content,
      );
      await loadAnnouncements(classId);
    }, successMessage: 'Announcement updated.');
  }

  Future<void> deleteAnnouncement(String classId, String announcementId) async {
    await _execute<void>(() async {
      await _repository.deleteAnnouncement(_requireToken(), announcementId);
      await loadAnnouncements(classId);
    }, successMessage: 'Announcement deleted.');
  }

  Future<void> setAnnouncementPinned(
    String classId,
    String announcementId,
    bool pinned,
  ) async {
    await _execute<void>(
      () async {
        await _repository.pinAnnouncement(
          _requireToken(),
          announcementId,
          pinned,
        );
        await loadAnnouncements(classId);
      },
      successMessage: pinned
          ? 'Announcement pinned.'
          : 'Announcement unpinned.',
    );
  }

  Future<Uint8List?> exportReleasedGrades({String? classId}) =>
      _execute<Uint8List>(
        () => _repository.exportGrades(_requireToken(), classId: classId),
        successMessage: 'Released grades exported.',
      );

  void markNotificationRead(String id) {
    _setUnavailable(
      'Persistent notifications are not available in the backend.',
    );
  }

  void markAllNotificationsRead() {
    _setUnavailable(
      'Persistent notifications are not available in the backend.',
    );
  }

  int get studentTotalAssignments => studentAssignments.length;
  int get studentSubmittedCount => studentSubmissions
      .where((submission) => submission.status != SubmissionStatus.draft)
      .length;
  int get studentEvaluatedCount => studentSubmissions
      .where((submission) => submission.status == SubmissionStatus.evaluated)
      .length;
  int get studentPendingCount =>
      (studentAssignments.length - studentSubmittedCount).clamp(0, 999);
  int get teacherPendingReviewCount => _submissions
      .where(
        (submission) =>
            submission.status == SubmissionStatus.submitted ||
            submission.status == SubmissionStatus.returned,
      )
      .length;
  int get teacherEvaluatedCount => _submissions
      .where((submission) => submission.status == SubmissionStatus.evaluated)
      .length;

  List<ClassModel> getTeacherClasses([String? teacherId]) {
    final id = teacherId ?? _currentUser?.id;
    if (id == null) return const [];
    return _classes.where((item) => item.teacherId == id).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  List<ClassModel> getStudentClasses([String? studentId]) {
    final id = studentId ?? _currentUser?.id;
    if (id == null) return const [];
    if (_currentUser?.role == UserRole.student && id == _currentUser?.id) {
      return List.unmodifiable(_classes);
    }
    return _classes
        .where((item) => item.enrolledStudentIds.contains(id))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  List<UserModel> getClassStudents(String classId) {
    final classroom = _classes.where((item) => item.id == classId).firstOrNull;
    if (classroom == null) return const [];
    return _users
        .where((user) => classroom.enrolledStudentIds.contains(user.id))
        .toList();
  }

  List<AssignmentModel> getClassAssignments(String classId) =>
      _assignments.where((assignment) => assignment.classId == classId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<AssignmentModel> get studentAssignments {
    if (_currentUser?.role != UserRole.student) return const [];
    return _assignments.where((assignment) => assignment.isPublished).toList()
      ..sort((a, b) => a.deadline.compareTo(b.deadline));
  }

  Future<ClassModel?> createClass({
    required String name,
    required String subject,
    required String courseCode,
    String? section,
    String? semester,
    String? academicYear,
    String? description,
  }) async {
    final result = await _execute<Map<String, dynamic>>(() async {
      if (section == null || section.trim().isEmpty) {
        throw const ValidationException(
          message: 'A section is required by the class API.',
        );
      }
      final created = await _repository.createClass(_requireToken(), {
        'name': name.trim(),
        'section': section.trim(),
        'subject': subject.trim(),
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
      });
      _lastWarning =
          (courseCode.trim().isNotEmpty ||
              (semester?.trim().isNotEmpty ?? false) ||
              (academicYear?.trim().isNotEmpty ?? false))
          ? 'Course code, semester, and academic year are not stored by the current backend.'
          : null;
      await _loadData();
      return created;
    }, successMessage: 'Class created.');
    if (result == null) return null;
    return _classes.where((item) => item.id == result['id']).firstOrNull;
  }

  Future<void> updateClass({
    required String classId,
    required String name,
    required String subject,
    required String courseCode,
    String? section,
    String? semester,
    String? academicYear,
    String? description,
  }) async {
    await _execute<void>(() async {
      await _repository.updateClass(_requireToken(), classId, {
        'name': name.trim(),
        'section': section?.trim() ?? '',
        'subject': subject.trim(),
        'description': description?.trim() ?? '',
      });
      _lastWarning =
          (courseCode.trim().isNotEmpty ||
              (semester?.trim().isNotEmpty ?? false) ||
              (academicYear?.trim().isNotEmpty ?? false))
          ? 'Course code, semester, and academic year are not stored by the current backend.'
          : null;
      await _loadData();
    }, successMessage: 'Class updated.');
  }

  Future<void> toggleClassArchived(String classId) async {
    final classroom = _classes.where((item) => item.id == classId).firstOrNull;
    if (classroom == null) return;
    if (classroom.isArchived) {
      _setUnavailable('The current backend cannot restore archived classes.');
      return;
    }
    await _execute<void>(() async {
      await _repository.archiveClass(_requireToken(), classId);
      await _loadData();
    }, successMessage: 'Class archived.');
  }

  Future<String?> joinClass(String code) async {
    if (code.trim().isEmpty) {
      return 'Please enter a valid class code.';
    }
    await _execute<void>(() async {
      await _repository.joinClass(_requireToken(), code.trim().toUpperCase());
      await _loadData();
    }, successMessage: 'Joined class successfully.');
    return _lastError;
  }

  Future<void> removeStudentFromClass(String classId, String studentId) async {
    await _execute<void>(() async {
      await _repository.removeStudent(_requireToken(), classId, studentId);
      await _loadData();
    }, successMessage: 'Student removed from class.');
  }

  Future<void> leaveClass(String classId) async {
    await _execute<void>(() async {
      await _repository.leaveClass(_requireToken(), classId);
      await _loadData();
    }, successMessage: 'You left the class.');
  }

  SubmissionModel? getStudentSubmission(
    String assignmentId,
    String studentId,
  ) => _submissions
      .where(
        (submission) =>
            submission.assignmentId == assignmentId &&
            submission.studentId == studentId,
      )
      .firstOrNull;

  List<ClassStudentSubmissionStatus> getClassAssignmentSubmissions(
    String assignmentId,
  ) {
    final assignment = getAssignmentById(assignmentId);
    if (assignment == null || assignment.classId == null) return const [];
    final classroom = _classes
        .where((item) => item.id == assignment.classId)
        .firstOrNull;
    if (classroom == null) return const [];
    return getClassStudents(classroom.id).map((student) {
      final submission = getStudentSubmission(assignmentId, student.id);
      final statusLabel = submission == null
          ? (assignment.isOverdue ? 'Missing / Overdue' : 'Not Submitted')
          : switch (submission.status) {
              SubmissionStatus.evaluated => 'Graded',
              SubmissionStatus.returned => 'Returned',
              SubmissionStatus.draft => 'Draft',
              SubmissionStatus.flagged => 'Flagged',
              SubmissionStatus.submitted => 'Submitted',
            };
      final color = submission == null
          ? (assignment.isOverdue
                ? const Color(0xFFEF4444)
                : const Color(0xFF64748B))
          : switch (submission.status) {
              SubmissionStatus.evaluated => const Color(0xFF10B981),
              SubmissionStatus.returned => const Color(0xFFF59E0B),
              SubmissionStatus.flagged => const Color(0xFFEF4444),
              SubmissionStatus.draft => const Color(0xFF64748B),
              SubmissionStatus.submitted => const Color(0xFF2563EB),
            };
      return ClassStudentSubmissionStatus(
        student: student,
        assignment: assignment,
        submission: submission,
        statusLabel: statusLabel,
        statusColor: color,
      );
    }).toList();
  }

  Future<T?> _execute<T>(
    Future<T> Function() action, {
    String? successMessage,
  }) async {
    _beginOperation();
    try {
      final result = await action();
      if (successMessage != null) _setSuccess(successMessage);
      return result;
    } on UnauthorizedException catch (error) {
      await _expireSession();
      _setError(error.message);
      return null;
    } on ApiException catch (error) {
      _setError(error.message);
      return null;
    } on FormatException {
      _setError('The server returned data in an unexpected format.');
      return null;
    } on TypeError {
      _setError('The server returned data that Academix could not read.');
      return null;
    } finally {
      _endOperation();
    }
  }

  Future<void> _loadData() async {
    final token = _requireToken();
    final user = _currentUser;
    if (user == null)
      throw const UnauthorizedException(message: 'Sign in again.');

    final dashboard = await _repository.dashboard(token, _roleName(user.role));
    final classRows = await _repository.listClasses(token);
    final rosterRows = user.role == UserRole.teacher
        ? await Future.wait(
            classRows.map(
              (row) =>
                  _repository.listClassStudents(token, row['id'] as String),
            ),
          )
        : <List<Map<String, dynamic>>>[];
    final classes = <ClassModel>[];
    final usersById = <String, UserModel>{user.id: user};
    for (var index = 0; index < classRows.length; index++) {
      final roster = user.role == UserRole.teacher
          ? rosterRows[index]
          : const [];
      final studentIds = roster
          .map((item) => item['student_id'] as String)
          .toList();
      classes.add(
        ClassModel.fromApiJson(classRows[index], studentIds: studentIds),
      );
      for (final student in roster) {
        final email = student['student_id'] as String;
        usersById[email] = UserModel(
          id: email,
          fullName: student['name'] as String,
          email: email,
          password: '',
          role: UserRole.student,
          academicId: email,
          department: '',
          semesterOrDesignation: '',
        );
      }
    }
    final assignmentRows = user.role == UserRole.teacher
        ? (await Future.wait(
            classes.map(
              (classroom) =>
                  _repository.listClassAssignments(token, classroom.id),
            ),
          )).expand((items) => items).toList()
        : await _repository.listStudentAssignments(token);
    final assignmentModels = assignmentRows.map((row) {
      final classroom = classes
          .where((item) => item.id == row['class_id'])
          .firstOrNull;
      return AssignmentModel.fromApiJson(
        row,
        className: classroom?.name ?? '',
        subject: classroom?.subject ?? '',
        courseCode: classroom?.courseCode ?? '',
        teacherName: row['teacher_id'] as String? ?? '',
        enrolledStudentCount: classroom?.enrolledCount ?? 0,
      );
    }).toList();
    final submissionRows = user.role == UserRole.teacher
        ? (await Future.wait(
            assignmentModels.map(
              (assignment) => _repository.listSubmissions(token, assignment.id),
            ),
          )).expand((items) => items).toList()
        : await _repository.listMySubmissions(token);
    final submissionModels = submissionRows
        .map(
          (row) => SubmissionModel.fromApiJson(
            row,
            currentStudentName: user.fullName,
          ),
        )
        .toList();

    _dashboardData = dashboard;
    _users
      ..clear()
      ..addAll(usersById.values);
    _classes
      ..clear()
      ..addAll(classes);
    _assignments
      ..clear()
      ..addAll(assignmentModels);
    _submissions
      ..clear()
      ..addAll(submissionModels);
    _announcements.clear();
    notifyListeners();
  }

  Future<EvaluationJobModel?> _loadEvaluation(String submissionId) async {
    final raw = await _repository.latestEvaluation(
      _requireToken(),
      submissionId,
    );
    final job = raw == null ? null : EvaluationJobModel.fromJson(raw);
    _evaluationJobs[submissionId] = job;
    notifyListeners();
    return job;
  }

  String _requireToken() {
    final token = _accessToken;
    if (token == null || token.isEmpty) {
      throw const UnauthorizedException(message: 'Sign in to continue.');
    }
    return token;
  }

  UserModel _userFromApi(Map<String, dynamic> json) {
    final email = json['email'];
    final name = json['name'];
    final role = json['role'];
    if (email is! String || name is! String || role is! String) {
      throw const FormatException('The account response is incomplete.');
    }
    final userRole = switch (role) {
      'teacher' => UserRole.teacher,
      'student' => UserRole.student,
      _ => throw const FormatException('The account has an unsupported role.'),
    };
    return UserModel(
      id: email,
      fullName: name,
      email: email,
      password: '',
      role: userRole,
      academicId: email,
      department: '',
      semesterOrDesignation: '',
    );
  }

  Map<String, Object?>? _parseRubric(String? source) {
    if (source == null || source.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic> &&
          decoded['questions'] is List &&
          (decoded['questions'] as List).isNotEmpty) {
        return decoded.cast<String, Object?>();
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String _roleName(UserRole role) =>
      role == UserRole.teacher ? 'teacher' : 'student';

  String _roleLabel(UserRole role) =>
      role == UserRole.teacher ? 'Teacher' : 'Student';

  Future<void> _expireSession() async {
    _accessToken = null;
    _currentUser = null;
    _clearData();
    await _storage.clearAccessToken();
    notifyListeners();
  }

  void _clearSessionData() {
    _accessToken = null;
    _currentUser = null;
    _clearData();
    notifyListeners();
  }

  void _clearData() {
    _users.clear();
    _classes.clear();
    _assignments.clear();
    _submissions.clear();
    _announcements.clear();
    _evaluationJobs.clear();
    _dashboardData = const {};
  }

  void _beginOperation() {
    _activeOperations++;
    _lastError = null;
    _lastWarning = null;
    notifyListeners();
  }

  void _endOperation() {
    _activeOperations = (_activeOperations - 1).clamp(0, 999);
    notifyListeners();
  }

  void _setError(String message) {
    _lastError = message;
    _lastSuccess = null;
    _feedbackVersion++;
    notifyListeners();
  }

  void _setSuccess(String message) {
    _lastError = null;
    _lastSuccess = message;
    _feedbackVersion++;
    notifyListeners();
  }

  void _setUnavailable(String message) => _setError(message);

  void clearFeedback() {
    _lastError = null;
    _lastSuccess = null;
    _lastWarning = null;
  }
}

class ClassStudentSubmissionStatus {
  const ClassStudentSubmissionStatus({
    required this.student,
    required this.assignment,
    this.submission,
    required this.statusLabel,
    required this.statusColor,
  });

  final UserModel student;
  final AssignmentModel assignment;
  final SubmissionModel? submission;
  final String statusLabel;
  final Color statusColor;

  bool get hasSubmitted => submission != null;
  bool get isEvaluated => submission?.status == SubmissionStatus.evaluated;
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
