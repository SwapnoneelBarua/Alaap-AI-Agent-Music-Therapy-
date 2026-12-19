import 'package:material_ui/material_ui.dart';

import 'services/app_state.dart';

/// Makes the shared [AlaapController] available to every screen.
class AlaapScope extends InheritedNotifier<AlaapController> {
  const AlaapScope({super.key, required AlaapController controller, required super.child})
    : super(notifier: controller);

  static AlaapController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AlaapScope>();
    assert(scope != null, 'AlaapScope is missing above this widget.');
    return scope!.notifier!;
  }

  static AlaapController read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AlaapScope>();
    assert(scope != null, 'AlaapScope is missing above this widget.');
    return scope!.notifier!;
  }
}
