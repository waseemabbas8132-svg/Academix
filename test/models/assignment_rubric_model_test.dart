import 'package:academix/models/assignment_rubric_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses structured rubric questions and decimal-string marks', () {
    final rubric = AssignmentRubricModel.fromJson({
      'id': 'rubric-1',
      'assignment_id': 'assignment-1',
      'teacher_instructions': 'Award partial credit.',
      'model_answer': 'Water changes state.',
      'updated_at': '2026-12-09T10:00:00Z',
      'questions': [
        {
          'question_id': 'q1',
          'prompt': 'Explain evaporation.',
          'max_marks': '10.00',
          'model_answer': 'Liquid water becomes vapour.',
          'acceptable_answers': ['Water becomes vapour.'],
          'criteria': [
            {
              'description': 'Explains the process',
              'marks': '7.50',
              'keywords': ['water'],
              'concepts': ['phase change'],
            },
          ],
          'partial_credit_rules': ['Award half credit for a partial answer.'],
        },
      ],
    });

    expect(rubric.teacherInstructions, 'Award partial credit.');
    expect(rubric.modelAnswer, 'Water changes state.');
    expect(rubric.questions.single.maxMarks, 10);
    expect(rubric.questions.single.acceptableAnswers, [
      'Water becomes vapour.',
    ]);
    expect(rubric.questions.single.criteria.single.marks, 7.5);
    expect(rubric.questions.single.criteria.single.keywords, ['water']);
    expect(rubric.questions.single.criteria.single.concepts, ['phase change']);
    expect(rubric.questions.single.partialCreditRules, [
      'Award half credit for a partial answer.',
    ]);
  });

  test('rejects malformed rubric question data', () {
    expect(
      () => AssignmentRubricModel.fromJson({
        'id': 'rubric-1',
        'assignment_id': 'assignment-1',
        'teacher_instructions': null,
        'model_answer': null,
        'updated_at': '2026-12-09T10:00:00Z',
        'questions': [
          {
            'question_id': 'q1',
            'prompt': 'Explain evaporation.',
            'max_marks': 'NaN',
          },
        ],
      }),
      throwsFormatException,
    );
  });
}
