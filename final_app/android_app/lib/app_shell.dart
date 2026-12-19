import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'screens/home_screen.dart';
import 'screens/sensors_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/therapy_screen.dart';
import 'services/app_state.dart';

/// Four-tab shell: Home, Therapy, Sensors & insights, Settings & privacy.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _tab = 0;
  bool _syncedOnce = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_syncedOnce) {
      _syncedOnce = true;
      final controller = AlaapScope.read(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller.setSensorsTabVisible(_tab == 2);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = AlaapScope.read(context);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        controller.suspendSensors();
        break;
      case AppLifecycleState.resumed:
        controller.resumeSensors();
        break;
    }
  }

  void _selectTab(int index) {
    if (index == _tab) return;
    setState(() => _tab = index);
    final controller = AlaapScope.read(context);
    controller.setSensorsTabVisible(index == 2);
  }

  Future<void> _startTherapy() async {
    final controller = AlaapScope.read(context);
    if (controller.phase == SessionPhase.complete) {
      await controller.endSession();
    }
    if (!mounted) return;
    _selectTab(1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          HomeScreen(
            onStartTherapy: _startTherapy,
            onOpenSettings: () => _selectTab(3),
          ),
          const TherapyScreen(),
          const SensorsScreen(),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _selectTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon: Icon(Icons.chat_bubble_rounded),
            label: 'Therapy',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: 'Insights',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
