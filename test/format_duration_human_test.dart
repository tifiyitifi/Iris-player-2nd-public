import 'package:flutter_test/flutter_test.dart';
import 'package:iris/l10n/app_localizations_en.dart';
import 'package:iris/l10n/app_localizations_zh.dart';
import 'package:iris/utils/format_duration_human.dart';

void main() {
  test('ten minutes reads as a duration, not a clock', () {
    expect(
      formatDurationHuman(const Duration(minutes: 10), AppLocalizationsZh()),
      '10 分钟',
    );
    expect(
      formatDurationHuman(const Duration(minutes: 10), AppLocalizationsEn()),
      '10 min',
    );
  });

  test('zero-valued units are omitted', () {
    final zh = AppLocalizationsZh();
    expect(formatDurationHuman(const Duration(hours: 1), zh), '1 小时');
    expect(
      formatDurationHuman(const Duration(hours: 1, minutes: 5), zh),
      '1 小时 5 分',
    );
    expect(
      formatDurationHuman(const Duration(hours: 1, seconds: 5), zh),
      '1 小时 5 秒',
    );
    expect(
      formatDurationHuman(const Duration(minutes: 5, seconds: 30), zh),
      '5 分 30 秒',
    );
    expect(formatDurationHuman(const Duration(seconds: 30), zh), '30 秒');
    expect(
      formatDurationHuman(const Duration(hours: 1, minutes: 2, seconds: 3), zh),
      '1 小时 2 分 3 秒',
    );
  });
}
