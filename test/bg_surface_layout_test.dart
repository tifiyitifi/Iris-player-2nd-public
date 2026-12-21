import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/bg_pip_anchor.dart';
import 'package:iris/features/background_playback/model/enum/bg_split_axis.dart';
import 'package:iris/features/background_playback/model/enum/bg_video_layout.dart';
import 'package:iris/features/background_playback/services/bg_surface_layout.dart';

void main() {
  const area = Size(400, 300);
  const natural = Rect.fromLTWH(10, 20, 200, 100);

  BgSurfaceLayout resolve({
    BgVideoLayout layout = BgVideoLayout.fullscreen,
    bool secondPane = true,
    bool fgPicture = true,
    bool bgPicture = true,
    BgPipAnchor anchor = BgPipAnchor.bottomRight,
    int pipSize = 30,
    BgSplitAxis axis = BgSplitAxis.horizontal,
    int splitPrimary = 70,
    Size size = area,
    Rect fg = natural,
    BoxFit fit = BoxFit.contain,
  }) =>
      resolveBgSurfaceLayout(
        area: size,
        naturalForeground: fg,
        naturalFit: fit,
        layout: layout,
        secondPane: secondPane,
        foregroundHasPicture: fgPicture,
        backgroundHasPicture: bgPicture,
        pipAnchor: anchor,
        pipSizePercent: pipSize,
        splitAxis: axis,
        splitPrimaryPercent: splitPrimary,
      );

  group('fullscreen is the historical baseline', () {
    test('keeps the foreground rect and fit, 副音 fills the area', () {
      final g = resolve(fit: BoxFit.none);
      expect(g.foreground, natural);
      expect(g.foregroundFit, BoxFit.none);
      expect(g.background, Offset.zero & area);
    });

    test('no second pane means no 副音 rect', () {
      final g = resolve(secondPane: false);
      expect(g.foreground, natural);
      expect(g.background, isNull);
    });

    test('the picture type never changes the fullscreen geometry', () {
      expect(resolve(bgPicture: false), resolve());
      expect(resolve(fgPicture: false), resolve());
    });
  });

  group('pip', () {
    const w = 120.0; // 400 * 30%
    const h = 90.0; // 300 * 30%
    const inset = 8.0; // clamp(300 * 2%, 8, 24)

    test('anchors the window in all nine cells', () {
      Rect at(BgPipAnchor a) =>
          resolve(layout: BgVideoLayout.pip, anchor: a).background!;
      expect(at(BgPipAnchor.topLeft), const Rect.fromLTWH(inset, inset, w, h));
      expect(at(BgPipAnchor.topCenter),
          const Rect.fromLTWH((400 - w) / 2, inset, w, h));
      expect(at(BgPipAnchor.topRight),
          const Rect.fromLTWH(400 - w - inset, inset, w, h));
      expect(at(BgPipAnchor.centerLeft),
          const Rect.fromLTWH(inset, (300 - h) / 2, w, h));
      expect(at(BgPipAnchor.center),
          const Rect.fromLTWH((400 - w) / 2, (300 - h) / 2, w, h));
      expect(at(BgPipAnchor.centerRight),
          const Rect.fromLTWH(400 - w - inset, (300 - h) / 2, w, h));
      expect(at(BgPipAnchor.bottomLeft),
          const Rect.fromLTWH(inset, 300 - h - inset, w, h));
      expect(at(BgPipAnchor.bottomCenter),
          const Rect.fromLTWH((400 - w) / 2, 300 - h - inset, w, h));
      expect(at(BgPipAnchor.bottomRight),
          const Rect.fromLTWH(400 - w - inset, 300 - h - inset, w, h));
    });

    test('the foreground keeps its own geometry', () {
      final g = resolve(layout: BgVideoLayout.pip, fit: BoxFit.none);
      expect(g.foreground, natural);
      expect(g.foregroundFit, BoxFit.none);
    });

    test('the size is clamped to the supported range', () {
      // 5% -> 15%: 60 x 45.
      expect(
        resolve(layout: BgVideoLayout.pip, pipSize: 5).background,
        const Rect.fromLTWH(400 - 60 - inset, 300 - 45 - inset, 60, 45),
      );
      // 99% -> 50%: 200 x 150.
      expect(
        resolve(layout: BgVideoLayout.pip, pipSize: 99).background,
        const Rect.fromLTWH(400 - 200 - inset, 300 - 150 - inset, 200, 150),
      );
    });
  });

  group('split', () {
    test('horizontal puts the foreground left and 副音 right', () {
      final g = resolve(layout: BgVideoLayout.split);
      const usable = 400.0 - kBgSurfaceGap;
      final primary = usable * 0.70;
      expect(g.foreground, Rect.fromLTWH(0, 0, primary, 300));
      expect(g.foregroundFit, BoxFit.contain);
      expect(g.background,
          Rect.fromLTWH(primary + kBgSurfaceGap, 0, usable - primary, 300));
    });

    test('vertical stacks the foreground on top', () {
      final g = resolve(
        layout: BgVideoLayout.split,
        axis: BgSplitAxis.vertical,
      );
      const usable = 300.0 - kBgSurfaceGap;
      final primary = usable * 0.70;
      expect(g.foreground, Rect.fromLTWH(0, 0, 400, primary));
      expect(g.background,
          Rect.fromLTWH(0, primary + kBgSurfaceGap, 400, usable - primary));
    });

    test('the primary share is clamped to the supported range', () {
      final g = resolve(layout: BgVideoLayout.split, splitPrimary: 10);
      const usable = 400.0 - kBgSurfaceGap;
      expect(g.foreground.width, usable * 0.30);
    });

    test('the panes never overlap and always tile the axis', () {
      for (final p in [30, 50, 80]) {
        final g = resolve(layout: BgVideoLayout.split, splitPrimary: p);
        expect(g.foreground.right + kBgSurfaceGap, g.background!.left);
        expect(g.background!.right, 400);
        expect(g.foreground.height, 300);
        expect(g.background!.height, 300);
      }
    });
  });

  group('degradation', () {
    test('no 副音 picture means no black window', () {
      for (final layout in [BgVideoLayout.pip, BgVideoLayout.split]) {
        final g = resolve(layout: layout, bgPicture: false);
        expect(g.background, isNull, reason: '$layout');
        expect(g.foreground, natural);
      }
    });

    test('no foreground picture (audio cover) keeps 副音 full-area', () {
      for (final layout in [BgVideoLayout.pip, BgVideoLayout.split]) {
        final g = resolve(layout: layout, fgPicture: false);
        expect(g.background, Offset.zero & area, reason: '$layout');
        expect(g.foreground, natural);
      }
    });

    test('a tiny area keeps 副音 full-area', () {
      for (final layout in [BgVideoLayout.pip, BgVideoLayout.split]) {
        final g = resolve(
          layout: layout,
          size: const Size(100, 80),
          fg: const Rect.fromLTWH(0, 0, 100, 80),
        );
        expect(g.background, const Rect.fromLTWH(0, 0, 100, 80));
      }
    });

    test('a zero area never produces a NaN rect', () {
      final g = resolve(layout: BgVideoLayout.split, size: Size.zero);
      expect(g.foreground.isFinite, isTrue);
      expect(g.background == null || g.background!.isFinite, isTrue);
    });
  });
}
