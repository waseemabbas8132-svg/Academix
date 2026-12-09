class ExtractedAnswerModel {
  const ExtractedAnswerModel({
    required this.segmentNumber,
    required this.text,
    required this.source,
    required this.needsReview,
    this.pageNumber,
    this.ocrConfidence,
  });

  final int segmentNumber;
  final int? pageNumber;
  final String text;
  final String source;
  final double? ocrConfidence;
  final bool needsReview;

  factory ExtractedAnswerModel.fromJson(Map<String, dynamic> json) =>
      ExtractedAnswerModel(
        segmentNumber: (json['segment_number'] as num).toInt(),
        pageNumber: (json['page_number'] as num?)?.toInt(),
        text: json['text'] as String,
        source: json['source'] as String,
        ocrConfidence: _nullableDouble(json['ocr_confidence']),
        needsReview: json['needs_review'] as bool,
      );
}

class QuestionEvaluationModel {
  const QuestionEvaluationModel({
    required this.questionId,
    required this.maximumMarks,
    required this.confidence,
    required this.explanation,
    required this.feedback,
    required this.evidence,
    required this.needsReview,
    this.suggestedMarks,
    this.teacherMarks,
  });

  final String questionId;
  final double? suggestedMarks;
  final double? teacherMarks;
  final double maximumMarks;
  final double confidence;
  final String explanation;
  final String feedback;
  final List<String> evidence;
  final bool needsReview;

  factory QuestionEvaluationModel.fromJson(Map<String, dynamic> json) =>
      QuestionEvaluationModel(
        questionId: json['question_id'] as String,
        suggestedMarks: _nullableDouble(json['suggested_marks']),
        teacherMarks: _nullableDouble(json['teacher_marks']),
        maximumMarks: _asDouble(json['maximum_marks']),
        confidence: _asDouble(json['confidence']),
        explanation: json['explanation'] as String,
        feedback: json['feedback'] as String,
        evidence: _strings(json['evidence']),
        needsReview: json['needs_review'] as bool,
      );
}

class AIEvaluationModel {
  const AIEvaluationModel({
    required this.id,
    required this.maximumMarks,
    required this.confidence,
    required this.explanation,
    required this.feedback,
    required this.modelName,
    required this.modelVersion,
    required this.reviewStatus,
    required this.questions,
    this.suggestedTotal,
    this.approvedMarks,
    this.teacherFeedback,
  });

  final String id;
  final double? suggestedTotal;
  final double? approvedMarks;
  final String? teacherFeedback;
  final double maximumMarks;
  final double confidence;
  final String explanation;
  final String feedback;
  final String modelName;
  final String modelVersion;
  final String reviewStatus;
  final List<QuestionEvaluationModel> questions;

  factory AIEvaluationModel.fromJson(Map<String, dynamic> json) =>
      AIEvaluationModel(
        id: json['id'] as String,
        suggestedTotal: _nullableDouble(json['suggested_total']),
        approvedMarks: _nullableDouble(json['approved_marks']),
        teacherFeedback: json['teacher_feedback'] as String?,
        maximumMarks: _asDouble(json['maximum_marks']),
        confidence: _asDouble(json['confidence']),
        explanation: json['explanation'] as String,
        feedback: json['feedback'] as String,
        modelName: json['model_name'] as String,
        modelVersion: json['model_version'] as String,
        reviewStatus: json['review_status'] as String,
        questions: (json['question_evaluations'] as List<dynamic>)
            .map(
              (item) => QuestionEvaluationModel.fromJson(
                item as Map<String, dynamic>,
              ),
            )
            .toList(),
      );
}

class EvaluationJobModel {
  const EvaluationJobModel({
    required this.id,
    required this.submissionId,
    required this.status,
    required this.attemptCount,
    required this.extractedAnswers,
    this.errorSummary,
    this.evaluation,
  });

  final String id;
  final String submissionId;
  final String status;
  final int attemptCount;
  final String? errorSummary;
  final List<ExtractedAnswerModel> extractedAnswers;
  final AIEvaluationModel? evaluation;

  factory EvaluationJobModel.fromJson(Map<String, dynamic> json) =>
      EvaluationJobModel(
        id: json['id'] as String,
        submissionId: json['submission_id'] as String,
        status: json['status'] as String,
        attemptCount: (json['attempt_count'] as num).toInt(),
        errorSummary: json['error_summary'] as String?,
        extractedAnswers: (json['extracted_answers'] as List<dynamic>)
            .map(
              (item) => ExtractedAnswerModel.fromJson(
                item as Map<String, dynamic>,
              ),
            )
            .toList(),
        evaluation: json['evaluation'] == null
            ? null
            : AIEvaluationModel.fromJson(
                json['evaluation'] as Map<String, dynamic>,
              ),
      );
}

double _asDouble(Object? value) =>
    value is num ? value.toDouble() : double.parse(value.toString());

double? _nullableDouble(Object? value) =>
    value == null ? null : _asDouble(value);

List<String> _strings(Object? value) =>
    (value as List<dynamic>? ?? const []).cast<String>();
