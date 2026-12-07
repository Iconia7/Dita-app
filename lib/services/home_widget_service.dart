import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import '../core/storage/local_storage.dart';
import '../core/storage/storage_keys.dart';
import '../data/models/timetable_model.dart';
import '../utils/app_logger.dart';
import '../widgets/home_screen_widget.dart';

/// Gap threshold separating distinct semester exam periods.
const int _examSeasonClusterGapDays = 30;

/// SharedPreferences key read natively by Android's `ScheduleWidgetProvider`.
const String widgetSchedulePayloadKey = 'schedule_payload';

/// Resolved inputs rendered into the home screen widget for a given instant.
class WidgetScheduleSnapshot {
  final List<TimetableModel> todayClasses;
  final bool isExamSeason;
  final TimetableModel? relevantExam;
  final String dateStr;

  const WidgetScheduleSnapshot({
    required this.todayClasses,
    required this.isExamSeason,
    required this.relevantExam,
    required this.dateStr,
  });
}

DateTime _localDay(DateTime dt) {
  final local = dt.toLocal();
  return DateTime(local.year, local.month, local.day);
}

int _compareExams(TimetableModel a, TimetableModel b) {
  final dateComp = a.examDate!.toLocal().compareTo(b.examDate!.toLocal());
  if (dateComp != 0) return dateComp;
  return a.startTime.compareTo(b.startTime);
}

int? _parseDayNum(String raw) {
  final upper = raw.trim().toUpperCase();
  if (upper.startsWith('MON')) return DateTime.monday;
  if (upper.startsWith('TUE')) return DateTime.tuesday;
  if (upper.startsWith('WED')) return DateTime.wednesday;
  if (upper.startsWith('THU')) return DateTime.thursday;
  if (upper.startsWith('FRI')) return DateTime.friday;
  if (upper.startsWith('SAT')) return DateTime.saturday;
  if (upper.startsWith('SUN')) return DateTime.sunday;
  return null;
}

int? _parseMinutes(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length < 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return h * 60 + m;
}

/// Serializes [timetable] and [exams] into a compact, locale-independent JSON
/// payload consumed directly by the native Android `ScheduleWidgetProvider`.
String encodeWidgetPayload(
  List<TimetableModel> timetable,
  List<TimetableModel> exams, {
  DateTime? now,
}) {
  final updatedAtMs = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;

  final classEntries = <Map<String, dynamic>>[];
  for (final item in timetable) {
    if (!item.isClass) continue;
    final dayNum = _parseDayNum(item.dayOfWeek);
    final startMin = _parseMinutes(item.startTime);
    if (dayNum == null || startMin == null) continue;
    final parsedEnd = _parseMinutes(item.endTime);
    final endMin = (parsedEnd != null && parsedEnd > startMin)
        ? parsedEnd
        : (startMin + 120).clamp(startMin + 1, 24 * 60);
    final venue = item.venue?.trim();
    final code = item.code?.trim();
    classEntries.add({
      'code': (code != null && code.isNotEmpty) ? code : null,
      'title': item.title.trim().isEmpty ? (code ?? 'Class') : item.title.trim(),
      'venue': (venue != null && venue.isNotEmpty) ? venue : 'TBA',
      'dayNum': dayNum,
      'startMin': startMin,
      'endMin': endMin,
    });
  }

  final examEntries = <Map<String, dynamic>>[];
  final datedExams = exams.where((e) => e.examDate != null).toList()
    ..sort(_compareExams);
  for (final exam in datedExams) {
    final startMs = exam.examDate!.toUtc().millisecondsSinceEpoch;
    final resolvedEnd = exam.resolvedExamEnd;
    final venue = exam.venue?.trim();
    final code = exam.code?.trim();
    examEntries.add({
      'code': (code != null && code.isNotEmpty) ? code : null,
      'title': exam.title.trim().isEmpty ? (code ?? 'Exam') : exam.title.trim(),
      'venue': (venue != null && venue.isNotEmpty) ? venue : 'TBA',
      'startMs': startMs,
      'endMs': resolvedEnd?.toUtc().millisecondsSinceEpoch,
      'hasEnd': resolvedEnd != null,
    });
  }

  return json.encode({
    'v': 1,
    'updatedAtMs': updatedAtMs,
    'classes': classEntries,
    'exams': examEntries,
  });
}

