import 'package:academix/models/ai_evaluation_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AI suggestions remain distinct from teacher-approved marks', () {
    final evaluation = AIEvaluationModel.fromJson({
      'id': 'evaluation-1',
      'suggested_total': '7.50',
      'approved_marks': null,
      'teacher_feedback': null,
      'maximum_marks': '10.00',
      'confidence': '0.82',
      'explanation': 'Provisional explanation',
      'feedback': 'Provisional feedback',
      'model_name': 'test-model',
      'model_version': 'test-version',
      'review_status': 'pending',
      'question_evaluations': [
        {
          'question_id': 'q1',
          'suggested_marks': '7.50',
          'teacher_marks': null,
          'maximum_marks': '10.00',
          'confidence': '0.82',
          'explanation': 'Evidence-based explanation',
          'feedback': 'Question feedback',
          'evidence': ['Relevant sentence'],
          'needs_review': false,
        },
      ],
    });

    expect(evaluation.suggestedTotal, 7.5);
    expect(evaluation.approvedMarks, isNull);
    expect(evaluation.reviewStatus, 'pending');
    expect(evaluation.questions.single.suggestedMarks, 7.5);
    expect(evaluation.questions.single.teacherMarks, isNull);
  });
}
