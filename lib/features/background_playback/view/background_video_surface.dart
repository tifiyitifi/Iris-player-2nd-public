import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:iris/features/background_playback/engine/background_playback_engine.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/store/app_state.dart' show PlayerBackend;
import 'package:media_kit_video/media_kit_video.dart' as media_kit_video;
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

/// Secondary (副音) video surface - mounted inside the player Stack above the
/// foreground render.
///
/// It is a dumb positioned renderer: [rect] is resolved by the player from
/// `services/bg_surface_layout.dart` (fullscreen / pip / split) and null means
/// "no second picture right now". A null rect still returns an ALL-positioned
/// child (the player Stack contract - see frame_tools_float_panel).
///
/// The surface renders the background engine's raw controllers directly (the
/// foreground [VideoView] never sees this engine), mirroring video_view.dart.
class BackgroundPlaybackVideoSurface extends HookWidget {
  const BackgroundPlaybackVideoSurface({
    super.key,
    this.rect,
    this.backdrop = false,
  });

  /// Target rectangle of the 副音 picture. Null hides the surface.
  final Rect? rect;

  /// Paints an opaque black plate behind the picture. pip / split need it
  /// because the foreground picture paints underneath; fullscreen keeps the
  /// historical letterbox-through look.
  final bool backdrop;

  @override
  Widget build(BuildContext context) {
    final Rect? target = rect;
    if (target == null) {
      return const Positioned.fill(child: _EmptySurface());
    }
    final engine = context.read<BackgroundPlaybackEngine>();
    // The fvp controller is REPLACED on every open (and disposed on unload).
    // This surface used to read it without listening, so it kept rendering a
    // VideoPlayer bound to the disposed controller of the previous track.
    // Selecting it rebuilds exactly when the controller identity changes.
    final fvpController =
        context.select<BackgroundPlaybackEngine, VideoPlayerController?>(
      (e) => e.fvpVideoController,
    );
    final file = engine.file;
    final controller = engine.mediaKitVideoController;

    Widget content = const _EmptySurface();
    bool paintsPicture = false;
    if (file != null &&
        (file.type == ContentType.video || file.type == ContentType.audio)) {
      // The engine can be disposing / swapping backends while this surface is
      // still visible; never dereference a null controller (that red-screens).
      if (engine.backend == PlayerBackend.mediaKit && controller != null) {
        paintsPicture = true;
        content = media_kit_video.Video(
          key: const ValueKey('background_video_surface'),
          controller: controller,
          controls: media_kit_video.NoVideoControls,
          fit: BoxFit.contain,
        );
      } else if (engine.backend == PlayerBackend.fvp) {
        paintsPicture = fvpController != null;
        content = _FvpBackgroundSurface(controller: fvpController);
      }
    }

    return Positioned.fromRect(
      rect: target,
      child: IgnorePointer(
        // The plate exists to keep the foreground picture from showing THROUGH
        // the 副音 window (pip) or behind letterbox bars (split). With no
        // picture to paint it would be a black hole over the video - the
        // degradation must always leave one visible picture (ADR 0035).
        child: backdrop && paintsPicture
            ? ColoredBox(color: Colors.black, child: content)
            : content,
      ),
    );
  }
}

/// The hidden / no-controller placeholder. Keyed so the surface tests can
/// assert the Positioned contract without a native player.
class _EmptySurface extends StatelessWidget {
  const _EmptySurface();

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
        child: SizedBox.shrink(key: ValueKey('background_video_surface_empty')),
      );
}

/// fvp's VideoPlayer needs an explicit sized box; derive it from the decoded
/// frame (fall back to 16:9 before the controller reports dimensions).
class _FvpBackgroundSurface extends StatelessWidget {
  const _FvpBackgroundSurface({required this.controller});

  final VideoPlayerController? controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c == null) return const SizedBox.shrink();
    final size = c.value.size;
    final aspect =
        size.width > 0 && size.height > 0 ? size.width / size.height : 16 / 9;
    return Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: VideoPlayer(c),
      ),
    );
  }
}
