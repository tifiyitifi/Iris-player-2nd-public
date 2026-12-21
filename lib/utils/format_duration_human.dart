import 'package:iris/l10n/app_localizations.dart';

/// Human duration for prose and badges: `10 分钟`, `1 小时 5 分`, `30 秒`.
///
/// Deliberately not `formatDurationHms`: `mm:ss` is the media-timeline shape
/// and reads as a clock time inside a sentence ("after 10:00" = ten o'clock).
/// Units come from ARB messages, so no caller concatenates translated
/// fragments; zero-valued units are omitted.
String formatDurationHuman(Duration duration, AppLocalizations t) {
  final d = duration.isNegative ? -duration : duration;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  if (h > 0 && m > 0 && s > 0) return t.duration_hms('$h', '$m', '$s');
  if (h > 0 && m > 0) return t.duration_hm('$h', '$m');
  if (h > 0 && s > 0) return t.duration_hs('$h', '$s');
  if (h > 0) return t.duration_h('$h');
  if (m > 0 && s > 0) return t.duration_ms('$m', '$s');
  if (m > 0) return t.duration_m('$m');
  return t.duration_s('$s');
}
