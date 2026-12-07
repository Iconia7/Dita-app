import 'package:dita_app/screens/auth_check_screen.dart';
import 'package:dita_app/services/notification.dart';
import 'package:dita_app/services/deep_link_service.dart'; // Added deep link service import
import 'package:dita_app/utils/app_theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:awesome_notifications/awesome_notifications.dart'; 
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:dita_app/utils/app_logger.dart';
import 'package:intl/date_symbol_data_local.dart';

// Phase 2: State Management & Offline Storage
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/storage/local_storage.dart';
import 'services/home_widget_service.dart';
import 'package:workmanager/workmanager.dart';

@pragma('vm:entry-point') 
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting();
    print("Native called background task: $task"); 
    try {
      await HomeWidgetService.backgroundFetch();
    } catch (e) {
      print(e);
    }
    return Future.value(true);
  });
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  await AwesomeNotifications().initialize(
    'resource://drawable/ic_notification', 
    [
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
  
  print('🔔 Background FCM Received: ${message.messageId}');
  print('📦 Data: ${message.data}');
  print('🎯 Type: ${message.data['type']}');
  
  if (message.data['type'] == 'announcement') {
    print('✅ Creating announcement notification...');
    await NotificationService.showAnnouncementNotification(message);
    print('✅ Background notification created!');
  } else {
    print('⚠️ Message type not "announcement": ${message.data['type']}');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  
  try {
    await Firebase.initializeApp();
    await MobileAds.instance.initialize();
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    // Initialize Workmanager for background widget updates
    Workmanager().initialize(
       callbackDispatcher, 
       isInDebugMode: false // TODO: Set to false in production
    );
    // Register periodic task (local Hive cache only — no network required)
    Workmanager().registerPeriodicTask(
      "1",
      "widgetUpdateTask",
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.notRequired),
    );

    await NotificationService.initialize();
    FirebaseMessaging messaging = FirebaseMessaging.instance;
    try {
      await messaging.getToken();
    } catch (e) {
    }

  } catch (e) {
    AppLogger.error('Firebase initialization error', error: e);
  }
  
  // Load environment variables
  await dotenv.load(fileName: ".env");

  // Phase 2: Initialize Hive for offline storage
  try {
    await LocalStorage.init();
    AppLogger.success('Phase 2 foundation initialized');
  } catch (e, stackTrace) {
    AppLogger.error('Failed to initialize local storage', 
      error: e, stackTrace: stackTrace);
  }

  // Phase 2: Wrap app with ProviderScope for Riverpod
  runApp(const ProviderScope(child: DitaApp()));
}

class DitaApp extends ConsumerStatefulWidget {
  const DitaApp({super.key});

  @override
  ConsumerState<DitaApp> createState() => _DitaAppState();
}

class _DitaAppState extends ConsumerState<DitaApp> {
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    
    // Refresh widget every time the app comes to foreground
    _lifecycleListener = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed) {
          AppLogger.debug('🚀 App Resumed: Refreshing Widget');
          HomeWidgetService.backgroundFetch();
        }
      },
    );

    // Initialize deep links and seed native home widget on cold launch
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DeepLinkService.initDeepLinks(ref);
      HomeWidgetService.backgroundFetch();
    });
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: DeepLinkService.navigationKey,
      title: 'DITA APP',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme, 
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      home: const AuthCheckScreen(),
    );
  }
}