import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/storage/local_storage.dart';
import '../core/storage/storage_keys.dart';
import '../utils/app_logger.dart';

/// Computes local notification times for an exam (7:00 PM the evening before
/// and 1 hour before start). Past trigger times are omitted (`null`) so app
/// restarts and timetable refreshes never fire spurious urgent alerts.
({DateTime? nightBefore, DateTime? oneHourBefore}) computeExamReminderTimes({
  required DateTime examDate,
  DateTime? now,
}) {
  final current = (now ?? DateTime.now()).toLocal();
  final localExam = examDate.toLocal();
  if (!localExam.isAfter(current)) {
    return (nightBefore: null, oneHourBefore: null);
  }

  final dayBefore = localExam.subtract(const Duration(days: 1));
  final eveningCandidate = DateTime(dayBefore.year, dayBefore.month, dayBefore.day, 19, 0);
  final oneHourCandidate = localExam.subtract(const Duration(hours: 1));

  return (
    nightBefore: eveningCandidate.isAfter(current) ? eveningCandidate : null,
    oneHourBefore: oneHourCandidate.isAfter(current) ? oneHourCandidate : null,
  );
}

class NotificationService {
  static const String classGroupKey = 'dita_class_reminders';
  static const String examGroupKey = 'dita_exam_reminders';
  static const String taskGroupKey = 'dita_task_reminders';

  static int _stableId(String key) {
    var hash = 0x811c9dc5;
    for (final codeUnit in key.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static int _positiveId(int id) {
    final masked = id & 0x7fffffff;
    return masked == 0 ? 1 : masked;
  }

  // 1. Firebase Instance
  static final FirebaseMessaging _firebaseMessaging = FirebaseMessaging.instance;
  
  // --- NEW: GLOBAL TOGGLE STATE ---
  static bool _notificationsEnabled = true;
  static bool get isEnabled => _notificationsEnabled;

  static Future<void> toggleNotifications(bool isEnabled) async {
    _notificationsEnabled = isEnabled;
    if (!isEnabled) {
      // If turning off, cancel all pending schedules immediately
      await AwesomeNotifications().cancelAllSchedules();
      AppLogger.info('All scheduled notifications cancelled');
    } else {
      AppLogger.info('Notifications enabled');
    }
  }

  // --- INITIALIZATION ---
  static Future<void> initialize() async {
    // A. Initialize Awesome Notifications
    await AwesomeNotifications().initialize(
      'resource://drawable/ic_notification', 
      [
        NotificationChannel(
          // CHANGED: Version 4 to force update settings on device
          channelKey: 'dita_planner_channel_v4', 
          channelName: 'Student Planner',
          channelDescription: 'Reminders for upcoming tasks',
          defaultColor: const Color(0xFF003366),
          importance: NotificationImportance.High,
          channelShowBadge: true,
          playSound: true,
          enableVibration: true,
          // CHANGED: Defines a standard single long vibration (Wait 0ms, Vibrate 1000ms)
          vibrationPattern: highVibrationPattern, 
        ),
        NotificationChannel(
      channelKey: 'live_class_monitor',
      channelName: 'Live Class Monitor',
      channelDescription: 'Shows progress bar for ongoing classes',
      defaultColor: const Color(0xFF10B981),
      ledColor: Colors.white,
      importance: NotificationImportance.Low, // 🟢 CRITICAL: Prevents sound/vibration on update
      playSound: false,
      enableVibration: false,
      locked: true, // 🟢 Makes it "Sticky" (user can't swipe it away easily)
      onlyAlertOnce: true,
    ),
        // Add a separate channel for backend announcements
        NotificationChannel(
          channelKey: 'dita_announcements',
          channelName: 'DITA Announcements',
          channelDescription: 'News and updates from the backend',
          defaultColor: const Color(0xFF003366),
          importance: NotificationImportance.Max,
          channelShowBadge: true,
          playSound: true,
        )
      ],
      debug: true, 
    );

    // B. Initialize Firebase Permissions
    await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    // C. START LISTENING TO FIREBASE MESSAGES
    _listenToFirebaseMessages();
  }

  // --- NEW: HANDLE BACKEND MESSAGES ---
  static void _listenToFirebaseMessages() {
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      AppLogger.info('🔔 Foreground FCM Received: ${message.messageId}');
      AppLogger.info('📦 Data: ${message.data}');
      AppLogger.info('🎯 Type: ${message.data['type']}');
      
      if (message.data['type'] == 'announcement') {
        AppLogger.info('✅ Showing announcement notification...');
        showAnnouncementNotification(message);
      } else {
        AppLogger.warning('⚠️ Unknown message type: ${message.data['type']}');
      }
    });
  }

