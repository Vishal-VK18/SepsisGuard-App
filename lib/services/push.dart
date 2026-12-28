import 'package:uuid/uuid.dart';

import '../data/store.dart';

import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/foundation.dart';

import '../features/access.dart';

class Push {
  static final local = FlutterLocalNotificationsPlugin();
  static final route = ValueNotifier<String?>(null);
  static final seen = <String>{};
  static bool enabled = false;
  static const message =
      'SepsisGuard monitoring alert. Open the app to review.';
  static Future<void> init() async {
    await local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) => route.value = r.payload,
    );
    await local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            'monitor',
            'Monitoring alerts',
            importance: Importance.high,
          ),
        );
    final launch = await local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      route.value = launch?.notificationResponse?.payload;
    }
    FirebaseMessaging.onMessageOpenedApp.listen(
      (m) => route.value = m.data['event'],
    );
    FirebaseMessaging.onMessage.listen((m) {
      if (m.data['event'] is String) {
        notify(m.data['event']).catchError((_) {});
      }
    });
    final first = await FirebaseMessaging.instance.getInitialMessage();
    if (first != null) {
      route.value = first.data['event'];
    }
  }

  static Future<void> notify(String id) async {
    if (!enabled || !seen.add(id)) {
      return;
    }
    if (seen.length > 500) {
      seen.remove(seen.first);
    }
    await local.show(
      id: id.hashCode & 0x3fffffff,
      title: 'SepsisGuard',
      body: message,
      payload: id,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'monitor',
          'Monitoring alerts',
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.private,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> foreground(bool on) async {
    if (!Platform.isAndroid) {
      return;
    }
    final android = local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()!;
    if (!on) {
      await android.stopForegroundService();
      return;
    }
    await android.startForegroundService(
      id: 2147483646,
      title: 'SepsisGuard',
      body: 'Watch connection service running',
      notificationDetails: const AndroidNotificationDetails(
        'watch',
        'Watch connection',
        ongoing: true,
        importance: Importance.low,
      ),
      startType: AndroidServiceStartType.startNotSticky,
      foregroundServiceTypes: {
        AndroidServiceForegroundType.foregroundServiceTypeConnectedDevice,
      },
    );
  }

  static Future<String> installation() async {
    final old = await secure.read(key: 'installation');
    if (old != null) {
      return old;
    }
    final value = const Uuid().v4();
    await secure.write(key: 'installation', value: value);
    return value;
  }

  static Future<void> register(String token, String uid) async {
    await Cloud(uid).token(await installation(), token);
  }

  static Future<void> detach(String uid) async {
    await Cloud(uid).token(await installation(), null);
  }

  static Future<void> clear() async {
    enabled = false;
    route.value = null;
    seen.clear();
    try {
      await local.cancelAll();
    } catch (_) {}
    try {
      await FirebaseMessaging.instance.setAutoInitEnabled(false);
      await FirebaseMessaging.instance.unregister().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {}
  }
}
