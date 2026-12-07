import 'package:dita_app/services/notification.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('computeExamReminderTimes', () {
    test('schedules both 7 PM evening-before and 1-hour-before for future exam', () {
      final now = DateTime(2026, 12, 16, 10, 0);
      final exam = DateTime(2026, 12, 18, 8, 30);

      final plan = computeExamReminderTimes(examDate: exam, now: now);

      expect(plan.nightBefore, DateTime(2026, 12, 17, 19, 0));
      expect(plan.oneHourBefore, DateTime(2026, 12, 18, 7, 30));
    });

    test('skips night-before once past 7 PM, keeps 1-hour-before', () {
      final now = DateTime(2026, 12, 17, 20, 0);
      final exam = DateTime(2026, 12, 18, 8, 30);

      final plan = computeExamReminderTimes(examDate: exam, now: now);

      expect(plan.nightBefore, isNull);
      expect(plan.oneHourBefore, DateTime(2026, 12, 18, 7, 30));
    });

    test('omits both when exam starts in under 1 hour (no refresh spam)', () {
      final now = DateTime(2026, 12, 18, 8, 0);
      final exam = DateTime(2026, 12, 18, 8, 30);

      final plan = computeExamReminderTimes(examDate: exam, now: now);

      expect(plan.nightBefore, isNull);
      expect(plan.oneHourBefore, isNull);
    });

    test('skips past exams completely', () {
      final now = DateTime(2026, 12, 18, 12, 0);
      final exam = DateTime(2026, 12, 18, 8, 30);

      final plan = computeExamReminderTimes(examDate: exam, now: now);

      expect(plan.nightBefore, isNull);
      expect(plan.oneHourBefore, isNull);
    });

    test('converts UTC examDate to local time before computing triggers', () {
      final utcExam = DateTime.utc(2026, 12, 18, 5, 30);
      final localExam = utcExam.toLocal();
      final now = localExam.subtract(const Duration(days: 3));

      final plan = computeExamReminderTimes(examDate: utcExam, now: now);
      final expectedPrev = localExam.subtract(const Duration(days: 1));

      expect(
        plan.nightBefore,
        DateTime(expectedPrev.year, expectedPrev.month, expectedPrev.day, 19, 0),
      );
      expect(plan.oneHourBefore, localExam.subtract(const Duration(hours: 1)));
    });
  });
}
