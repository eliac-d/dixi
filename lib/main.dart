import 'package:flutter/material.dart';
import 'screens/chat_screen.dart';
import 'screens/overlay_screen.dart';
import 'services/permission_service.dart';
import 'services/background_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PermissionService.requestAll();
  runApp(const OrbitApp());
  
  Future.delayed(const Duration(seconds: 2), () {
    initializeBackgroundService();
  });
}

class OrbitApp extends StatelessWidget {
  const OrbitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF09090B),
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => const ChatScreen(),
        '/overlay': (context) => const OverlayScreen(),
      },
    );
  }
}