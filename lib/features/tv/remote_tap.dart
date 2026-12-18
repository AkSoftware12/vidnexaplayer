import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A [GestureDetector] tap that a TV remote can also reach: it takes focus
/// with the arrow keys, and OK / Enter presses it. With a finger it behaves
/// exactly like the plain GestureDetector it replaces (a touch never moves
/// focus), so phone screens look and work the same.
class RemoteTap extends StatelessWidget {
  const RemoteTap({super.key, required this.onTap, required this.child, this.behavior});

  final VoidCallback? onTap;
  final Widget child;
  final HitTestBehavior? behavior;

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      enabled: onTap != null,
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
          onTap?.call();
          return null;
        }),
      },
      child: GestureDetector(onTap: onTap, behavior: behavior, child: child),
    );
  }
}
