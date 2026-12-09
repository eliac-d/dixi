import 'dart:async';
import 'dart:ui';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

Future<void> initializeBackgroundService() async {
  final service = FlutterBackgroundService();
  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      autoStart: true,
      isForegroundMode: true,
      notificationChannelId: 'orbit_channel',
      initialNotificationTitle: 'Orbit activo',
      initialNotificationContent: 'Tu asistente está listo para ayudarte',
    ),
    iosConfiguration: IosConfiguration(
      autoStart: true,
      onForeground: onStart,
      onBackground: onIosBackground,
    ),
  );
  await service.startService();
}

@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  
  const initialSettings = InitializationSettings(
    android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    iOS: DarwinInitializationSettings(),
  );
  await _localNotifications.initialize(initialSettings);

  if (service is AndroidServiceInstance) {
    service.on('setAsForeground').listen((event) {
      service.setAsForegroundService();
    });
  }

  Timer.periodic(const Duration(hours: 2), (timer) async {
    await _showMotivationalNotification();
  });
}

@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  return true;
}

Future<void> _showMotivationalNotification() async {
  const androidDetails = AndroidNotificationDetails(
    'orbit_motivacion',
    'Mensajes de Orbit',
    importance: Importance.low,
    priority: Priority.low,
  );
  const details = NotificationDetails(android: androidDetails);
  
  final messages = [
    'Hoy es un buen día para poner en práctica tus ideas.',
    'Un pequeño paso hoy es un gran avance mañana.',
    '¿En qué proyecto vas a trabajar hoy? Estoy aquí para ayudarte.',
    'La constancia es la clave del éxito. ¡Sigue así!',
  ];
  
  final randomMessage = messages[DateTime.now().millisecond % messages.length];
  
  await _localNotifications.show(
    DateTime.now().millisecond,
    'Orbit',
    randomMessage,
    details,
  );
}