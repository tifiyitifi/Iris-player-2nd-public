import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:iris/features/phone/gesture_guide/controller/gesture_guide_presenter.dart'
    show describeAction;
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/utils/format_duration_human.dart';
import 'package:iris/utils/get_localizations.dart';

/// The three values the region editor writes back for one region.
class GestureRegionSettingsResult {
  const GestureRegionSettingsResult({
    required this.action,
    required this.suppressSingleTapAfterDoubleTap,
    required this.suppressSingleTapSeconds,
  });

  final GestureActionType action;
  final bool suppressSingleTapAfterDoubleTap;
  final int suppressSingleTapSeconds;
}

/// Pure confirm gate: an enabled guard must carry a non-zero window.
@visibleForTesting
bool tapGuardCanConfirm({
  required bool enabled,
  required Duration duration,
}) {
  return !enabled || duration > Duration.zero;
}

/// Opens the per-region settings sheet.
///
/// The double-tap editor additionally offers the "ignore single taps after a
/// double tap" guard with an hours/minutes/seconds wheel. Other intents keep
/// the old immediate pick-one-action list; the guard has no meaning there.
Future<GestureRegionSettingsResult?> showGestureRegionSettingsSheet(
  BuildContext context, {
  required GestureIntent intent,
  required List<GestureActionType> allowedActions,
  required GestureRegion current,
}) {
  if (intent != GestureIntent.doubleTap) {
    return showModalBottomSheet<GestureRegionSettingsResult>(
      context: context,
      builder: (sheetCtx) {
        final t = getLocalizations(sheetCtx);
        return ListView(
          children: [
            for (final action in allowedActions)
              ListTile(
                title: Text(
                  describeAction(GestureAction(type: action), t).label,
                ),
                trailing: current.action.type == action
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(
                  sheetCtx,
                  GestureRegionSettingsResult(
                    action: action,
                    suppressSingleTapAfterDoubleTap:
                        current.suppressSingleTapAfterDoubleTap,
                    suppressSingleTapSeconds: current.suppressSingleTapSeconds,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  return showModalBottomSheet<GestureRegionSettingsResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _DoubleTapRegionSettingsSheet(
      allowedActions: allowedActions,
      current: current,
    ),
  );
}

class _DoubleTapRegionSettingsSheet extends HookWidget {
  const _DoubleTapRegionSettingsSheet({
    required this.allowedActions,
    required this.current,
  });

  final List<GestureActionType> allowedActions;
  final GestureRegion current;

  @override
  Widget build(BuildContext context) {
    final t = getLocalizations(context);
    final selected = useState<GestureActionType>(current.action.type);
    final bool hasAction = selected.value != GestureActionType.none;

    // A stale 0 (imported blob) must not open the sheet in an invalid state.
    final int initialSeconds = current.suppressSingleTapSeconds > 0
        ? current.suppressSingleTapSeconds
        : kDefaultTapGuardSeconds;
    final enabled = useState<bool>(
      current.suppressSingleTapAfterDoubleTap && hasAction,
    );
    final duration = useState<Duration>(
      Duration(
        seconds: initialSeconds.clamp(1, kMaxTapGuardSeconds).toInt(),
      ),
    );

    final bool zeroDuration =
        !tapGuardCanConfirm(enabled: enabled.value, duration: duration.value);

    void selectAction(GestureActionType? value) {
      if (value == null) return;
      selected.value = value;
      if (value == GestureActionType.none) {
        // Nothing to arm: keep the checkbox off so the guide never advertises
        // a lock that the runtime would ignore.
        enabled.value = false;
      }
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.gesture_region_sheet_title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            t.gesture_region_action_section,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          RadioGroup<GestureActionType>(
            groupValue: selected.value,
            onChanged: selectAction,
            child: Column(
              children: [
                for (final action in allowedActions)
                  RadioListTile<GestureActionType>(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      describeAction(GestureAction(type: action), t).label,
                    ),
                    value: action,
                  ),
              ],
            ),
          ),
          if (hasAction) ...[
            const Divider(height: 20),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: enabled.value,
              onChanged: (value) => enabled.value = value ?? false,
              title: Text(t.gesture_region_tap_guard),
              subtitle: enabled.value
                  ? Text(
                      t.gesture_region_tap_guard_hint(
                        formatDurationHuman(duration.value, t),
                      ),
                    )
                  : null,
            ),
            if (enabled.value)
              SizedBox(
                height: 190,
                child: CupertinoTimerPicker(
                  mode: CupertinoTimerPickerMode.hms,
                  initialTimerDuration: duration.value,
                  onTimerDurationChanged: (value) => duration.value = value,
                ),
              ),
            if (zeroDuration)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  t.gesture_region_tap_guard_zero,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(t.cancel),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: zeroDuration
                    ? null
                    : () => Navigator.pop(
                          context,
                          GestureRegionSettingsResult(
                            action: selected.value,
                            suppressSingleTapAfterDoubleTap:
                                enabled.value && hasAction,
                            suppressSingleTapSeconds:
                                duration.value.inSeconds,
                          ),
                        ),
                child: Text(t.gest_confirm),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
