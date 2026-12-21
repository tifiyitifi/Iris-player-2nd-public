import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// Marker intent for Space/Enter inside the player surface.
///
/// WHY it exists: the player's shortcuts are dispatched through the GLOBAL
/// [HardwareKeyboard] pipeline, which (in this Flutter version) cannot consume a
/// key — `KeyEventManager` always dispatches the KeyMessage to the focus
/// system afterwards, and a focused widget answers Space/Enter through the
/// framework's `ActivateIntent`. The same press therefore ran the player action
/// AND whichever button happened to hold focus (Space on a focused Stop button
/// stopped playback, Space on the title bar's close button quit the app).
///
/// Mapping Space/Enter to this inert intent turns `ActivateIntent` off inside
/// the player route while leaving the global handler's play/pause untouched.
class PlayerActivateGuardIntent extends Intent {
  const PlayerActivateGuardIntent();
}

/// Swallows [PlayerActivateGuardIntent]; deliberately does nothing.
class _SwallowActivateAction extends Action<PlayerActivateGuardIntent> {
  @override
  Object? invoke(PlayerActivateGuardIntent intent) => null;
}

/// Gives the player surface its own keyboard-focus node.
///
/// WHY (focus follows the pointer): keyboard ownership for `↑/↓` etc. is
/// decided by `ListKeyboardScope.ownsKey`, which looks at the PRIMARY focus —
/// and the queue list grabs that focus on every pointer-down while the player
/// surface had no focus node at all. One click in the list therefore stranded
/// the focus there forever: clicking the picture changed nothing and `↑/↓`
/// kept moving the queue cursor instead of the volume.
///
/// Contract: clicking anywhere in the player makes THIS node the primary
/// focus, so the list scope no longer resolves and the global player handler
/// takes over again. The shell never processes keys itself and never steals
/// focus from a widget inside the player that legitimately holds it (an
/// in-player control or field takes focus before this ancestor Listener runs,
/// because pointer events dispatch leaf-first).
class PlayerFocusShell extends HookWidget {
  const PlayerFocusShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final focusNode = useMemoized(
      () => FocusNode(debugLabel: 'player-surface'),
      const [],
    );
    useEffect(() => () => focusNode.dispose(), const []);

    // Space/Enter are the player's own keys (play/pause, fullscreen). The
    // framework's default map turns them into `ActivateIntent` as well, which
    // activated whatever button or list row held focus. No text field lives in
    // the player route (neither the control/title chrome, the docked playlist
    // nor the files view), so claiming them for the surface cannot break typing
    // — dialogs and popups are separate routes with their own shortcuts.
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.space): PlayerActivateGuardIntent(),
        SingleActivator(LogicalKeyboardKey.enter): PlayerActivateGuardIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter):
            PlayerActivateGuardIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          PlayerActivateGuardIntent: _SwallowActivateAction(),
        },
        child: Focus(
          focusNode: focusNode,
          // Not a stop on the Tab tour — it only exists to be focused by a click
          // (and to be the answer to "which surface owns the keys").
          skipTraversal: true,
          // The node conveys nothing to accessibility clients; the player tree is
          // AXTree-sensitive (engine corruption class), so don't grow it.
          includeSemantics: false,
          child: Listener(
            // translucent: claim the WHOLE player rect even where a descendant
            // (letterbox gap, an inert overlay area) does not hit-test — a click
            // anywhere on the picture must hand the keys over. Children are still
            // hit-tested, so nothing inside the player changes behaviour.
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              final primary = FocusManager.instance.primaryFocus;
              // Already ours (the tap landed on an in-player focusable): keep its
              // focus — requestFocus here would yank it back on every click.
              if (primary != null && primary.ancestors.contains(focusNode)) {
                return;
              }
              focusNode.requestFocus();
            },
            child: child,
          ),
        ),
      ),
    );
  }
}
