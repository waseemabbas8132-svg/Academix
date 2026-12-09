import 'package:academix/core/state/academix_provider.dart';
import 'package:academix/features/teacher/evaluation/teacher_evaluation_screens.dart';
import 'package:academix/models/ai_evaluation_model.dart';
import 'package:academix/models/assignment_model.dart';
import 'package:academix/models/submission_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _ReviewProvider extends AcademiXProvider {
  _ReviewProvider(this.submission, this.assignment, this.job);

  final SubmissionModel submission;
  final AssignmentModel assignment;
  final EvaluationJobModel job;
  int approvalCalls = 0;
  double? approvedMarks;
  String? approvedFeedback;

  @override
  SubmissionModel? getSubmissionById(String submissionId) =>
      submissionId == submission.id ? submission : null;

  @override
  AssignmentModel? getAssignmentById(String assignmentId) =>
      assignmentId == assignment.id ? assignment : null;

  @override
  EvaluationJobModel? evaluationForSubmission(String submissionId) =>
      submissionId == submission.id ? job : null;

  @override
  Future<EvaluationJobModel?> loadEvaluationForSubmission(
    String submissionId,
  ) async => evaluationForSubmission(submissionId);

  @override
  Future<void> approveGrade({
    required String submissionId,
    required double finalMarks,
    required String finalComment,
    Map<String, double>? questionMarks,
    Map<String, String> questionFeedback = const {},
  }) async {
    approvalCalls++;
    approvedMarks = finalMarks;
    approvedFeedback = finalComment;
  }
}

void main() {
  testWidgets('teacher can edit provisional marks before approval', (
    tester,
  ) async {
    final submission = SubmissionModel(
      id: 'submission-1',
      assignmentId: 'assignment-1',
      studentId: 'student@example.test',
      studentName: 'Test Student',
      studentRollNo: 'student-1',
      fileName: 'answer.png',
      fileFormat: 'PNG',
      fileSizeKb: 1,
      submittedAt: DateTime.utc(2026, 12, 6),
      referenceNumber: 'submission-1',
      extractedText: 'Water evaporates.',
      status: SubmissionStatus.submitted,
    );
    final assignment = AssignmentModel(
      id: 'assignment-1',
      classId: 'class-1',
      title: 'Water cycle',
      subject: 'Science',
      courseCode: 'SCI-1',
      description: 'Explain the water cycle.',
      instructions: const ['Explain the water cycle.'],
      totalMarks: 10,
      deadline: DateTime.utc(2026, 12, 10),
      allowedFormats: const ['PDF', 'PNG'],
      teacherName: 'Teacher',
      createdAt: DateTime.utc(2026, 12, 1),
      isPublished: true,
    );
    const evaluation = AIEvaluationModel(
      id: 'evaluation-1',
      suggestedTotal: 8,
      maximumMarks: 10,
      confidence: 0.9,
      explanation: 'The answer includes relevant evidence.',
      feedback: 'Provisional feedback',
      modelName: 'test-model',
      modelVersion: 'test-version',
      reviewStatus: 'pending',
      questions: [
        QuestionEvaluationModel(
          questionId: 'q1',
          suggestedMarks: 8,
          maximumMarks: 10,
          confidence: 0.9,
          explanation: 'Relevant answer.',
          feedback: 'Provisional question feedback',
          evidence: ['Water evaporates.'],
          needsReview: false,
        ),
      ],
    );
    const job = EvaluationJobModel(
      id: 'job-1',
      submissionId: 'submission-1',
      status: 'completed',
      attemptCount: 1,
      extractedAnswers: [
        ExtractedAnswerModel(
          segmentNumber: 1,
          text: 'Water evaporates.',
          source: 'answer.png',
          needsReview: false,
        ),
      ],
      evaluation: evaluation,
    );
    final provider = _ReviewProvider(submission, assignment, job);

    await tester.pumpWidget(
      ChangeNotifierProvider<AcademiXProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: TeacherSubmissionReviewScreen(submissionId: 'submission-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Provisional AI evaluation'), findsOneWidget);
    expect(find.text('Water evaporates.'), findsWidgets);
    expect(find.text('Approve marks for publication'), findsOneWidget);
    expect(find.text('Publish official grade'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextField, 'Final marks for q1'),
      '7',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Teacher feedback (required)'),
      'Teacher reviewed the answer.',
    );
    await tester.ensureVisible(find.text('Approve marks for publication'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve marks for publication'));
    await tester.pumpAndSettle();

    expect(provider.approvalCalls, 1);
    expect(provider.approvedMarks, 7);
    expect(provider.approvedFeedback, 'Teacher reviewed the answer.');
  });
}
