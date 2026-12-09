import 'package:academix/core/state/academix_provider.dart';
import 'package:academix/features/student/dashboard/student_dashboard_screen.dart';
import 'package:academix/models/assignment_model.dart';
import 'package:academix/models/class_model.dart';
import 'package:academix/models/submission_model.dart';
import 'package:academix/models/user_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _EmptyDashboardProvider extends AcademiXProvider {
  @override
  UserModel? get currentUser => const UserModel(
    id: 'student-1',
    fullName: 'Demo Student',
    email: 'student@example.test',
    password: '',
    role: UserRole.student,
    academicId: 'student-1',
    department: 'Engineering',
    semesterOrDesignation: 'First year',
  );

  @override
  List<AssignmentModel> get assignments => const [];

  @override
  List<SubmissionModel> get studentSubmissions => const [];

  @override
  List<ClassModel> getStudentClasses([String? studentId]) => const [];

  @override
  int get studentPendingCount => 0;

  @override
  int get studentSubmittedCount => 0;

  @override
  int get studentEvaluatedCount => 0;

  @override
  int get unreadNotificationCount => 0;
}

void main() {
  testWidgets('empty-class banner lays out under the app button theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ChangeNotifierProvider<AcademiXProvider>.value(
        value: _EmptyDashboardProvider(),
        child: MaterialApp(
          theme: ThemeData(
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
              ),
            ),
          ),
          home: StudentDashboardScreen(
            onNavigateToAssignments: () {},
            onNavigateToResults: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No classes joined yet'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Join'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
