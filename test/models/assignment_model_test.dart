import 'package:academix/models/assignment_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses decimal-string assignment marks from the API', () {
    final assignment = AssignmentModel.fromApiJson(
      _assignmentJson('10.00'),
      className: 'Science',
      subject: 'Science',
      courseCode: 'SCI-1',
      teacherName: 'Demo Teacher',
      enrolledStudentCount: 1,
    );

    expect(assignment.totalMarks, 10);
  });

  test('preserves fractional assignment marks from the API', () {
    final assignment = AssignmentModel.fromApiJson(
      _assignmentJson('7.25'),
      className: 'Science',
      subject: 'Science',
      courseCode: 'SCI-1',
      teacherName: 'Demo Teacher',
      enrolledStudentCount: 1,
    );

    expect(assignment.totalMarks, 7.25);
  });
}

Map<String, dynamic> _assignmentJson(Object totalMarks) => {
  'id': 'assignment-1',
  'class_id': 'class-1',
  'title': 'Water cycle',
  'instructions': 'Describe evaporation.',
  'total_marks': totalMarks,
  'due_date': '2026-12-13T12:00:00Z',
  'created_at': '2026-12-06T12:00:00Z',
  'graded_count': 0,
  'is_published': true,
  'is_archived': false,
};
