import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);
    await _plugin.initialize(initSettings);
  }

  static Future<void> scheduleMotivational() async {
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

    await _plugin.show(
      DateTime.now().millisecond,
      'Orbit',
      randomMessage,
      details,
    );
  }
}