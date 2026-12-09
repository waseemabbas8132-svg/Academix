import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/state/academix_provider.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../models/ai_evaluation_model.dart';
import '../../../models/submission_model.dart';

class TeacherSubmissionReviewScreen extends StatefulWidget {
  const TeacherSubmissionReviewScreen({super.key, required this.submissionId});

  final String submissionId;

  @override
  State<TeacherSubmissionReviewScreen> createState() =>
      _TeacherSubmissionReviewScreenState();
}

class _TeacherSubmissionReviewScreenState
    extends State<TeacherSubmissionReviewScreen> {
  final _feedbackController = TextEditingController();
  final Map<String, TextEditingController> _markControllers = {};
  String? _loadedEvaluationId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    _feedbackController.dispose();
    for (final controller in _markControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _refresh() async {
    await context
        .read<AcademiXProvider>()
        .loadEvaluationForSubmission(widget.submissionId);
  }

  void _initializeReview(AIEvaluationModel evaluation) {
    if (_loadedEvaluationId == evaluation.id) return;
    for (final controller in _markControllers.values) {
      controller.dispose();
    }
    _markControllers.clear();
    for (final question in evaluation.questions) {
      _markControllers[question.questionId] = TextEditingController(
        text: (question.teacherMarks ?? question.suggestedMarks)?.toString() ??
            '',
      );
    }
    _feedbackController.text = evaluation.teacherFeedback ?? '';
    _loadedEvaluationId = evaluation.id;
  }

  Future<void> _requestEvaluation(AcademiXProvider provider) async {
    await provider.requestEvaluation(widget.submissionId);
    if (mounted && provider.lastError == null) {
      _showMessage(provider.lastSuccess ?? 'Evaluation requested.');
    }
  }

  Future<void> _retryEvaluation(
    AcademiXProvider provider,
    String jobId,
  ) async {
    await provider.retryEvaluation(widget.submissionId, jobId);
    if (mounted && provider.lastError == null) {
      _showMessage(provider.lastSuccess ?? 'Evaluation retry requested.');
    }
  }

  Future<void> _approve(
    AcademiXProvider provider,
    AIEvaluationModel evaluation,
  ) async {
    final marks = <String, double>{};
    for (final question in evaluation.questions) {
      final value = double.tryParse(
        _markControllers[question.questionId]?.text.trim() ?? '',
      );
      if (value == null || value < 0 || value > question.maximumMarks) {
        _showMessage(
          'Enter a valid mark from 0 to ${question.maximumMarks} for ${question.questionId}.',
        );
        return;
      }
      marks[question.questionId] = value;
    }
    if (marks.length != evaluation.questions.length) {
      _showMessage('Every question needs a mark before approval.');
      return;
    }
    final total = marks.values.fold<double>(0, (sum, value) => sum + value);
    if (_feedbackController.text.trim().isEmpty) {
      _showMessage('Enter teacher feedback before approving.');
      return;
    }

    await provider.approveGrade(
      submissionId: widget.submissionId,
      finalMarks: total,
      finalComment: _feedbackController.text.trim(),
      questionMarks: marks,
    );
    if (mounted && provider.lastError == null) {
      _showMessage(provider.lastSuccess ?? 'Teacher approval saved.');
    }
  }

  Future<void> _publish(AcademiXProvider provider) async {
    final confirmed = await showAcademiXConfirmDialog(
      context: context,
      title: 'Publish official grade',
      message:
          'The approved marks and teacher feedback will become visible to the student. Continue?',
      confirmLabel: 'Publish grade',
    );
    if (!confirmed || !mounted) return;
    await provider.publishGrade(widget.submissionId);
    if (mounted && provider.lastError == null) {
      _showMessage(provider.lastSuccess ?? 'Official grade published.');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AcademiXProvider>();
    final submission = provider.getSubmissionById(widget.submissionId);
    if (submission == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Submission Review')),
        body: const EmptyStateView(
          icon: Icons.error_outline_rounded,
          title: 'Submission unavailable',
          description: 'The requested submission could not be loaded.',
        ),
      );
    }
    final assignment = provider.getAssignmentById(submission.assignmentId);
    final job = provider.evaluationForSubmission(submission.id);
    final evaluation = job?.evaluation;
    if (evaluation != null) _initializeReview(evaluation);
    final released = submission.status == SubmissionStatus.evaluated;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Submission Review'),
        actions: [
          IconButton(
            tooltip: 'Refresh evaluation',
            onPressed: provider.isLoading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ReviewCard(
            title: submission.studentName,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(assignment?.title ?? 'Assignment'),
                const SizedBox(height: 8),
                Text('Files: ${submission.fileName}'),
                Text('Submitted: ${formatDateTime(submission.submittedAt)}'),
                if (released && submission.marksObtained != null) ...[
                  const Divider(height: 24),
                  Text(
                    'Published grade: ${submission.marksObtained!.toStringAsFixed(2)} / ${assignment?.totalMarks ?? '-'}',
                    style: const TextStyle(
                      color: AppColors.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (submission.submissionText?.isNotEmpty == true) ...[
            const SizedBox(height: 16),
            _ReviewCard(
              title: 'Submission text',
              child: SelectableText(submission.submissionText!),
            ),
          ],
          const SizedBox(height: 16),
          if (evaluation == null)
            _ReviewCard(
              title: 'AI evaluation',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    job == null
                        ? 'No evaluation has been requested.'
                        : 'Status: ${job.status}${job.errorSummary == null ? '' : '\n${job.errorSummary}'}',
                  ),
                  const SizedBox(height: 12),
                  if (job?.status == 'failed')
                    FilledButton.icon(
                      onPressed: provider.isLoading
                          ? null
                          : () => _retryEvaluation(provider, job!.id),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry evaluation'),
                    )
                  else if (job == null)
                    FilledButton.icon(
                      onPressed: provider.isLoading
                          ? null
                          : () => _requestEvaluation(provider),
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('Request AI evaluation'),
                    )
                  else if (provider.isLoading)
                    const LinearProgressIndicator(),
                  if (provider.lastError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      provider.lastError!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ],
                ],
              ),
            )
          else ...[
            _ReviewCard(
              title: 'Extracted answer text',
              child: job!.extractedAnswers.isEmpty
                  ? const Text('No extracted answer text was returned.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: job.extractedAnswers
                          .map(
                            (answer) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Segment ${answer.segmentNumber}${answer.pageNumber == null ? '' : ' · Page ${answer.pageNumber}'}${answer.needsReview ? ' · Review requested' : ''}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SelectableText(answer.text),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
            const SizedBox(height: 16),
            _ReviewCard(
              title: 'Provisional AI evaluation',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (evaluation.modelName.toLowerCase().contains('simulated'))
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Simulated AI Evaluation — Demo-generated feedback. '
                        'Real AI inference is disabled in demo mode.',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  Text('Model: ${evaluation.modelName} (${evaluation.modelVersion})'),
                  const SizedBox(height: 4),
                  Text(
                    'Suggested total: ${evaluation.suggestedTotal?.toStringAsFixed(2) ?? 'Not scored'} / ${evaluation.maximumMarks}',
                  ),
                  const SizedBox(height: 4),
                  Text('AI confidence: ${(evaluation.confidence * 100).toStringAsFixed(1)}%'),
                  if (evaluation.feedback.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(evaluation.feedback),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            _ReviewCard(
              title: 'Question review and marks',
              child: Column(
                children: [
                  for (final question in evaluation.questions) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${question.questionId} · max ${question.maximumMarks}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (question.explanation.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(question.explanation),
                      ),
                    ],
                    if (question.feedback.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Feedback: ${question.feedback}'),
                      ),
                    ],
                    const SizedBox(height: 8),
                    TextField(
                      controller: _markControllers[question.questionId],
                      enabled: !released && evaluation.reviewStatus == 'pending',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Final marks for ${question.questionId}',
                        helperText:
                            'AI suggestion: ${question.suggestedMarks?.toStringAsFixed(2) ?? 'Not scored'} / ${question.maximumMarks}',
                      ),
                    ),
                    const Divider(height: 24),
                  ],
                  TextField(
                    controller: _feedbackController,
                    enabled: !released && evaluation.reviewStatus == 'pending',
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Teacher feedback (required)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (evaluation.reviewStatus == 'pending' && !released)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: provider.isLoading
                            ? null
                            : () => _approve(provider, evaluation),
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Approve marks for publication'),
                      ),
                    ),
                  if (evaluation.reviewStatus == 'approved' && !released)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed:
                            provider.isLoading ? null : () => _publish(provider),
                        icon: const Icon(Icons.publish_rounded),
                        label: const Text('Publish official grade'),
                      ),
                    ),
                  if (released)
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'This grade has already been published.',
                        style: TextStyle(color: AppColors.success),
                      ),
                    ),
                  if (provider.lastError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      provider.lastError!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}
