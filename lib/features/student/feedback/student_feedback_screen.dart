import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/state/academix_provider.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../models/submission_model.dart';

class StudentFeedbackScreen extends StatelessWidget {
  const StudentFeedbackScreen({super.key, required this.submissionId});

  final String submissionId;

  @override
  Widget build(BuildContext context) {
    final submission =
        context.watch<AcademiXProvider>().getSubmissionById(submissionId);
    if (submission == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Feedback')),
        body: const EmptyStateView(
          icon: Icons.rate_review_outlined,
          title: 'Submission not found',
          description: 'Feedback for this submission could not be loaded.',
        ),
      );
    }

    final isReleased =
        submission.status == SubmissionStatus.evaluated &&
        submission.marksObtained != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Teacher Feedback')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader(title: 'Official teacher feedback'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: isReleased && submission.teacherFeedback?.isNotEmpty == true
                ? Text(
                    submission.teacherFeedback!,
                    style: const TextStyle(height: 1.55),
                  )
                : const Text(
                    'Feedback is not available until the teacher publishes the official grade.',
                    style: TextStyle(
                      color: AppColors.secondaryText,
                      height: 1.5,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
