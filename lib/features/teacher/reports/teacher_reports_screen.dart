import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/state/academix_provider.dart';
import '../../../core/utils/file_download.dart';
import '../../../core/widgets/charts.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../models/submission_model.dart';

class TeacherReportsScreen extends StatelessWidget {
  const TeacherReportsScreen({super.key});

  Future<void> _export(BuildContext context) async {
    final provider = context.read<AcademiXProvider>();
    final bytes = await provider.exportReleasedGrades();
    if (!context.mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.lastError ?? 'Grade export failed.'),
        ),
      );
      return;
    }
    downloadBytes(
      bytes,
      filename: 'academix_released_grades.xlsx',
      contentType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Released grades downloaded.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AcademiXProvider>();
    final assignments = provider.assignments;
    final submissions = provider.submissions;
    final released = submissions
        .where(
          (submission) =>
              submission.status == SubmissionStatus.evaluated &&
              submission.marksObtained != null,
        )
        .toList();

    final averagePercentage = released.isEmpty
        ? null
        : released
                  .map((submission) {
                    final maxMarks =
                        provider
                            .getAssignmentById(submission.assignmentId)
                            ?.totalMarks ??
                        0;
                    return maxMarks == 0
                        ? null
                        : (submission.marksObtained! / maxMarks) * 100;
                  })
                  .whereType<double>()
                  .fold<double>(0, (sum, value) => sum + value) /
              released
                  .where((submission) {
                    final maxMarks =
                        provider
                            .getAssignmentById(submission.assignmentId)
                            ?.totalMarks ??
                        0;
                    return maxMarks > 0;
                  })
                  .length;

    final chartItems = assignments.map((assignment) {
      final grades = provider
          .getSubmissionsForAssignment(assignment.id)
          .where(
            (submission) =>
                submission.status == SubmissionStatus.evaluated &&
                submission.marksObtained != null,
          )
          .toList();
      final average = grades.isEmpty || assignment.totalMarks == 0
          ? 0.0
          : grades
                    .map((submission) => submission.marksObtained!)
                    .fold<double>(0, (sum, marks) => sum + marks) /
                grades.length /
                assignment.totalMarks *
                100;
      return SimpleBarSeriesItem(
        label: assignment.title,
        value: average,
        color: AppColors.primaryBlue,
      );
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Student Performance & Reports'),
        actions: [
          IconButton(
            tooltip: 'Export released grades to Excel',
            onPressed: provider.isLoading ? null : () => _export(context),
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.48,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              KpiCard(
                label: 'Released Grade Average',
                value: averagePercentage == null
                    ? '—'
                    : '${averagePercentage.toStringAsFixed(1)}%',
                icon: Icons.trending_up_rounded,
                accentColor: AppColors.success,
              ),
              KpiCard(
                label: 'Released Grades',
                value: '${released.length}',
                icon: Icons.verified_outlined,
                accentColor: AppColors.primaryBlue,
              ),
              KpiCard(
                label: 'Awaiting Review',
                value: '${provider.teacherPendingReviewCount}',
                icon: Icons.rate_review_outlined,
                accentColor: AppColors.warning,
              ),
              KpiCard(
                label: 'Total Submissions',
                value: '${submissions.length}',
                icon: Icons.folder_copy_outlined,
                accentColor: AppColors.darkBlue,
              ),
            ],
          ),
          const SizedBox(height: 20),
          const SectionHeader(title: 'Assignment average of released grades (%)'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: AcademiXBarChart(items: chartItems, maxY: 100),
          ),
          const SizedBox(height: 20),
          const SectionHeader(title: 'Student results'),
          const SizedBox(height: 8),
          Material(
            color: AppColors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.border),
            ),
            child: released.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No official grades have been published. AI suggestions are not included.',
                    ),
                  )
                : Column(
                    children: released.map((submission) {
                      final assignment = provider.getAssignmentById(
                        submission.assignmentId,
                      );
                      return ListTile(
                        title: Text(
                          '${submission.studentName} (${submission.studentRollNo})',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(assignment?.title ?? 'Assignment'),
                        trailing: Text(
                          '${submission.marksObtained!.toStringAsFixed(2)}/${assignment?.totalMarks ?? '-'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryBlue,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}
