import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/background_playback/engine/background_playback_engine.dart';
import 'package:iris/features/background_playback/engine/bg_transport_hold.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/models/player.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:provider/provider.dart';

/// True when the shared control surface is currently retargeted to 副音.
///
/// A closed gate always reads as foreground — even against a stale target
/// flag — so deactivation can never leave the transport driving a dead bg.
/// This is the UI target (frame, queue, shuffle): it survives a 作用范围 miss,
/// where the engine may still be operated but must not sound.
bool isBackgroundControlTarget(BuildContext context) {
  return useBackgroundPlaybackStore().state.bgUiTarget;
}

/// True when play/pause belongs to 副音 right now: the pair is audible AND
/// targeted. The UI target alone is not enough - a parked engine must never
/// start from the play button.
bool isBackgroundTransportTarget(BuildContext context) {
  return useBackgroundPlaybackStore().state.bgTransportTarget;
}

/// Publishes one user transport command (play/pause) on the runtime the shared
/// controls actually drive.
///
/// The widgets read [MediaPlayer] from the provider, which
/// [BackgroundTargetMediaScope] retargets to the 副音 engine. Writing
/// `useAppStore().updateAutoPlay` there was wrong twice over (ADR 0017): it left
/// `bgAutoPlay` stale — the next 下一首 re-opened the file with `autoplay: true`,
/// so 副音 resumed by itself after a pause — and it cleared a FOREGROUND
/// preference the command never touched. Every transport surface that can run
/// inside the override must go through this one function.
void setActiveTransportFlag(BuildContext context, {required bool playing}) {
  // An explicit transport command owns the pair again: release the hold a
  // step / frame step raised.
  BgTransportHold.instance.clear();
  if (isBackgroundTransportTarget(context)) {
    useBackgroundPlaybackStore().setPlaying(playing);
    return;
  }
  unawaited(useAppStore().updateAutoPlay(playing));
}

/// Prepares a frame step on the 副音 engine: flip its transport off through the
/// one store entry (so the declarative autoplay sync pauses instead of
/// resuming) and hold the fg↔bg mirror, because that pause is not a user pause.
Future<void> _prepareBgFrameStep() async {
  BgTransportHold.instance.raise();
  useBackgroundPlaybackStore().setPlaying(false);
}

/// Resolves the player the shared controls should drive right now.
///
/// Foreground = the nearest `Provider<MediaPlayer>` (today's behavior,
/// untouched). Background = only while the pair is AUDIBLE and targeted
/// ([BackgroundPlaybackState.bgTransportTarget]): the secondary engine bridged
/// through [BackgroundPlaybackEngine.asMediaPlayer], clamped to the published
/// seek ceiling (仅当前 + 高同步 bound; null = free seek). A parked pair keeps
/// the foreground player - the engine may jump, but no transport may start it.
/// The keyboard hook lives ABOVE the subtree provider override, so it calls
/// this instead of reading [MediaPlayer] directly.
MediaPlayer resolveActivePlayer(BuildContext context) {
  final s = useBackgroundPlaybackStore().state;
  if (s.bgTransportTarget) {
    final engine = context.read<BackgroundPlaybackEngine>();
    return engine.asMediaPlayer(
      seekFloorMs: s.bgSeekFloorLocalMs,
      seekCeilingMs: s.bgSeekCeilingLocalMs,
      beforeFrameStep: _prepareBgFrameStep,
    );
  }
  return context.read<MediaPlayer>();
}

/// Wraps one layer of the player Stack (gesture/controls overlays). While the
/// 副音 engine may take the TRANSPORT it overrides [MediaPlayer] for its
/// subtree with the secondary engine's snapshot, so every existing control
/// widget (slider, play/pause, seek gestures, …) re-targets without
/// modification; otherwise the subtree keeps the foreground provider
/// untouched.
///
/// The parked projection is deliberately NOT published here: it is
/// slider-local (`useBgProjectedSliderView`). A shared override would hand
/// the gestures, the jump dialog and the subtitle/audio menus a view whose
/// seek only previews and whose capability stubs are the engine's - while the
/// user is watching the foreground.
class BackgroundTargetMediaScope extends HookWidget {
  const BackgroundTargetMediaScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bg = useBackgroundPlaybackStore();
    final isBgTarget =
        bg.select(context, (s) => s.bgTransportTarget);
    if (!isBgTarget) return child;
    final engine = context.read<BackgroundPlaybackEngine>();
    final floor = bg.select(context, (s) => s.bgSeekFloorLocalMs);
    final ceiling = bg.select(context, (s) => s.bgSeekCeilingLocalMs);
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) => Provider<MediaPlayer>.value(
        value: engine.asMediaPlayer(
          seekFloorMs: floor,
          seekCeilingMs: ceiling,
          beforeFrameStep: _prepareBgFrameStep,
        ),
        child: child,
      ),
    );
  }
}

