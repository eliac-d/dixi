import 'package:flutter/material.dart';
import 'screens/assistant_sheet.dart';
import 'screens/chat_screen.dart';
import 'screens/login_screen.dart';
import 'screens/overlay_screen.dart';
import 'services/auth_service.dart';
import 'services/permission_service.dart';
import 'services/voice_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final route = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
  if (route != '/assistant') {
    await PermissionService.requestAll();
    VoiceService.prepareModel();
  }
  runApp(OrbitApp(initialRoute: route));
}

@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: OverlayScreen(),
    ),
  );
}

class OrbitApp extends StatelessWidget {
  final String initialRoute;

  const OrbitApp({super.key, required this.initialRoute});

  @override
  Widget build(BuildContext context) {
    if (initialRoute == '/assistant') {
      return MaterialApp(
        title: 'Orbit',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.transparent,
          canvasColor: Colors.transparent,
        ),
        home: const AssistantSheet(),
      );
    }

    return MaterialApp(
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF09090B),
      ),
      home: const AuthGate(),
      routes: {
        '/overlay': (context) => const OverlayScreen(),
      },
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool? _isAuthenticated;

  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    final ok = await AuthService.isAuthenticated();
    if (mounted) {
      setState(() => _isAuthenticated = ok);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isAuthenticated == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF09090B),
        body: Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
      );
    }
    return _isAuthenticated!
        ? const ChatScreen()
        : LoginScreen(
            onAuthenticated: () => setState(() => _isAuthenticated = true),
          );
  }
}
