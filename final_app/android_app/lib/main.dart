import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'app_shell.dart';
import 'screens/onboarding_screen.dart';
import 'services/app_state.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AlaapApp());
}

class AlaapApp extends StatefulWidget {
  const AlaapApp({super.key});

  @override
  State<AlaapApp> createState() => _AlaapAppState();
}

class _AlaapAppState extends State<AlaapApp> {
  late final AlaapController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AlaapController();
    unawaited(_controller.initialize());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ThemeMode _themeMode() {
    return switch (_controller.settings.themeMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Alaap',
          debugShowCheckedModeBanner: false,
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          themeMode: _themeMode(),
          home: AlaapScope(
            controller: _controller,
            child: !_controller.initialized
                ? const Scaffold(body: Center(child: CircularProgressIndicator()))
                : _controller.settings.onboardingSeen
                  ? const AppShell()
                  : const OnboardingScreen(),
          ),
        );
      },
    );
  }
}