  /// Displays an announcement push notification (shared by foreground and background handlers).
  /// Uses [NotificationLayout.BigPicture] only when an image URL is present; otherwise uses
  /// [NotificationLayout.BigText] so Android expands the full multi-line body.
  static Future<void> showAnnouncementNotification(RemoteMessage message) async {
    final rawTitle = (message.data['title'] ?? '').toString().trim();
    final rawBody = (message.data['message_body'] ?? '').toString().trim();
    final rawImage = (message.data['image'] ?? '').toString().trim();
    final hasImage = rawImage.isNotEmpty;

    final title = rawTitle.isNotEmpty ? rawTitle : 'DITA Update';
    final body = rawBody.isNotEmpty ? rawBody : 'New announcement available.';
    final id = _positiveId((message.messageId ?? '${title}_$body').hashCode);

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: id,
        channelKey: 'dita_announcements',
        title: title,
        body: body,
        notificationLayout: hasImage ? NotificationLayout.BigPicture : NotificationLayout.BigText,
        bigPicture: hasImage ? rawImage : null,
        color: const Color(0xFF003366),
        backgroundColor: Colors.white,
        wakeUpScreen: true,
        category: NotificationCategory.Social,
      ),
    );
  }

  // --- HELPER: REQUEST PERMISSIONS ---
  static Future<void> requestLocalPermissions() async {
    bool isAllowed = await AwesomeNotifications().isNotificationAllowed();
    if (!isAllowed) {
      await AwesomeNotifications().requestPermissionToSendNotifications();
    }
  }

  

  // --- FEATURE: SCHEDULE TASK / EXAM REMINDER ---
  static Future<void> scheduleTaskNotification({
    required int id,
    required String title,
    required DateTime deadline,
    String? venue,
    bool? isExamOverride,
  }) async {
    // 🛑 CHECK TOGGLE BEFORE SCHEDULING
    if (!_notificationsEnabled) {
      AppLogger.debug('Notification skipped: User has disabled reminders');
      return;
    }

    final localDeadline = deadline.toLocal();
    final primaryId = _positiveId(id);
    final bool isExam = isExamOverride ?? title.toLowerCase().contains("exam");
    final String timeString = DateFormat('h:mm a').format(localDeadline);

    if (isExam) {
      final plan = computeExamReminderTimes(examDate: localDeadline);
      if (plan.nightBefore == null && plan.oneHourBefore == null) {
        return;
      }

      if (plan.nightBefore != null) {
        AppLogger.debug('Scheduling EXAM night-before alarm: $title at ${plan.nightBefore}');
        await AwesomeNotifications().createNotification(
          content: NotificationContent(
            id: primaryId,
            channelKey: 'dita_planner_channel_v4',
            groupKey: examGroupKey,
            title: 'Exam Alert 🚨',
            body: "📅 Tomorrow you have: $title at $timeString.\n📍 Venue: ${venue ?? 'TBA'}.\nSuccess in your paper!",
            notificationLayout: NotificationLayout.BigText,
            wakeUpScreen: true,
            category: NotificationCategory.Alarm,
            fullScreenIntent: true,
          ),
          schedule: NotificationCalendar.fromDate(
            date: plan.nightBefore!,
            allowWhileIdle: true,
            preciseAlarm: true,
          ),
        );
      }

      if (plan.oneHourBefore != null) {
        AppLogger.debug('Scheduling EXAM 1-hour alarm: $title at ${plan.oneHourBefore}');
        final id1Hour = _stableId('${primaryId}_1hr');
        await AwesomeNotifications().createNotification(
          content: NotificationContent(
            id: id1Hour,
            channelKey: 'dita_planner_channel_v4',
            groupKey: examGroupKey,
            title: '⏳ Exam in 1 Hour!',
            body: "Get ready! '$title' starts at $timeString in ${venue ?? 'your venue'}.",
            notificationLayout: NotificationLayout.Default,
            wakeUpScreen: true,
            category: NotificationCategory.Alarm,
            fullScreenIntent: true,
          ),
          schedule: NotificationCalendar.fromDate(
            date: plan.oneHourBefore!,
            allowWhileIdle: true,
            preciseAlarm: true,
          ),
        );
      }
      return;
    }

    // --- TASK REMINDER ---
    final int leadTimeMins = LocalStorage.getItem<int>(StorageKeys.settingsBox, 'task_lead_time') ?? 15;
    DateTime primaryReminderTime = localDeadline.subtract(Duration(minutes: leadTimeMins));

    bool isShortNotice = false;
    if (primaryReminderTime.isBefore(DateTime.now())) {
      primaryReminderTime = DateTime.now().add(const Duration(seconds: 5));
      isShortNotice = true;
    }

    final String bodyText = isShortNotice
        ? "⏰ Task Due: '$title' is due right now!"
        : "📝 Reminder: '$title' is due at $timeString.";

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: primaryId,
        channelKey: 'dita_planner_channel_v4',
        groupKey: taskGroupKey,
        title: 'Task Reminder 📌',
        body: bodyText,
        notificationLayout: NotificationLayout.Default,
        wakeUpScreen: true,
        category: NotificationCategory.Reminder,
        fullScreenIntent: false,
      ),
      schedule: NotificationCalendar.fromDate(
        date: primaryReminderTime,
        allowWhileIdle: true,
        preciseAlarm: true,
      ),
    );
  }

  /// Cancel only scheduled notifications belonging to [groupKey] (and matching
  /// legacy ungrouped reminders created before group keys were introduced),
  /// leaving unrelated reminders (such as tasks) intact.
  static Future<void> cancelScheduledGroup(String groupKey) async {
    await AwesomeNotifications().cancelSchedulesByGroupKey(groupKey);

    try {
      final pending = await AwesomeNotifications().listScheduledNotifications();
      for (final item in pending) {
        final content = item.content;
        final schedId = content?.id;
        if (content == null || schedId == null || content.groupKey != null) continue;
        final title = content.title ?? '';
        final isLegacyClass = groupKey == classGroupKey &&
            (title.startsWith('📅 Tomorrow: ') || title.startsWith('🔔 Upcoming Class: '));
        final isLegacyExam = groupKey == examGroupKey &&
            (title == 'Exam Alert 🚨' || title == '⏳ Exam in 1 Hour!');
        if (isLegacyClass || isLegacyExam) {
          await AwesomeNotifications().cancelSchedule(schedId);
        }
      }
    } catch (e) {
      AppLogger.warning('Legacy schedule cleanup skipped for $groupKey: $e');
    }
  }

  static Future<void> scheduleClassNotification({
    required int id,
    required String title,
    required String venue,
    required int dayOfWeek, // 1=Mon ... 7=Sun
    required TimeOfDay startTime,
  }) async {
    // 🛑 CHECK TOGGLE BEFORE SCHEDULING
    if (!_notificationsEnabled) {
      AppLogger.debug('Notification skipped: User has disabled reminders');
      return;
    }
    
    // FORMAT TIME STRING
    final String formattedTime = 
        "${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}";

    // ==========================================
    // ALARM 1: The "Evening Before" (7:00 PM)
    // ==========================================
    
    int prevDay = dayOfWeek - 1;
    if (prevDay == 0) prevDay = 7; // Handle Sunday -> Monday wrap

    final primaryId = _positiveId(id);

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: primaryId,
        channelKey: 'dita_planner_channel_v4',
        groupKey: classGroupKey,
        title: '📅 Tomorrow: $title',
        body: 'Don\'t forget! Class at $formattedTime in $venue.',
        notificationLayout: NotificationLayout.Default,
        category: NotificationCategory.Reminder,
        wakeUpScreen: true,
      ),
      schedule: NotificationCalendar(
        weekday: prevDay,
        hour: 19, // 7 PM
        minute: 0,
        second: 0,
        repeats: true,
        allowWhileIdle: true,
        preciseAlarm: true,
      ),
    );

    // ALARM 2: The User-Defined Lead Time
    // ==========================================

    final int classLeadTime = LocalStorage.getItem<int>(StorageKeys.settingsBox, 'class_lead_time') ?? 30;
    int totalMinutes = startTime.hour * 60 + startTime.minute;
    int reminderMinutes = totalMinutes - classLeadTime; 
    int reminderWeekday = dayOfWeek;

    if (reminderMinutes < 0) {
      reminderMinutes += 1440; // Add 24 hours
      reminderWeekday -= 1;
      if (reminderWeekday == 0) reminderWeekday = 7;
    }

    int remHour = reminderMinutes ~/ 60;
    int remMinute = reminderMinutes % 60;

    final int id30Min = _stableId('${primaryId}_30');

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: id30Min,
        channelKey: 'dita_planner_channel_v4', // Ensure v4 is used
        groupKey: classGroupKey,
        title: '🔔 Upcoming Class: $title',
        body: 'Starts in $classLeadTime mins ($formattedTime) at $venue.',
        notificationLayout: NotificationLayout.Default,
        
        // --- CHANGED HERE ---
        // WAS: category: NotificationCategory.Alarm (Loops sound)
        // NOW: category: NotificationCategory.Reminder (One sound + vibration)
        category: NotificationCategory.Reminder, 
        
        wakeUpScreen: true,
        fullScreenIntent: false, // Set to false so it doesn't take over screen like a phone call
      ),
      schedule: NotificationCalendar(
        weekday: reminderWeekday,
        hour: remHour,
        minute: remMinute,
        second: 0,
        repeats: true,
        allowWhileIdle: true,
        preciseAlarm: true,
      ),
    );

    AppLogger.success('Scheduled Dual Alarms for $title (IDs: $primaryId & $id30Min)');
  }

  // --- FEATURE: CANCEL BOTH REMINDERS ---
  static Future<void> cancelNotification(int id) async {
    final primaryId = _positiveId(id);
    // 1. Cancel primary alarm
    await AwesomeNotifications().cancel(primaryId);
    
    // 2. Cancel secondary alarm (class lead time or exam 1hr warning)
    await AwesomeNotifications().cancel(_stableId('${primaryId}_30'));
    await AwesomeNotifications().cancel(_stableId('${primaryId}_1hr'));
    
    AppLogger.info('Cancelled reminders for ID: $primaryId');
  }
}