import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionService {
  static Future<void> requestAll() async {
    await [
      Permission.microphone,
      Permission.notification,
      Permission.camera,
      Permission.contacts,
      Permission.phone,
    ].request();
  }

  static Future<bool> hasMicrophone() async => Permission.microphone.isGranted;

  static Future<bool> ensureMicrophone() async {
    if (await Permission.microphone.isGranted) return true;
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  static Future<bool> ensureOverlay() async {
    if (await FlutterOverlayWindow.isPermissionGranted()) return true;
    final granted = await FlutterOverlayWindow.requestPermission();
    return granted == true;
  }

  static Future<bool> ensureCamera() async {
    if (await Permission.camera.isGranted) return true;
    final status = await Permission.camera.request();
    return status.isGranted;
  }

  static Future<bool> ensureContacts() async {
    if (await Permission.contacts.isGranted) return true;
    final status = await Permission.contacts.request();
    return status.isGranted;
  }

  static Future<bool> ensureCallPhone() async {
    if (await Permission.phone.isGranted) return true;
    final status = await Permission.phone.request();
    return status.isGranted;
  }
}