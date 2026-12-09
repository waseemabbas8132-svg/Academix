import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/state/academix_provider.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../models/submission_model.dart';

class StudentResultsTabScreen extends StatelessWidget {
  const StudentResultsTabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AcademiXProvider>();
    final submissions = provider.studentSubmissions;

    return Scaffold(
      appBar: AppBar(title: const Text('Evaluation Results')),
      body: submissions.isEmpty
          ? const EmptyStateView(
              icon: Icons.bar_chart_rounded,
              title: 'No submissions yet',
              description: 'Submitted coursework and released grades will appear here.',
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: submissions.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final submission = submissions[index];
                final assignment =
                    provider.getAssignmentById(submission.assignmentId);
                final released =
                    submission.status == SubmissionStatus.evaluated &&
                    submission.marksObtained != null;

                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(16),
                    title: Text(
                      assignment?.title ?? 'Assignment submission',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            released
                                ? 'Released grade: ${submission.marksObtained!.toStringAsFixed(2)} / ${assignment?.totalMarks ?? '-'}'
                                : 'Grade not released',
                          ),
                          const SizedBox(height: 8),
                          SemanticStatusLabel(
                            label: released
                                ? 'Published'
                                : submission.status == SubmissionStatus.returned
                                    ? 'Returned for revision'
                                    : 'Awaiting teacher review',
                            color: released
                                ? AppColors.success
                                : AppColors.warning,
                            icon: released
                                ? Icons.verified_rounded
                                : Icons.schedule_rounded,
                          ),
                        ],
                      ),
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => StudentEvaluationDetailScreen(
                          submissionId: submission.id,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class StudentEvaluationDetailScreen extends StatelessWidget {
  const StudentEvaluationDetailScreen({super.key, required this.submissionId});

  final String submissionId;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AcademiXProvider>();
    final submission = provider.getSubmissionById(submissionId);
    if (submission == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Evaluation Results')),
        body: const EmptyStateView(
          icon: Icons.bar_chart_outlined,
          title: 'Submission unavailable',
          description: 'The selected submission could not be found.',
        ),
      );
    }

    final assignment = provider.getAssignmentById(submission.assignmentId);
    final released =
        submission.status == SubmissionStatus.evaluated &&
        submission.marksObtained != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Evaluation Results')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  assignment?.title ?? 'Assignment',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text('Submitted ${formatDateTime(submission.submittedAt)}'),
                const Divider(height: 24),
                if (released) ...[
                  const Text(
                    'Official grade',
                    style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${submission.marksObtained!.toStringAsFixed(2)} / ${assignment?.totalMarks ?? '-'}',
                    style: const TextStyle(
                      color: AppColors.success,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (submission.teacherFeedback?.isNotEmpty == true) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Teacher feedback',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(submission.teacherFeedback!),
                  ],
                ] else
                  const Text(
                    'The teacher has not published a grade. AI suggestions, if any, are not visible as official results.',
                    style: TextStyle(height: 1.5),
                  ),
              ],
            ),
          ),
          if (submission.attachments.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionHeader(title: 'Submitted files'),
            ...submission.attachments.map(
              (file) => ListTile(
                leading: const Icon(Icons.attach_file_rounded),
                title: Text(file.filename),
                subtitle: Text('${(file.sizeBytes / 1024).ceil()} KB'),
              ),
            ),
          ],
          if (submission.submissionText?.isNotEmpty == true) ...[
            const SizedBox(height: 16),
            const SectionHeader(title: 'Submission text'),
            const SizedBox(height: 8),
            SelectableText(submission.submissionText!),
          ],
        ],
      ),
    );
  }
}
