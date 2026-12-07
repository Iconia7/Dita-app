import 'package:dita_app/data/models/timetable_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TimetableModel exam end time & formatting', () {
    test('formats explicit same-period AM and PM end times compactly', () {
      final morning = TimetableModel.fromJson({
        'id': 1,
        'course_code': 'NUR422',
        'title': 'NUR 422 CHN 3',
        'date': DateTime(2026, 12, 18, 8, 30).toIso8601String(),
        'end_time': '11:30:00',
        'venue': 'ATHI RIVER - DMMLC',
      });
      expect(morning.startTime, '08:30');
      expect(morning.endTime, '11:30');
      expect(morning.formattedExamTimeRange, '8:30 – 11:30 AM');

      final afternoon = TimetableModel.fromJson({
        'id': 2,
        'course_code': 'NUR228',
        'title': 'NUR 228 MIDWIFERY 2',
        'date': DateTime(2026, 12, 18, 13, 30).toIso8601String(),
        'end_time': '16:30:00',
        'venue': 'ATHI RIVER - DMMLC',
      });
      expect(afternoon.formattedExamTimeRange, '1:30 – 4:30 PM');
    });

    test('includes both AM and PM when exam crosses noon', () {
      final noonCross = TimetableModel.fromJson({
        'id': 3,
        'course_code': 'ACS401',
        'title': 'ACS401',
        'date': DateTime(2026, 12, 18, 11, 0).toIso8601String(),
        'end_time': '13:00',
        'venue': 'MAIN - LT1',
      });
      expect(noonCross.formattedExamTimeRange, '11:00 AM – 1:00 PM');
    });

    test('derives end time from duration_hours when end_time is null', () {
      final fromDuration = TimetableModel.fromJson({
        'id': 4,
        'course_code': 'BIL112',
        'title': 'BIL112',
        'date': DateTime(2026, 12, 18, 13, 30).toIso8601String(),
        'end_time': null,
        'duration_hours': '2.50',
        'venue': 'MAIN - LT2',
      });
      expect(fromDuration.endTime, '16:00');
      expect(fromDuration.formattedExamTimeRange, '1:30 – 4:00 PM');
    });

    test('leaves end time empty when both end_time and duration_hours are missing', () {
      final noEnd = TimetableModel.fromJson({
        'id': 5,
        'course_code': 'INS212',
        'title': 'INS212',
        'date': DateTime(2026, 12, 18, 14, 0).toIso8601String(),
        'end_time': null,
        'venue': 'BCC1',
      });
      expect(noEnd.endTime, '');
      expect(noEnd.resolvedExamEnd, isNull);
      expect(noEnd.formattedExamTimeRange, '2:00 PM');
    });

    test('ignores stale pre-fix default 10:00 end time on afternoon cached exam', () {
      final stale = TimetableModel(
        id: 6,
        type: 'exam',
        title: 'NUR228',
        code: 'NUR228',
        dayOfWeek: 'Friday',
        startTime: '08:00',
        endTime: '10:00',
        examDate: DateTime(2026, 12, 18, 13, 30),
      );
      expect(stale.resolvedExamEnd, isNull);
      expect(stale.formattedExamTimeRange, '1:30 PM');
    });

    test('keeps 10:00 default end time for class entries without examDate', () {
      final cls = TimetableModel.fromJson({
        'id': 7,
        'type': 'class',
        'title': 'Class: ACS401',
        'day_of_week': 'Monday',
        'start_time': '08:00',
      });
      expect(cls.endTime, '10:00');
    });
  });
}
