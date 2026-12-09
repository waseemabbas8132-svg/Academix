import 'evaluation_model.dart';
import 'feedback_model.dart';
import 'uploaded_file_model.dart';

enum SubmissionStatus { draft, submitted, evaluated, returned, flagged }

class SubmissionModel {
  final String id;
  final String assignmentId;
  final String studentId;
  final String studentName;
  final String studentRollNo;
  final String fileName;
  final String fileFormat;
  final int fileSizeKb;
  final DateTime submittedAt;
  final String referenceNumber;
  final String extractedText;
  final SubmissionStatus status;
  final EvaluationModel? evaluation;
  final List<FeedbackModel> feedbackList;
  final String? submissionText;
  final double? marksObtained;
  final String? teacherFeedback;
  final List<UploadedFileModel> attachments;

  const SubmissionModel({
    required this.id,
    required this.assignmentId,
    required this.studentId,
    required this.studentName,
    required this.studentRollNo,
    required this.fileName,
    required this.fileFormat,
    required this.fileSizeKb,
    required this.submittedAt,
    required this.referenceNumber,
    required this.extractedText,
    required this.status,
    this.evaluation,
    this.feedbackList = const [],
    this.submissionText,
    this.marksObtained,
    this.teacherFeedback,
    this.attachments = const [],
  });

  factory SubmissionModel.fromApiJson(
    Map<String, dynamic> json, {
    String? currentStudentName,
  }) {
    final attachments = (json['attachments'] as List<dynamic>? ?? const [])
        .map(
          (item) => UploadedFileModel.fromJson(item as Map<String, dynamic>),
        )
        .toList();
    final studentId = json['student_id'] as String;
    final rawStatus = json['status'] as String;
    final status = switch (rawStatus) {
      'draft' => SubmissionStatus.draft,
      'graded' => SubmissionStatus.evaluated,
      'returned' => SubmissionStatus.returned,
      _ => SubmissionStatus.submitted,
    };
    final timestamp =
        json['submitted_at'] as String? ?? json['updated_at'] as String;
    final filename = attachments.isEmpty
        ? 'Text submission'
        : attachments.map((file) => file.filename).join(', ');
    final extension = attachments.isEmpty
        ? ''
        : attachments.first.filename.split('.').last.toUpperCase();
    final sizeBytes = attachments.fold<int>(
      0,
      (total, file) => total + file.sizeBytes,
    );
    final marks = json['marks_obtained'];
    return SubmissionModel(
      id: json['id'] as String,
      assignmentId: json['assignment_id'] as String,
      studentId: studentId,
      studentName:
          json['student_name'] as String? ??
          currentStudentName ??
          studentId,
      studentRollNo: studentId,
      fileName: filename,
      fileFormat: extension,
      fileSizeKb: (sizeBytes / 1024).ceil(),
      submittedAt: DateTime.parse(timestamp),
      referenceNumber: json['id'] as String,
      extractedText: json['submission_text'] as String? ?? '',
      status: status,
      submissionText: json['submission_text'] as String?,
      marksObtained: marks == null
          ? null
          : marks is num
          ? marks.toDouble()
          : double.parse(marks.toString()),
      teacherFeedback: json['teacher_feedback'] as String?,
      attachments: attachments,
    );
  }

  String get formattedFileSize {
    if (fileSizeKb >= 1024) {
      return '${(fileSizeKb / 1024).toStringAsFixed(2)} MB';
    }
    return '$fileSizeKb KB';
  }

  SubmissionModel copyWith({
    SubmissionStatus? status,
    EvaluationModel? evaluation,
    List<FeedbackModel>? feedbackList,
    String? fileName,
    String? fileFormat,
    int? fileSizeKb,
    String? extractedText,
    String? submissionText,
    double? marksObtained,
    String? teacherFeedback,
    List<UploadedFileModel>? attachments,
  }) {
    return SubmissionModel(
      id: id,
      assignmentId: assignmentId,
      studentId: studentId,
      studentName: studentName,
      studentRollNo: studentRollNo,
      fileName: fileName ?? this.fileName,
      fileFormat: fileFormat ?? this.fileFormat,
      fileSizeKb: fileSizeKb ?? this.fileSizeKb,
      submittedAt: submittedAt,
      referenceNumber: referenceNumber,
      extractedText: extractedText ?? this.extractedText,
      status: status ?? this.status,
      evaluation: evaluation ?? this.evaluation,
      feedbackList: feedbackList ?? this.feedbackList,
      submissionText: submissionText ?? this.submissionText,
      marksObtained: marksObtained ?? this.marksObtained,
      teacherFeedback: teacherFeedback ?? this.teacherFeedback,
      attachments: attachments ?? this.attachments,
    );
  }
}
