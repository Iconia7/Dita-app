import 'package:intl/intl.dart';

String _formatHHmm(DateTime dt) =>
    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

String? _normalizeHHmm(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parts = trimmed.split(':');
  if (parts.length < 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

/// Timetable entry data model
/// Represents a single class or exam entry in a timetable
class TimetableModel {
  final int id;
  final String type; // 'class' or 'exam'
  final String title;
  final String? code; // unit code
  final String? lecturer;
  final String? venue;
  final String dayOfWeek; // 'Monday', 'Tuesday', etc.
  final String startTime; // '08:00'
  final String endTime; // '10:00'
  final DateTime? examDate; // for exam timetables
  final String? description;
  final String? semester;
  final DateTime? createdAt;

  const TimetableModel({
    required this.id,
    required this.type,
    required this.title,
    this.code,
    this.lecturer,
    this.venue,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    this.examDate,
    this.description,
    this.semester,
    this.createdAt,
  });

  /// Create TimetableModel from JSON (API response)
  factory TimetableModel.fromJson(Map<String, dynamic> json) {
    final parsedExamDate = json['exam_date'] != null
        ? DateTime.tryParse(json['exam_date'].toString())
        : json['date'] != null
            ? DateTime.tryParse(json['date'].toString())
            : null;
    final localExamDate = parsedExamDate?.toLocal();

    final explicitStart = _normalizeHHmm(json['start_time'] as String?);
    final startTime = explicitStart ?? (localExamDate != null ? _formatHHmm(localExamDate) : '08:00');

    final explicitEnd = _normalizeHHmm(json['end_time'] as String?);
    String endTime;
    if (explicitEnd != null) {
      endTime = explicitEnd;
    } else if (localExamDate != null) {
      final rawDuration = json['duration_hours'];
      final hours = rawDuration is num
          ? rawDuration.toDouble()
          : (rawDuration != null ? double.tryParse(rawDuration.toString()) : null);
      if (hours != null && hours > 0 && hours <= 12) {
        final computedEnd = localExamDate.add(Duration(minutes: (hours * 60).round()));
        endTime = _formatHHmm(computedEnd);
      } else {
        endTime = '';
      }
    } else {
      endTime = '10:00';
    }

    return TimetableModel(
      id: json['id'] as int? ?? 0,
      type: json['type'] as String? ?? 'class',
      title: json['title'] as String? ?? json['unit_name'] as String? ?? 'Untitled',
      code: json['code'] as String? ?? json['unit_code'] as String? ?? json['course_code'] as String?,
      lecturer: json['lecturer'] as String?,
      venue: json['venue'] as String? ?? json['room'] as String?,
      dayOfWeek: json['day_of_week'] as String? ?? json['day'] as String? ?? 'Monday',
      startTime: startTime,
      endTime: endTime,
      examDate: parsedExamDate,
      description: json['description'] as String?,
      semester: json['semester'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
    );
  }

  /// Convert TimetableModel to JSON (for storage/API)
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type,
      'title': title,
      'code': code,
      'lecturer': lecturer,
      'venue': venue,
      'day_of_week': dayOfWeek,
      'start_time': startTime,
      'end_time': endTime,
      'exam_date': examDate?.toIso8601String(),
      'description': description,
      'semester': semester,
      'created_at': createdAt?.toIso8601String(),
    };
  }

  /// Create a copy with updated fields
  TimetableModel copyWith({
    int? id,
    String? type,
    String? title,
    String? code,
    String? lecturer,
    String? venue,
    String? dayOfWeek,
    String? startTime,
    String? endTime,
    DateTime? examDate,
    String? description,
    String? semester,
    DateTime? createdAt,
  }) {
    return TimetableModel(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      code: code ?? this.code,
      lecturer: lecturer ?? this.lecturer,
      venue: venue ?? this.venue,
      dayOfWeek: dayOfWeek ?? this.dayOfWeek,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      examDate: examDate ?? this.examDate,
      description: description ?? this.description,
      semester: semester ?? this.semester,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TimetableModel && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return 'TimetableModel(id: $id, title: $title, type: $type, day: $dayOfWeek)';
  }

  /// Check if this is a class entry
  bool get isClass => type == 'class';

  /// Check if this is an exam entry
  bool get isExam => type == 'exam';

  /// Get formatted time range
  String get timeRange => '$startTime - $endTime';

  /// Resolve the local exam end [DateTime] from [examDate] and [endTime].
  /// Returns `null` when [examDate] or [endTime] is missing/invalid (or looks
  /// like a stale pre-fix default end time earlier than an afternoon start).
  DateTime? get resolvedExamEnd {
    if (examDate == null) return null;
    final normalized = _normalizeHHmm(endTime);
    if (normalized == null) return null;
    final parts = normalized.split(':');
    final localStart = examDate!.toLocal();
    var candidate = DateTime(
      localStart.year,
      localStart.month,
      localStart.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
    if (!candidate.isAfter(localStart)) {
      final rolled = candidate.add(const Duration(days: 1));
      if (rolled.difference(localStart) <= const Duration(hours: 8)) {
        candidate = rolled;
      } else {
        return null;
      }
    }
    return candidate;
  }

  /// Compact localized exam time string (e.g. `8:30 – 11:30 AM` or `11:00 AM – 1:00 PM`).
  String get formattedExamTimeRange {
    if (examDate == null) return '';
    final localStart = examDate!.toLocal();
    final localEnd = resolvedExamEnd;
    if (localEnd == null) {
      return DateFormat('h:mm a').format(localStart);
    }
    final samePeriod = (localStart.hour < 12) == (localEnd.hour < 12);
    if (samePeriod) {
      return '${DateFormat('h:mm').format(localStart)} – ${DateFormat('h:mm a').format(localEnd)}';
    }
    return '${DateFormat('h:mm a').format(localStart)} – ${DateFormat('h:mm a').format(localEnd)}';
  }

  /// Get day number (0 = Monday, 6 = Sunday)
  int get dayNumber {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday'
    ];
    return days.indexOf(dayOfWeek);
  }

  /// Check if exam is in the past at [now] (in local time).
  bool isExamPastAt(DateTime now) {
    if (examDate == null) return false;
    final localNow = now.toLocal();
    final localStart = examDate!.toLocal();
    final examEnd = resolvedExamEnd;
    if (examEnd != null) {
      return localNow.isAfter(examEnd);
    }

    final examDay = DateTime(localStart.year, localStart.month, localStart.day);
    final today = DateTime(localNow.year, localNow.month, localNow.day);

    if (examDay.isBefore(today)) return true;
    if (examDay.isAfter(today)) return false;

    return localNow.isAfter(localStart.add(const Duration(hours: 2)));
  }

  /// Check if exam is currently in progress at [now] (in local time).
  bool isExamInSessionAt(DateTime now) {
    if (examDate == null) return false;
    final localNow = now.toLocal();
    final localStart = examDate!.toLocal();
    final examEnd = resolvedExamEnd ?? localStart.add(const Duration(hours: 2));
    return !localNow.isBefore(localStart) && localNow.isBefore(examEnd);
  }

  /// Check if exam is in the past
  bool get isPastExam => isExamPastAt(DateTime.now());

  /// Check if exam is upcoming (within 7 days)
  bool get isUpcomingExam {
    if (examDate == null) return false;
    final now = DateTime.now();
    final localStart = examDate!.toLocal();
    final sevenDaysFromNow = now.add(const Duration(days: 7));
    return localStart.isAfter(now) && localStart.isBefore(sevenDaysFromNow);
  }
}
