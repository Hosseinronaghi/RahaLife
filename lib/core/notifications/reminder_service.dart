import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_models.dart';

class ReminderService {
  final firstUnscheduledDose = ValueNotifier<DateTime?>(null);
  final lastError = ValueNotifier<String?>(null);
  ReminderService._();

  static final ReminderService instance = ReminderService._();
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  bool _timezoneDataReady = false;
  final ValueNotifier<String?> selectedPayload = ValueNotifier<String?>(null);

  Future<void>? _starting;

  Future<void> initialize({bool background = false}) {
    if (_initialized || kIsWeb) return Future<void>.value();
    return _starting ??= _start(background).whenComplete(() {
      _starting = null;
    });
  }

  Future<void> _start(bool background) async {
    await refreshTimezone();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const windows = WindowsInitializationSettings(
      appName: 'Raha Life',
      appUserModelId: 'com.raha.life',
      guid: '6f6a1122-2e30-4db8-a5d2-41f8b571e88b',
    );
    const settings = InitializationSettings(
      android: android,
      iOS: darwin,
      macOS: darwin,
      windows: windows,
    );
    try {
      final ready = await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) {
            selectedPayload.value = payload;
          }
        },
      );
      if (ready != true) {
        lastError.value = 'Reminder service unavailable.';
        return;
      }
      if (background) {
        _initialized = true;
        return;
      }
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if ((launchDetails?.didNotificationLaunchApp ?? false) &&
          launchPayload != null &&
          launchPayload.isNotEmpty) {
        selectedPayload.value = launchPayload;
      }
      _initialized = true;
    } catch (error, stackTrace) {
      lastError.value = error.toString();
      debugPrint('Reminder initialization failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<bool> refreshTimezone({Future<String> Function()? lookup}) async {
    if (kIsWeb) return false;
    if (!_timezoneDataReady) {
      tz.initializeTimeZones();
      _timezoneDataReady = true;
    }
    try {
      final identifier = lookup == null
          ? (await FlutterTimezone.getLocalTimezone()).identifier
          : await lookup();
      final previous = tz.local.name;
      tz.setLocalLocation(tz.getLocation(identifier));
      return previous != identifier;
    } catch (error) {
      // Keep the last known zone and expose lookup failure instead of silently resetting it.
      lastError.value = 'Timezone lookup failed: $error';
      return false;
    }
  }

  Future<bool> requestPermissions() async {
    if (kIsWeb) return false;
    await initialize();
    if (!_initialized) return false;
    var granted = true;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      granted = await android.requestNotificationsPermission() ?? false;
      try {
        await android.requestExactAlarmsPermission();
        await android.requestFullScreenIntentPermission();
      } catch (_) {
        // Exact/full-screen alarm permissions are unavailable on some devices.
      }
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      granted =
          await ios.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    final mac = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    if (mac != null) {
      granted =
          await mac.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    return granted;
  }

  Future<bool> schedule({
    required String key,
    required String title,
    required String body,
    required DateTime eventDateTime,
    required ReminderPlan plan,
    String? payload,
  }) async {
    if (!plan.enabled || kIsWeb) return false;
    await initialize();
    if (!_initialized) return false;
    final scheduledAt = eventDateTime.subtract(
      Duration(minutes: plan.minutesBefore),
    );
    if (!scheduledAt.isAfter(DateTime.now())) return false;

    final isAlarm = plan.kind == ReminderKind.alarm;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        isAlarm ? 'raha_alarm' : 'raha_reminders',
        isAlarm ? 'Raha Life Alarms' : 'Raha Life Reminders',
        channelDescription: isAlarm
            ? 'Prominent alarms for time-sensitive Raha Life items.'
            : 'Gentle reminders for Raha Life items.',
        importance: isAlarm ? Importance.max : Importance.high,
        priority: isAlarm ? Priority.max : Priority.high,
        category: isAlarm ? AndroidNotificationCategory.alarm : null,
        fullScreenIntent: isAlarm,
        playSound: true,
        enableVibration: true,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: isAlarm
            ? InterruptionLevel.timeSensitive
            : InterruptionLevel.active,
      ),
      macOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: isAlarm
            ? InterruptionLevel.timeSensitive
            : InterruptionLevel.active,
      ),
    );

    Future<void> register(AndroidScheduleMode mode) =>
        _plugin.zonedSchedule(
        notificationId(key),
        title,
        body,
        tz.TZDateTime.from(scheduledAt, tz.local),
        details,
        androidScheduleMode: mode,
        payload: payload,
        matchDateTimeComponents: _components(plan.repeat),
      );
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null && await android.areNotificationsEnabled() == false) {
        lastError.value = 'اعلان‌ها خاموش‌اند / Notifications disabled';
        return false;
      }
      if (isAlarm) {
        try {
          if (android == null || await android.canScheduleExactNotifications() == true) {
            await register(AndroidScheduleMode.exactAllowWhileIdle);
            return true;
          }
        } catch (_) {
          // Permission may have changed between the check and registration.
        }
        lastError.value = 'زمان هشدار تقریبی است / Alarm timing is approximate';
      }
      await register(AndroidScheduleMode.inexactAllowWhileIdle);
      return true;
    } catch (error, stackTrace) {
      lastError.value = 'Reminder scheduling failed: $error';
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  String get schedulingTimezone => tz.local.name;

  Future<Set<int>> pendingIds() async {
    await initialize();
    if (!_initialized) throw StateError('Reminder service unavailable.');
    return (await _plugin.pendingNotificationRequests())
        .map((item) => item.id)
        .toSet();
  }

  Future<void> cancelManaged(String key) => _plugin.cancel(notificationId(key));

  Future<void> cancel(String key) async {
    if (kIsWeb) return;
    await initialize();
    if (!_initialized) return;
    try {
      await _plugin.cancel(notificationId(key));
    } catch (error) {
      debugPrint('Reminder cancellation failed: $error');
    }
  }

  Future<bool> showTest({
    required String title,
    required String body,
    bool alarm = false,
  }) async {
    if (kIsWeb) return false;
    await initialize();
    if (!_initialized) return false;
    try {
      await _plugin.show(
        990001,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            alarm ? 'raha_alarm' : 'raha_reminders',
            alarm ? 'Raha Life Alarms' : 'Raha Life Reminders',
            importance: alarm ? Importance.max : Importance.high,
            priority: alarm ? Priority.max : Priority.high,
            fullScreenIntent: alarm,
            playSound: true,
            enableVibration: true,
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
        ),
      );
      return true;
    } catch (error) {
      lastError.value = error.toString();
      debugPrint('Test notification failed: $error');
      return false;
    }
  }

  DateTimeComponents? _components(ReminderRepeat repeat) => switch (repeat) {
    ReminderRepeat.none => null,
    ReminderRepeat.daily => DateTimeComponents.time,
    ReminderRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
    ReminderRepeat.monthly => DateTimeComponents.dayOfMonthAndTime,
    ReminderRepeat.yearly => DateTimeComponents.dateAndTime,
  };

  String? consumeSelectedPayload() {
    final payload = selectedPayload.value;
    selectedPayload.value = null;
    return payload;
  }

  int notificationId(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
