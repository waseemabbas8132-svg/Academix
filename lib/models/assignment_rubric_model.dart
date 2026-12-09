class AssignmentRubricModel {
  const AssignmentRubricModel({
    required this.id,
    required this.assignmentId,
    required this.teacherInstructions,
    required this.modelAnswer,
    required this.questions,
    required this.updatedAt,
  });

  final String id;
  final String assignmentId;
  final String? teacherInstructions;
  final String? modelAnswer;
  final List<AssignmentRubricQuestion> questions;
  final DateTime updatedAt;

  factory AssignmentRubricModel.fromJson(Map<String, dynamic> json) {
    return AssignmentRubricModel(
      id: _requiredString(json, 'id'),
      assignmentId: _requiredString(json, 'assignment_id'),
      teacherInstructions: _optionalString(json, 'teacher_instructions'),
      modelAnswer: _optionalString(json, 'model_answer'),
      questions: _objectList(
        json['questions'],
        'questions',
      ).map(AssignmentRubricQuestion.fromJson).toList(),
      updatedAt: DateTime.parse(_requiredString(json, 'updated_at')),
    );
  }
}

class AssignmentRubricQuestion {
  const AssignmentRubricQuestion({
    required this.questionId,
    required this.prompt,
    required this.maxMarks,
    required this.modelAnswer,
    required this.acceptableAnswers,
    required this.criteria,
    required this.partialCreditRules,
  });

  final String questionId;
  final String prompt;
  final num maxMarks;
  final String? modelAnswer;
  final List<String> acceptableAnswers;
  final List<AssignmentRubricCriterion> criteria;
  final List<String> partialCreditRules;

  factory AssignmentRubricQuestion.fromJson(Map<String, dynamic> json) {
    return AssignmentRubricQuestion(
      questionId: _requiredString(json, 'question_id'),
      prompt: _requiredString(json, 'prompt'),
      maxMarks: _requiredNumber(json, 'max_marks'),
      modelAnswer: _optionalString(json, 'model_answer'),
      acceptableAnswers: _stringList(
        json['acceptable_answers'],
        'acceptable_answers',
      ),
      criteria: _objectList(
        json['criteria'],
        'criteria',
      ).map(AssignmentRubricCriterion.fromJson).toList(),
      partialCreditRules: _stringList(
        json['partial_credit_rules'],
        'partial_credit_rules',
      ),
    );
  }
}

class AssignmentRubricCriterion {
  const AssignmentRubricCriterion({
    required this.description,
    required this.marks,
    required this.keywords,
    required this.concepts,
  });

  final String description;
  final num marks;
  final List<String> keywords;
  final List<String> concepts;

  factory AssignmentRubricCriterion.fromJson(Map<String, dynamic> json) {
    return AssignmentRubricCriterion(
      description: _requiredString(json, 'description'),
      marks: _requiredNumber(json, 'marks'),
      keywords: _stringList(json['keywords'], 'keywords'),
      concepts: _stringList(json['concepts'], 'concepts'),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('Rubric field "$key" must be a string.');
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Rubric field "$key" must be a string or null.');
}

num _requiredNumber(Map<String, dynamic> json, String key) {
  final value = json[key];
  final parsed = value is num
      ? value
      : value is String
      ? num.tryParse(value)
      : null;
  if (parsed == null || !parsed.isFinite) {
    throw FormatException('Rubric field "$key" must be a finite number.');
  }
  return parsed;
}

List<Map<String, dynamic>> _objectList(Object? value, String key) {
  if (value is! List) {
    throw FormatException('Rubric field "$key" must be a list.');
  }
  return value.map((item) {
    if (item is Map<String, dynamic>) return item;
    throw FormatException('Rubric field "$key" contains an invalid item.');
  }).toList();
}

List<String> _stringList(Object? value, String key) {
  if (value == null) return const [];
  if (value is! List) {
    throw FormatException('Rubric field "$key" must be a list of strings.');
  }
  return value.map((item) {
    if (item is String) return item;
    throw FormatException('Rubric field "$key" contains a non-string item.');
  }).toList();
}
