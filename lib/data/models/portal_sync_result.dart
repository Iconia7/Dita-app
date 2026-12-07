import 'timetable_model.dart';

/// Deterministic positive 31-bit hash so local class notification IDs stay
/// stable across app restarts without colliding on same-day sessions.
int _stableClassId(String key) {
  var hash = 0x811c9dc5;
  for (final codeUnit in key.codeUnits) {
    hash ^= codeUnit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

String _formatLocalHHmm(DateTime dt) {
  final local = dt.toLocal();
  final h = local.hour.toString().padLeft(2, '0');
  final m = local.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// Strongly-typed response from `POST /api/portal-sync/`.
class PortalSyncResult {
  final List<String> codesFound;
  final List<TimetableModel> classes;
  final List<TimetableModel> exams;
  final int examCount;

  const PortalSyncResult({
    required this.codesFound,
    required this.classes,
    required this.exams,
    required this.examCount,
  });

  factory PortalSyncResult.fromJson(Map<String, dynamic> json) {
    final rawCodes = json['codes_found'] as List<dynamic>? ?? const [];
    final codesFound = rawCodes
        .map((c) => c.toString().trim())
        .where((c) => c.isNotEmpty)
        .toList();

    final rawClasses = json['classes'] as List<dynamic>? ?? const [];
    final classes = <TimetableModel>[];
    for (final entry in rawClasses) {
      if (entry is! Map<String, dynamic>) continue;
      final code = (entry['code'] ?? entry['unit'] ?? '').toString().trim();
      if (code.isEmpty) continue;
      final day = (entry['day_of_week'] ?? entry['day'] ?? 'Monday').toString().trim();
      final startTime = (entry['start_time'] ?? '08:00').toString().trim();
      final endTime = (entry['end_time'] ?? '10:00').toString().trim();
      final venue = (entry['venue'] ?? entry['room'] ?? '').toString().trim();
      final lecturer = (entry['lecturer'] ?? '').toString().trim();
      final title = (entry['title'] ?? 'Class: $code').toString().trim();

      classes.add(
        TimetableModel(
          id: _stableClassId('${code}_${day}_$startTime'),
          type: 'class',
          title: title,
          code: code,
          venue: venue.isEmpty ? null : venue,
          lecturer: lecturer.isEmpty ? null : lecturer,
          dayOfWeek: day.isEmpty ? 'Monday' : day,
          startTime: startTime.isEmpty ? '08:00' : startTime,
          endTime: endTime.isEmpty ? '10:00' : endTime,
        ),
      );
    }

    final rawExams = json['exams'] as List<dynamic>? ?? const [];
    final exams = <TimetableModel>[];
    for (final entry in rawExams) {
      if (entry is! Map<String, dynamic>) continue;
      final parsed = TimetableModel.fromJson(entry);
      final hasExplicitStart = entry['start_time'] != null;
      exams.add(
        parsed.copyWith(
          type: 'exam',
          startTime: (!hasExplicitStart && parsed.examDate != null)
              ? _formatLocalHHmm(parsed.examDate!)
              : parsed.startTime,
        ),
      );
    }

    final count = (json['count'] as num?)?.toInt() ?? exams.length;

    return PortalSyncResult(
      codesFound: codesFound,
      classes: classes,
      exams: exams,
      examCount: count,
    );
  }
}
