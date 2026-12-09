import 'dart:async';

import 'package:academix/core/network/api_exceptions.dart';
import 'package:academix/core/state/academix_provider.dart';
import 'package:academix/features/teacher/assignments/structured_rubric_section.dart';
import 'package:academix/features/teacher/assignments/teacher_assignments_screens.dart';
import 'package:academix/models/assignment_model.dart';
import 'package:academix/models/assignment_rubric_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'teacher assignment detail loads and displays structured rubric',
    (tester) async {
      final provider = _RubricProvider();
      await tester.pumpWidget(
        ChangeNotifierProvider<AcademiXProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: TeacherAssignmentDetailScreen(assignmentId: 'assignment-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(provider.rubricLoadCount, 1);
      expect(find.text('Structured evaluation rubric'), findsOneWidget);
      expect(find.text('Award partial credit.'), findsOneWidget);
      expect(find.text('Question 1 · 10 marks'), findsOneWidget);
      expect(find.text('Explain evaporation.'), findsNWidgets(2));
      expect(find.text('Liquid water becomes vapour.'), findsOneWidget);
      expect(find.text('• Water becomes vapour.'), findsOneWidget);
      expect(find.text('Explains the process'), findsOneWidget);
      expect(find.text('7.5 marks'), findsOneWidget);
      expect(find.text('• water'), findsOneWidget);
      expect(find.text('• phase change'), findsOneWidget);
      expect(
        find.text('• Award half credit for a partial answer.'),
        findsOneWidget,
      );
      expect(find.textContaining('PDF'), findsNothing);
      expect(find.text('Scoring Rubric Document'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('shows a clear missing-rubric state for a 404 response', (
    tester,
  ) async {
    final rubricCompleter = Completer<AssignmentRubricModel>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StructuredRubricSection(
            rubricFuture: rubricCompleter.future,
            onRetry: () {},
          ),
        ),
      ),
    );
    rubricCompleter.completeError(
      const NotFoundException(message: 'No rubric configured.'),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'No structured rubric has been configured for this assignment.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows network errors and offers retry', (tester) async {
    var retryCount = 0;
    final rubricCompleter = Completer<AssignmentRubricModel>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StructuredRubricSection(
            rubricFuture: rubricCompleter.future,
            onRetry: () => retryCount++,
          ),
        ),
      ),
    );
    rubricCompleter.completeError(
      const NetworkException(message: 'The server could not be reached.'),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load the rubric'), findsOneWidget);
    expect(
      find.textContaining('The server could not be reached.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    expect(retryCount, 1);
    expect(tester.takeException(), isNull);
  });
}

class _RubricProvider extends AcademiXProvider {
  int rubricLoadCount = 0;

  @override
  AssignmentModel? getAssignmentById(String id) =>
      id == 'assignment-1' ? _assignment : null;

  @override
  Future<AssignmentRubricModel> loadAssignmentRubric(
    String assignmentId,
  ) async {
    rubricLoadCount++;
    return _rubric();
  }
}

final _assignment = AssignmentModel(
  id: 'assignment-1',
  classId: 'class-1',
  title: 'Water cycle',
  subject: 'Science',
  courseCode: 'SCI-1',
  description: 'Explain evaporation.',
  instructions: const ['Explain evaporation.'],
  totalMarks: 10,
  deadline: DateTime.utc(2026, 12, 15),
  allowedFormats: const ['PDF', 'PNG'],
  teacherName: 'Teacher',
  createdAt: DateTime.utc(2026, 12, 1),
);

AssignmentRubricModel _rubric() => AssignmentRubricModel(
  id: 'rubric-1',
  assignmentId: 'assignment-1',
  teacherInstructions: 'Award partial credit.',
  modelAnswer: 'Water changes state.',
  updatedAt: DateTime.utc(2026, 12, 9),
  questions: const [
    AssignmentRubricQuestion(
      questionId: 'q1',
      prompt: 'Explain evaporation.',
      maxMarks: 10,
      modelAnswer: 'Liquid water becomes vapour.',
      acceptableAnswers: ['Water becomes vapour.'],
      criteria: [
        AssignmentRubricCriterion(
          description: 'Explains the process',
          marks: 7.5,
          keywords: ['water'],
          concepts: ['phase change'],
        ),
      ],
      partialCreditRules: ['Award half credit for a partial answer.'],
    ),
  ],
);
