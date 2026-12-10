import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionService {
  static Future<void> requestAll() async {
    await [Permission.microphone, Permission.notification].request();
  }

  static Future<bool> hasMicrophone() async {
    return Permission.microphone.isGranted;
  }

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
}
