import 'package:flutter/material.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../models/assignment_rubric_model.dart';

class StructuredRubricSection extends StatelessWidget {
  const StructuredRubricSection({
    super.key,
    required this.rubricFuture,
    required this.onRetry,
  });

  final Future<AssignmentRubricModel> rubricFuture;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Structured evaluation rubric',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          FutureBuilder<AssignmentRubricModel>(
            future: rubricFuture,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _RubricLoadError(
                  error: snapshot.error!,
                  onRetry: onRetry,
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const Row(
                  children: [
                    SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Text('Loading structured rubric...'),
                  ],
                );
              }
              final rubric = snapshot.data;
              if (rubric == null) {
                return _RubricLoadError(
                  error: StateError('The rubric response was empty.'),
                  onRetry: onRetry,
                );
              }
              return _RubricContent(rubric: rubric);
            },
          ),
        ],
      ),
    );
  }
}

class _RubricLoadError extends StatelessWidget {
  const _RubricLoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final message = switch (error) {
      NotFoundException() =>
        'No structured rubric has been configured for this assignment.',
      ApiException(:final message) => 'Could not load the rubric: $message',
      _ => 'Could not read the structured rubric. Please try again.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      ],
    );
  }
}

class _RubricContent extends StatelessWidget {
  const _RubricContent({required this.rubric});

  final AssignmentRubricModel rubric;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _textSection(
          'Teacher instructions',
          rubric.teacherInstructions,
          emptyText: 'No additional teacher instructions.',
        ),
        if (_hasText(rubric.modelAnswer))
          _textSection('Assignment model answer', rubric.modelAnswer),
        ...rubric.questions.indexed.map(
          (entry) => _QuestionRubric(number: entry.$1 + 1, question: entry.$2),
        ),
      ],
    );
  }
}

class _QuestionRubric extends StatelessWidget {
  const _QuestionRubric({required this.number, required this.question});

  final int number;
  final AssignmentRubricQuestion question;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Question $number · ${_formatMarks(question.maxMarks)} marks',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(question.prompt),
          if (_hasText(question.modelAnswer))
            _textSection('Model answer', question.modelAnswer),
          if (question.acceptableAnswers.isNotEmpty)
            _listSection('Acceptable answers', question.acceptableAnswers),
          if (question.criteria.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Marking criteria',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            ...question.criteria.map(
              (criterion) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Text(criterion.description)),
                        const SizedBox(width: 8),
                        Text('${_formatMarks(criterion.marks)} marks'),
                      ],
                    ),
                    if (criterion.keywords.isNotEmpty)
                      _listSection('Keywords', criterion.keywords),
                    if (criterion.concepts.isNotEmpty)
                      _listSection('Concepts', criterion.concepts),
                  ],
                ),
              ),
            ),
          ],
          if (question.partialCreditRules.isNotEmpty)
            _listSection('Partial-credit rules', question.partialCreditRules),
        ],
      ),
    );
  }
}

Widget _textSection(String label, String? value, {String? emptyText}) {
  final text = _hasText(value) ? value!.trim() : emptyText;
  if (text == null) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(text),
      ],
    ),
  );
}

Widget _listSection(String label, List<String> values) => Padding(
  padding: const EdgeInsets.only(top: 8),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 3),
      ...values.map(
        (value) => Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text('• $value'),
        ),
      ),
    ],
  ),
);

bool _hasText(String? value) => value != null && value.trim().isNotEmpty;

String _formatMarks(num marks) =>
    marks % 1 == 0 ? marks.toInt().toString() : marks.toString();
