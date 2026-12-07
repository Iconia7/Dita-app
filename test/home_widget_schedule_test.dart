import 'dart:convert';
import 'package:dita_app/data/models/timetable_model.dart';
import 'package:dita_app/services/home_widget_service.dart';
import 'package:dita_app/widgets/home_screen_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

TimetableModel _makeExam({
  required int id,
  required String code,
  required String title,
  required DateTime start,
  String endTime = '11:30',
  String? venue = 'DAC 201',
}) {
  final hh = start.hour.toString().padLeft(2, '0');
  final mm = start.minute.toString().padLeft(2, '0');
  return TimetableModel(
    id: id,
    type: 'exam',
    title: title,
    code: code,
    venue: venue,
    dayOfWeek: 'Monday',
    startTime: '$hh:$mm',
    endTime: endTime,
    examDate: start,
  );
}

TimetableModel _makeClass({
  required int id,
  required String code,
  required String day,
  required String startTime,
  required String endTime,
  String? venue = 'ICT LAB 3',
}) {
  return TimetableModel(
    id: id,
    type: 'class',
    title: 'Class: $code',
    code: code,
    venue: venue,
    dayOfWeek: day,
    startTime: startTime,
    endTime: endTime,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('resolveWidgetSchedule exam advancement', () {
    final morning = _makeExam(
      id: 1,
      code: 'ACS401A',
      title: 'Software Engineering',
      start: DateTime(2026, 12, 10, 8, 30),
      endTime: '11:30',
    );
    final afternoon = _makeExam(
      id: 2,
      code: 'ACS413A',
      title: 'Computer Security',
      start: DateTime(2026, 12, 10, 13, 30),
      endTime: '16:30',
    );
    final nextDay = _makeExam(
      id: 3,
      code: 'NUR229',
      title: 'Medical Surgical Nursing',
      start: DateTime(2026, 12, 14, 11, 0),
      endTime: '13:00',
    );

    test('picks morning exam before and during morning slot', () {
      final before = resolveWidgetSchedule(
        const [],
        [afternoon, morning, nextDay],
        now: DateTime(2026, 12, 10, 7, 15),
      );
      expect(before.isExamSeason, isTrue);
      expect(before.relevantExam?.code, 'ACS401A');
      expect(before.relevantExam?.isExamInSessionAt(DateTime(2026, 12, 10, 7, 15)), isFalse);

      final during = resolveWidgetSchedule(
        const [],
        [afternoon, morning, nextDay],
        now: DateTime(2026, 12, 10, 9, 45),
      );
      expect(during.relevantExam?.code, 'ACS401A');
      expect(during.relevantExam?.isExamInSessionAt(DateTime(2026, 12, 10, 9, 45)), isTrue);
    });

    test('advances from finished morning exam to afternoon exam on the same day', () {
      final midday = resolveWidgetSchedule(
        const [],
        [morning, afternoon, nextDay],
        now: DateTime(2026, 12, 10, 12, 0),
      );
      expect(midday.isExamSeason, isTrue);
      expect(midday.relevantExam?.code, 'ACS413A');
    });

    test('advances to next day exam once all exams today are finished', () {
      final evening = resolveWidgetSchedule(
        const [],
        [morning, afternoon, nextDay],
        now: DateTime(2026, 12, 10, 17, 0),
      );
      expect(evening.isExamSeason, isTrue);
      expect(evening.relevantExam?.code, 'NUR229');
    });

    test('shows last finished exam on the final day of the exam season', () {
      final finalEvening = resolveWidgetSchedule(
        const [],
        [morning, afternoon],
        now: DateTime(2026, 12, 10, 17, 0),
      );
      expect(finalEvening.isExamSeason, isTrue);
      expect(finalEvening.relevantExam?.code, 'ACS413A');
      expect(
        finalEvening.relevantExam?.isExamPastAt(DateTime(2026, 12, 10, 17, 0)),
        isTrue,
      );
    });
  });

  group('resolveWidgetSchedule cross-semester clustering & classes', () {
    final oldSemester = _makeExam(
      id: 10,
      code: 'ACS301A',
      title: 'Old Semester Exam',
      start: DateTime(2026, 4, 15, 8, 30),
      endTime: '11:30',
    );
    final decStart = _makeExam(
      id: 11,
      code: 'ACS401A',
      title: 'December Start Exam',
      start: DateTime(2026, 12, 10, 8, 30),
      endTime: '11:30',
    );
    final decEnd = _makeExam(
      id: 12,
      code: 'ACS413A',
      title: 'December End Exam',
      start: DateTime(2026, 12, 18, 13, 30),
      endTime: '16:30',
    );

    final classes = [
      _makeClass(id: 101, code: 'ACS402', day: 'Monday', startTime: '14:00', endTime: '16:00'),
      _makeClass(id: 102, code: 'ACS401', day: 'Monday', startTime: '08:00', endTime: '10:00'),
      _makeClass(id: 103, code: 'ACS403', day: 'Tuesday', startTime: '10:00', endTime: '12:00'),
      // Exam-typed item accidentally present in timetable list should be ignored
      decStart,
    ];

    test('does not lock into exam season between two semesters separated by >30 days', () {
      // 2026-11-02 is a Monday
      final snapshot = resolveWidgetSchedule(
        classes,
        [oldSemester, decStart, decEnd],
        now: DateTime(2026, 11, 2, 9, 0),
      );
      expect(snapshot.isExamSeason, isFalse);
      expect(snapshot.relevantExam, isNull);
      expect(snapshot.todayClasses.map((c) => c.code).toList(), ['ACS401', 'ACS402']);
    });

    test('stays in exam season on a study gap day inside the active exam cluster', () {
      final snapshot = resolveWidgetSchedule(
        classes,
        [oldSemester, decStart, decEnd],
        now: DateTime(2026, 12, 14, 10, 0),
      );
      expect(snapshot.isExamSeason, isTrue);
      expect(snapshot.relevantExam?.code, 'ACS413A');
    });

    test('exits exam season the day after the last exam in the cluster', () {
      final snapshot = resolveWidgetSchedule(
        classes,
        [oldSemester, decStart, decEnd],
        now: DateTime(2026, 12, 19, 9, 0),
      );
      expect(snapshot.isExamSeason, isFalse);
      expect(snapshot.relevantExam, isNull);
    });
  });

  group('TimetableModel.isExamPastAt edge cases', () {
    test('ignores stale pre-fix 10:00 end time on an afternoon exam', () {
      final afternoonStale = _makeExam(
        id: 20,
        code: 'NUR320R',
        title: 'Community Health',
        start: DateTime(2026, 12, 10, 14, 0),
        endTime: '10:00',
      );
      expect(afternoonStale.isExamPastAt(DateTime(2026, 12, 10, 10, 30)), isFalse);
      expect(afternoonStale.isExamPastAt(DateTime(2026, 12, 10, 15, 0)), isFalse);
      expect(afternoonStale.isExamPastAt(DateTime(2026, 12, 10, 16, 5)), isTrue);
    });

    test('uses 2-hour fallback window when endTime is empty', () {
      final noEnd = _makeExam(
        id: 21,
        code: 'NUR229',
        title: 'Nursing Foundations',
        start: DateTime(2026, 12, 10, 8, 30),
        endTime: '',
      );
      expect(noEnd.isExamPastAt(DateTime(2026, 12, 10, 9, 45)), isFalse);
      expect(noEnd.isExamPastAt(DateTime(2026, 12, 10, 10, 35)), isTrue);
    });
  });

  group('HomeWidgetUI overflow & display smoke tests', () {
    testWidgets('renders long venue, noon-crossing range, and future exam date without overflow', (tester) async {
      final exam = _makeExam(
        id: 30,
        code: 'NUR229RA',
        title: 'Advanced Medical Surgical Nursing and Clinical Practicum II',
        start: DateTime(2026, 12, 18, 11, 0),
        endTime: '13:00',
        venue: 'ATHI RIVER - DMMLC NURSING SKILLS LAB ROOM 204',
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: HomeWidgetUI(
              upcomingClasses: const [],
              todayExams: [exam],
              isExamSeason: true,
              dateStr: 'Mon, 14 Dec',
              now: DateTime(2026, 12, 14, 9, 0),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('UPCOMING EXAM'), findsOneWidget);
      expect(find.text('FRI, 18 DEC'), findsOneWidget);
      expect(find.text('11:00 AM – 1:00 PM'), findsOneWidget);
      expect(find.text('Study hard — next exam in 4 days.'), findsOneWidget);
    });

    testWidgets('renders in-session class with long venue without overflow', (tester) async {
      final cls = _makeClass(
        id: 31,
        code: 'ACS401A',
        day: 'Monday',
        startTime: '08:00',
        endTime: '11:00',
        venue: 'ATHI RIVER - SCIENCE COMPLEX ICT LAB 4',
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: HomeWidgetUI(
              upcomingClasses: [cls],
              todayExams: const [],
              isExamSeason: false,
              dateStr: 'Mon, 2 Nov',
              now: DateTime(2026, 11, 2, 8, 0),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('IN SESSION'), findsOneWidget);
    });
  });

  group('encodeWidgetPayload', () {
    test('serializes classes with ISO dayNum and minutes, excluding exam rows', () {
      final raw = encodeWidgetPayload(
        [
          _makeClass(id: 1, code: 'ACS401A', day: 'Monday', startTime: '08:30', endTime: '11:30', venue: '  ICT LAB 3  '),
          _makeClass(id: 2, code: 'ACS402A', day: 'SUN', startTime: '14:00', endTime: '12:00', venue: ''),
          _makeExam(id: 3, code: 'NUR229', title: 'Nursing', start: DateTime(2026, 12, 10, 8, 30)),
        ],
        const [],
        now: DateTime.utc(2026, 12, 8, 9, 0),
      );

      final decoded = json.decode(raw) as Map<String, dynamic>;
      expect(decoded['v'], 1);
      expect(decoded['updatedAtMs'], DateTime.utc(2026, 12, 8, 9, 0).millisecondsSinceEpoch);

      final classes = decoded['classes'] as List<dynamic>;
      expect(classes.length, 2);
      expect(classes[0]['dayNum'], 1);
      expect(classes[0]['startMin'], 510);
      expect(classes[0]['endMin'], 690);
      expect(classes[0]['venue'], 'ICT LAB 3');
      expect(classes[1]['dayNum'], 7);
      expect(classes[1]['startMin'], 840);
      expect(classes[1]['endMin'], 960); // fallback +120m when end <= start
      expect(classes[1]['venue'], 'TBA');
    });

    test('serializes exams sorted with UTC epoch ms and drops invalid/stale end times', () {
      final afternoonStale = _makeExam(
        id: 10,
        code: 'NUR320R',
        title: 'Community Health',
        start: DateTime(2026, 12, 14, 14, 0),
        endTime: '10:00',
      );
      final morningValid = _makeExam(
        id: 11,
        code: 'ACS401A',
        title: 'Software Engineering',
        start: DateTime(2026, 12, 10, 8, 30),
        endTime: '11:30',
        venue: null,
      );

      final raw = encodeWidgetPayload(const [], [afternoonStale, morningValid]);
      final decoded = json.decode(raw) as Map<String, dynamic>;
      final exams = decoded['exams'] as List<dynamic>;

      expect(exams.length, 2);
      expect(exams[0]['code'], 'ACS401A');
      expect(exams[0]['hasEnd'], isTrue);
      expect(exams[0]['endMs'], DateTime(2026, 12, 10, 11, 30).toUtc().millisecondsSinceEpoch);
      expect(exams[0]['venue'], 'TBA');

      expect(exams[1]['code'], 'NUR320R');
      expect(exams[1]['hasEnd'], isFalse);
      expect(exams[1]['endMs'], isNull);
    });
  });
}
