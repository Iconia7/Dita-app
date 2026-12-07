import 'package:dita_app/data/models/timetable_model.dart';
import 'package:dita_app/utils/app_logger.dart';
import 'package:flutter/material.dart';
import 'notification.dart';

class SchedulerService {
  SchedulerService._();

  // Serializes cancel-and-reschedule passes so back-to-back refreshes never
  // wipe notifications that an overlapping call is in the middle of creating.
  static Future<void> _serialQueue = Future<void>.value();

  static Future<void> _enqueue(Future<void> Function() task) {
    final next = _serialQueue.then((_) => task(), onError: (_) => task());
    _serialQueue = next.catchError((_) {});
    return next;
  }

  static int _stableExamId(TimetableModel exam) {
    final key = 'exam_${exam.code ?? exam.title}_${exam.examDate!.toUtc().toIso8601String()}';
    var hash = 0x811c9dc5;
    for (final codeUnit in key.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  /// Replaces only class reminders, leaving exam and task reminders untouched.
  static Future<void> scheduleClassNotifications(List<TimetableModel> items) {
    return _enqueue(() async {
      await NotificationService.cancelScheduledGroup(NotificationService.classGroupKey);

      final classes = items.where((item) => item.isClass).toList();
      AppLogger.info('Scheduling ${classes.length} class reminders via NotificationService...');

      var count = 0;
      for (final item in classes) {
        final start = _parseTime(item.startTime);
        if (start != null && item.dayNumber >= 0) {
          await NotificationService.scheduleClassNotification(
            id: item.id,
            title: item.code ?? item.title,
            venue: item.venue ?? 'TBA',
            dayOfWeek: item.dayNumber + 1, // 1=Mon, 7=Sun
            startTime: start,
          );
          count++;
        }
      }

      AppLogger.success('Processed $count class reminders.');
    });
  }

  /// Replaces only exam reminders (7:00 PM night before + 1 hour before),
  /// skipping past exams and leaving class and task reminders untouched.
  static Future<void> scheduleExamNotifications(List<TimetableModel> exams) {
    return _enqueue(() async {
      await NotificationService.cancelScheduledGroup(NotificationService.examGroupKey);

      final now = DateTime.now();
      final upcoming = exams.where((e) => e.examDate != null && e.examDate!.toLocal().isAfter(now)).toList();
      AppLogger.info('Scheduling ${upcoming.length} upcoming exam reminders via NotificationService...');

      final seenIds = <int>{};
      var count = 0;
      for (final exam in upcoming) {
        final examId = _stableExamId(exam);
        if (!seenIds.add(examId)) continue;
        await NotificationService.scheduleTaskNotification(
          id: examId,
          title: 'EXAM: ${exam.code ?? exam.title}',
          deadline: exam.examDate!,
          venue: exam.venue,
          isExamOverride: true,
        );
        count++;
      }

      AppLogger.success('Processed $count upcoming exam reminders.');
    });
  }

  /// Backwards-compatible helper that updates class reminders (and exam
  /// reminders if any exams are present) without cancelling task reminders.
  static Future<void> scheduleTimetableNotifications(List<TimetableModel> items) async {
    await scheduleClassNotifications(items);
    final exams = items.where((item) => item.isExam).toList();
    if (exams.isNotEmpty) {
      await scheduleExamNotifications(exams);
    }
  }

  static TimeOfDay? _parseTime(String timeStr) {
    try {
      final parts = timeStr.split(':');
      return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    } catch (_) {
      return null;
    }
  }
}
