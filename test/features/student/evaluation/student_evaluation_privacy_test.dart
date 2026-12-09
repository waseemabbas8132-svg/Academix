import 'package:academix/core/state/academix_provider.dart';
import 'package:academix/features/student/evaluation/student_evaluation_screens.dart';
import 'package:academix/models/assignment_model.dart';
import 'package:academix/models/submission_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _SubmissionProvider extends AcademiXProvider {
  _SubmissionProvider(this.submission);

  final SubmissionModel submission;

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

  @override
  SubmissionModel? getSubmissionById(String submissionId) =>
      submissionId == submission.id ? submission : null;

  @override
  AssignmentModel? getAssignmentById(String assignmentId) =>
      assignmentId == assignment.id ? assignment : null;
}

SubmissionModel _submission({
  required SubmissionStatus status,
  double? marks,
  String? feedback,
}) => SubmissionModel(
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
  extractedText: '',
  status: status,
  marksObtained: marks,
  teacherFeedback: feedback,
);

Widget _screen(SubmissionModel submission) =>
    ChangeNotifierProvider<AcademiXProvider>.value(
      value: _SubmissionProvider(submission),
      child: const MaterialApp(
        home: StudentEvaluationDetailScreen(submissionId: 'submission-1'),
      ),
    );

void main() {
  testWidgets('unpublished marks and feedback remain hidden from students', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        _submission(
          status: SubmissionStatus.submitted,
          marks: 8,
          feedback: 'Private teacher feedback',
        ),
      ),
    );

    expect(find.text('Official grade'), findsNothing);
    expect(find.text('8.00 / 10'), findsNothing);
    expect(find.text('Private teacher feedback'), findsNothing);
    expect(find.textContaining('teacher has not published'), findsOneWidget);
  });

  testWidgets('official grade and feedback appear after publication', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        _submission(
          status: SubmissionStatus.evaluated,
          marks: 8,
          feedback: 'Published teacher feedback',
        ),
      ),
    );

    expect(find.text('Official grade'), findsOneWidget);
    expect(find.text('8.00 / 10'), findsOneWidget);
    expect(find.text('Published teacher feedback'), findsOneWidget);
  });
}