/// Computes today's classes, whether [now] falls inside a contiguous exam
/// period, and the single most relevant exam to display.
///
/// Grouping exams separated by more than [_examSeasonClusterGapDays] days into
/// separate clusters prevents a stale cached exam from a prior semester from
/// stretching `isExamSeason` across the entire semester in between.
WidgetScheduleSnapshot resolveWidgetSchedule(
  List<TimetableModel> timetable,
  List<TimetableModel> exams, {
  DateTime? now,
}) {
  final localNow = (now ?? DateTime.now()).toLocal();
  final today = DateTime(localNow.year, localNow.month, localNow.day);
  final todayName = DateFormat('EEEE').format(localNow);

  final todayClasses = timetable
      .where(
        (item) =>
            item.isClass &&
            item.dayOfWeek.toLowerCase() == todayName.toLowerCase(),
      )
      .toList()
    ..sort((a, b) => a.startTime.compareTo(b.startTime));

  bool isExamSeason = false;
  TimetableModel? relevantExam;

  final datedExams = exams.where((e) => e.examDate != null).toList()
    ..sort(_compareExams);

  if (datedExams.isNotEmpty) {
    final clusters = <List<TimetableModel>>[];
    for (final exam in datedExams) {
      if (clusters.isEmpty) {
        clusters.add([exam]);
        continue;
      }
      final prevDay = _localDay(clusters.last.last.examDate!);
      final currDay = _localDay(exam.examDate!);
      if (currDay.difference(prevDay).inDays > _examSeasonClusterGapDays) {
        clusters.add([exam]);
      } else {
        clusters.last.add(exam);
      }
    }

    List<TimetableModel>? activeCluster;
    for (final cluster in clusters) {
      final firstDay = _localDay(cluster.first.examDate!);
      final lastDay = _localDay(cluster.last.examDate!);
      if (!today.isBefore(firstDay) && !today.isAfter(lastDay)) {
        activeCluster = cluster;
        break;
      }
    }

    if (activeCluster != null) {
      isExamSeason = true;

      final todayExams = activeCluster
          .where((e) => _localDay(e.examDate!).isAtSameMomentAs(today))
          .toList();

      // 1. Prefer an exam today that is still in progress or upcoming.
      final activeToday =
          todayExams.where((e) => !e.isExamPastAt(localNow)).toList();
      if (activeToday.isNotEmpty) {
        relevantExam = activeToday.first;
      } else {
        // 2. Otherwise advance to the earliest exam on a future day in this season.
        final futureExams = activeCluster
            .where((e) => _localDay(e.examDate!).isAfter(today))
            .toList();
        if (futureExams.isNotEmpty) {
          relevantExam = futureExams.first;
        } else if (todayExams.isNotEmpty) {
          // 3. Final day of the exam season and all papers are done: show the last finished exam.
          relevantExam = todayExams.last;
        }
      }
    }
  }

  return WidgetScheduleSnapshot(
    todayClasses: todayClasses,
    isExamSeason: isExamSeason,
    relevantExam: relevantExam,
    dateStr: DateFormat('EEE, d MMM').format(localNow),
  );
}

class HomeWidgetService {
  static const String _groupId = 'group.dita_app'; // Required for iOS App Groups
  static const String _androidWidgetName = 'ScheduleWidgetProvider';
  static const String _iosWidgetName = 'ScheduleWidget';

  /// Updates the native home widget with the latest class and exam schedules.
  ///
  /// On Android, writes compact JSON to SharedPreferences so
  /// `ScheduleWidgetProvider` renders natively using `RemoteViews` — allowing
  /// fluid resizing and offline/headless background countdown updates without
  /// needing an attached Flutter view.
  static Future<void> updateWidget(
    List<TimetableModel> timetable, {
    List<TimetableModel> exams = const [],
  }) async {
    if (kIsWeb) return;

    try {
      final now = DateTime.now();
      await HomeWidget.setAppGroupId(_groupId);

      // Persist structured schedule JSON for native rendering & offline ticks
      final payload = encodeWidgetPayload(timetable, exams, now: now);
      await HomeWidget.saveWidgetData<String>(widgetSchedulePayloadKey, payload);

      // Keep Flutter-rendered bitmap only on non-Android platforms (e.g. iOS)
      if (!Platform.isAndroid) {
        final snapshot = resolveWidgetSchedule(timetable, exams, now: now);
        await HomeWidget.renderFlutterWidget(
          HomeWidgetUI(
            upcomingClasses: snapshot.todayClasses,
            todayExams:
                snapshot.relevantExam != null ? [snapshot.relevantExam!] : [],
            isExamSeason: snapshot.isExamSeason,
            dateStr: snapshot.dateStr,
            now: now,
          ),
          key: 'widget_image',
          logicalSize: const Size(400, 400),
          pixelRatio: 2.5,
        );
      }

      await HomeWidget.updateWidget(
        name: _androidWidgetName,
        iOSName: _iosWidgetName,
        androidName: _androidWidgetName,
      );

      AppLogger.success(
        'Native widget updated (${timetable.length} classes, ${exams.length} exams)',
      );
    } catch (e) {
      AppLogger.error('Error updating native widget', error: e);
    }
  }

  // --- BACKGROUND UPDATE LOGIC ---
  static Future<void> backgroundFetch() async {
    if (kIsWeb) return;

    try {
      // Background isolates need Hive initialization
      await LocalStorage.init();

      const String timetableCacheKey = 'cached_timetable';
      const String examsCacheKey = 'cached_exams';

      final jsonString = LocalStorage.getItem<String>(
        StorageKeys.timetableBox,
        timetableCacheKey,
      );
      final examsJsonString = LocalStorage.getItem<String>(
        StorageKeys.timetableBox,
        examsCacheKey,
      );

      List<TimetableModel> timetable = [];
      List<TimetableModel> exams = [];

      if (jsonString != null) {
        final List<dynamic> jsonList = json.decode(jsonString);
        timetable = jsonList
            .map(
              (item) => TimetableModel.fromJson(item as Map<String, dynamic>),
            )
            .toList();
      }

      if (examsJsonString != null) {
        final List<dynamic> examsJsonList = json.decode(examsJsonString);
        exams = examsJsonList
            .map(
              (item) => TimetableModel.fromJson(item as Map<String, dynamic>),
            )
            .toList();
      }

      await updateWidget(timetable, exams: exams);
      AppLogger.debug(
        'Widget Background: Updated with ${timetable.length} classes and ${exams.length} exams',
      );
    } catch (e) {
      AppLogger.error('Widget Background Error', error: e);
    }
  }
}
