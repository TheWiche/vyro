import 'package:flutter_local_notifications_platform_interface/flutter_local_notifications_platform_interface.dart';
import 'package:timezone/timezone.dart';

class WindowsInitializationSettings {
  final String appName;
  final String appUserModelId;
  final String guid;
  final String? iconPath;

  const WindowsInitializationSettings({
    required this.appName,
    required this.appUserModelId,
    required this.guid,
    this.iconPath,
  });
}

class WindowsNotificationDetails {
  const WindowsNotificationDetails();
}

enum NotificationUpdateResult {
  success,
  error,
  notFound,
}

class FlutterLocalNotificationsWindows
    extends FlutterLocalNotificationsPlatform {
  static void registerWith() {
    FlutterLocalNotificationsPlatform.instance =
        FlutterLocalNotificationsWindows();
  }

  Future<bool?> initialize({
    required WindowsInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async =>
      true;

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    String? payload,
    WindowsNotificationDetails? notificationDetails,
  }) async {}

  @override
  Future<void> periodicallyShow({
    required int id,
    String? title,
    String? body,
    String? payload,
    required RepeatInterval repeatInterval,
    WindowsNotificationDetails? notificationDetails,
  }) async {}

  @override
  Future<void> zonedSchedule({
    required int id,
    String? title,
    String? body,
    required TZDateTime scheduledDate,
    String? payload,
    WindowsNotificationDetails? notificationDetails,
    DateTimeComponents? matchDateTimeComponents,
  }) async {}

  @override
  Future<NotificationAppLaunchDetails?>
      getNotificationAppLaunchDetails() async => null;

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async =>
      const <ActiveNotification>[];

  @override
  Future<List<PendingNotificationRequest>>
      pendingNotificationRequests() async => const <PendingNotificationRequest>[];

  @override
  Future<void> cancel({required int id, String? tag}) async {}

  @override
  Future<void> cancelAll() async {}

  void dispose() {}
}
