import 'package:flutter/material.dart';

import '../evaluation/teacher_evaluation_screens.dart';

class TeacherGradeManagementScreen extends StatelessWidget {
  const TeacherGradeManagementScreen({super.key, required this.submissionId});

  final String submissionId;

  @override
  Widget build(BuildContext context) =>
      TeacherSubmissionReviewScreen(submissionId: submissionId);
}
