import 'uploaded_file_model.dart';

class AssignmentModel {
  final String id;
  final String? classId; // Linked Classroom ID
  final String? className;
  final String title;
  final String subject;
  final String courseCode;
  final String description;
  final List<String> instructions;
  final num totalMarks;
  final DateTime deadline;
  final List<String> allowedFormats;
  final String teacherName;
  final int totalStudentsEnrolled;
  final DateTime createdAt;
  final DateTime? evaluationTimeline;
  final String? rubricType;
  final String? rubricFileName;
  final String? rubricContent;
  final bool isEvaluationCompleted;
  final bool isPublished;
  final bool isArchived;
  final List<UploadedFileModel> attachments;

  const AssignmentModel({
    required this.id,
    this.classId,
    this.className,
    required this.title,
    required this.subject,
    required this.courseCode,
    required this.description,
    required this.instructions,
    required this.totalMarks,
    required this.deadline,
    required this.allowedFormats,
    required this.teacherName,
    this.totalStudentsEnrolled = 32,
    required this.createdAt,
    this.evaluationTimeline,
    this.rubricType,
    this.rubricFileName,
    this.rubricContent,
    this.isEvaluationCompleted = false,
    this.isPublished = false,
    this.isArchived = false,
    this.attachments = const [],
  });

  factory AssignmentModel.fromApiJson(
    Map<String, dynamic> json, {
    required String className,
    required String subject,
    required String courseCode,
    required String teacherName,
    required int enrolledStudentCount,
  }) {
    final dueDate = DateTime.parse(json['due_date'] as String);
    final attachments = (json['attachments'] as List<dynamic>? ?? const [])
        .map((item) => UploadedFileModel.fromJson(item as Map<String, dynamic>))
        .toList();
    return AssignmentModel(
      id: json['id'] as String,
      classId: json['class_id'] as String,
      className: className,
      title: json['title'] as String,
      subject: subject,
      courseCode: courseCode,
      description: json['instructions'] as String,
      instructions: (json['instructions'] as String)
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList(),
      totalMarks: _asNumber(json['total_marks']),
      deadline: dueDate,
      allowedFormats: const ['PDF', 'DOC', 'DOCX', 'PNG', 'JPG', 'JPEG'],
      teacherName: teacherName,
      totalStudentsEnrolled: enrolledStudentCount,
      createdAt: DateTime.parse(json['created_at'] as String),
      isEvaluationCompleted: ((json['graded_count'] as num?)?.toInt() ?? 0) > 0,
      isPublished: json['is_published'] as bool,
      isArchived: json['is_archived'] as bool,
      attachments: attachments,
    );
  }

  bool get isOverdue => deadline.isBefore(DateTime.now());

  AssignmentModel copyWith({
    String? classId,
    String? className,
    String? title,
    String? subject,
    String? courseCode,
    String? description,
    List<String>? instructions,
    num? totalMarks,
    DateTime? deadline,
    List<String>? allowedFormats,
    String? teacherName,
    int? totalStudentsEnrolled,
    DateTime? evaluationTimeline,
    String? rubricType,
    String? rubricFileName,
    String? rubricContent,
    bool? isEvaluationCompleted,
    bool? isPublished,
    bool? isArchived,
    List<UploadedFileModel>? attachments,
  }) {
    return AssignmentModel(
      id: id,
      classId: classId ?? this.classId,
      className: className ?? this.className,
      title: title ?? this.title,
      subject: subject ?? this.subject,
      courseCode: courseCode ?? this.courseCode,
      description: description ?? this.description,
      instructions: instructions ?? this.instructions,
      totalMarks: totalMarks ?? this.totalMarks,
      deadline: deadline ?? this.deadline,
      allowedFormats: allowedFormats ?? this.allowedFormats,
      teacherName: teacherName ?? this.teacherName,
      totalStudentsEnrolled:
          totalStudentsEnrolled ?? this.totalStudentsEnrolled,
      createdAt: createdAt,
      evaluationTimeline: evaluationTimeline ?? this.evaluationTimeline,
      rubricType: rubricType ?? this.rubricType,
      rubricFileName: rubricFileName ?? this.rubricFileName,
      rubricContent: rubricContent ?? this.rubricContent,
      isEvaluationCompleted:
          isEvaluationCompleted ?? this.isEvaluationCompleted,
      isPublished: isPublished ?? this.isPublished,
      isArchived: isArchived ?? this.isArchived,
      attachments: attachments ?? this.attachments,
    );
  }
}

num _asNumber(Object? value) {
  final parsed = value is num ? value : num.parse(value.toString());
  if (!parsed.isFinite) {
    throw FormatException('Assignment total marks must be finite.');
  }
  return parsed % 1 == 0 ? parsed.toInt() : parsed;
}
