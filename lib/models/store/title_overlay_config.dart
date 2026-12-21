import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:iris/l10n/app_localizations.dart';

part 'title_overlay_config.freezed.dart';
part 'title_overlay_config.g.dart';

enum TitleField {
  appIcon,
  battery,
  time,
  queueIndex,
  mediaName,
  ;

  bool get supportedOnDesktop => this != TitleField.battery;
}

@freezed
abstract class TitleOverlayConfig with _$TitleOverlayConfig {
  const factory TitleOverlayConfig({
    @Default(true) bool showAppIcon,
    @Default(true) bool showBattery,
    @Default(true) bool showTime,
    @Default(true) bool showQueueIndex,
    @Default(true) bool showMediaName,
    @Default(20.0) double fontSize,
  }) = _TitleOverlayConfig;

  factory TitleOverlayConfig.fromJson(Map<String, dynamic> json) => _$TitleOverlayConfigFromJson(json);
}

/// The minimal overlay title as it shipped before the media name was hidden
/// by default.
///
/// Only the VISIBILITY flags are the migration's subject: a user who touched
/// just the font size never changed what is displayed.
const TitleOverlayConfig kLegacyMinimalTitleConfig = TitleOverlayConfig(
  showAppIcon: false,
  fontSize: 16,
);

/// Current minimal overlay default: the brief hover over the video shows the
/// indicators but not the media name (the user is watching it already).
const TitleOverlayConfig kDefaultMinimalTitleConfig = TitleOverlayConfig(
  showAppIcon: false,
  showMediaName: false,
  fontSize: 16,
);

/// One-time migration of a stored minimal overlay title.
///
/// The old default showed every field; the new one hides the media name. A
/// stored config whose VISIBILITY flags still equal the old default was never
/// customized and is migrated (font size preserved, since it is not part of
/// "what is displayed"); any changed flag marks the config as user-owned and
/// it is left alone. [alreadyMigrated] makes the decision final: a user who
/// later re-creates the old default on purpose is never migrated again.
({TitleOverlayConfig config, bool migrated}) migrateMinimalTitleConfig({
  required TitleOverlayConfig config,
  required bool alreadyMigrated,
}) {
  if (alreadyMigrated) return (config: config, migrated: true);
  final bool visibilityUnchanged =
      config.showAppIcon == kLegacyMinimalTitleConfig.showAppIcon &&
          config.showBattery == kLegacyMinimalTitleConfig.showBattery &&
          config.showTime == kLegacyMinimalTitleConfig.showTime &&
          config.showQueueIndex == kLegacyMinimalTitleConfig.showQueueIndex &&
          config.showMediaName == kLegacyMinimalTitleConfig.showMediaName;
  if (!visibilityUnchanged) return (config: config, migrated: true);
  return (config: config.copyWith(showMediaName: false), migrated: true);
}

extension TitleFieldLocalization on TitleField {
  String label(AppLocalizations t) {
    switch (this) {
      case TitleField.appIcon:
        return t.title_field_app_icon;
      case TitleField.battery:
        return t.title_field_battery;
      case TitleField.time:
        return t.title_field_time;
      case TitleField.queueIndex:
        return t.title_field_queue_index;
      case TitleField.mediaName:
        return t.title_field_media_name;
    }
  }
}
