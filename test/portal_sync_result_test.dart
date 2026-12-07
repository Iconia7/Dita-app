import 'package:dita_app/data/models/portal_sync_result.dart';
import 'package:dita_app/data/models/timetable_model.dart';
import 'package:dita_app/data/repositories/timetable_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PortalSyncResult.fromJson', () {
    test('parses classes, codes, and exams with stable positive IDs', () {
      final json = {
        'count': 1,
        'codes_found': ['ACS442A', 'INS212A'],
        'classes': [
          {
            'code': 'ACS-442 A',
            'unit': 'ACS-442',
            'section': 'A-ATH',
            'title': 'Class: ACS-442 A',
            'day_of_week': 'Tuesday',
            'start_time': '10:00',
            'end_time': '13:00',
            'venue': 'COMPLAB3',
            'lecturer': 'Lincoln Kithandi',
          },
          {
            'code': 'ACS-442 A',
            'unit': 'ACS-442',
            'section': 'A-ATH',
            'title': 'Class: ACS-442 A',
            'day_of_week': 'Tuesday',
            'start_time': '14:00',
            'end_time': '16:00',
            'venue': 'LAB1',
            'lecturer': 'Lincoln Kithandi',
          },
        ],
        'exams': [
          {
            'id': 42,
            'course_code': 'ACS442A',
            'title': 'ACS442A',
            'date': '2026-12-18T08:30:00+03:00',
            'end_time': '11:30:00',
            'venue': 'ATHI RIVER - LT1',
            'duration_hours': '3.00',
          },
        ],
      };

      final first = PortalSyncResult.fromJson(json);
      final second = PortalSyncResult.fromJson(json);

      expect(first.codesFound, ['ACS442A', 'INS212A']);
      expect(first.examCount, 1);
      expect(first.classes.length, 2);
      expect(first.classes[0].isClass, isTrue);
      expect(first.classes[0].code, 'ACS-442 A');
      expect(first.classes[0].dayOfWeek, 'Tuesday');
      expect(first.classes[0].startTime, '10:00');
      expect(first.classes[0].endTime, '13:00');
      expect(first.classes[0].venue, 'COMPLAB3');
      expect(first.classes[0].lecturer, 'Lincoln Kithandi');

      // Stable positive IDs that don't collide across same-day sessions
      expect(first.classes[0].id, greaterThan(0));
      expect(first.classes[0].id, equals(second.classes[0].id));
      expect(first.classes[0].id, isNot(equals(first.classes[1].id)));

      expect(first.exams.length, 1);
      expect(first.exams[0].isExam, isTrue);
      expect(first.exams[0].code, 'ACS442A');
      expect(first.exams[0].venue, 'ATHI RIVER - LT1');
      expect(first.exams[0].examDate, isNotNull);
    });

    test('handles empty or legacy response without classes key', () {
      final result = PortalSyncResult.fromJson({
        'count': 0,
        'codes_found': ['NUR422'],
        'exams': [],
      });

      expect(result.codesFound, ['NUR422']);
      expect(result.classes, isEmpty);
      expect(result.exams, isEmpty);
      expect(result.examCount, 0);
    });
  });

  group('normalizeExamCode & matchesExamCode', () {
    TimetableModel makeExam(String? code, [String? title]) => TimetableModel(
          id: 1,
          type: 'exam',
          title: title ?? code ?? 'Untitled',
          code: code,
          dayOfWeek: 'Friday',
          startTime: '08:30',
          endTime: '11:30',
        );

    test('strips hyphens, spaces, and punctuation', () {
      expect(normalizeExamCode('ACS-442 A'), 'ACS442A');
      expect(normalizeExamCode(' nur-229r a '), 'NUR229RA');
    });

    test('matches nursing portal section/track suffixes without cross-matching siblings', () {
      expect(matchesExamCode(makeExam('NUR229'), 'NUR229RA'), isTrue);
      expect(matchesExamCode(makeExam('NUR229'), 'NUR-229R A'), isTrue);
      expect(matchesExamCode(makeExam('NUR320R'), 'NUR320RA'), isTrue);
      expect(matchesExamCode(makeExam('NUR320R'), 'NUR320A'), isTrue);
      expect(matchesExamCode(makeExam('NUR422'), 'NUR422A'), isTrue);
      expect(matchesExamCode(makeExam('NUP225U'), 'NUP225UA'), isTrue);
      expect(matchesExamCode(makeExam('NUP225U'), 'NUP225A'), isTrue);
      expect(matchesExamCode(makeExam('NUP320'), 'NUP320UA'), isTrue);
      expect(matchesExamCode(makeExam('NUR320R'), 'NUR 320'), isTrue);

      // Must NOT cross-match sibling sections, different prefixes, or null codes
      expect(matchesExamCode(makeExam('ACS401A'), 'ACS401B'), isFalse);
      expect(matchesExamCode(makeExam('NUP225U'), 'NUR225A'), isFalse);
      expect(matchesExamCode(makeExam(null, 'Other'), 'ACS401A'), isFalse);
    });
  });
}
