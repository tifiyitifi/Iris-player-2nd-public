# Gravity orientation - requirements

One EARS requirement per sentence. The register that holds them is `rules.md`.

## Switch

- THE SYSTEM SHALL offer one persisted switch, `app.followGravityOrientation`,
  whose default is ON.
- WHEN the switch is OFF, THE SYSTEM SHALL keep the pre-existing orientation
  requests unchanged.
- WHEN the switch is ON, THE SYSTEM SHALL ignore the system rotation lock and
  follow the device sensor.

## Mapping

- WHEN the switch is ON and the mode is `device`, THE SYSTEM SHALL request the
  full sensor mode.
- WHEN the switch is ON and the mode is `landscape`, THE SYSTEM SHALL request
  the sensor landscape mode.
- WHEN the switch is ON and the mode is `portrait`, THE SYSTEM SHALL request the
  sensor portrait mode.
- WHEN the switch is OFF and the mode is `device`, THE SYSTEM SHALL defer to the
  operating system (no preferred orientation).
- WHEN the switch is OFF and the mode is `landscape` or `portrait`, THE SYSTEM
  SHALL request that axis through Flutter's `SystemChrome`.

## Entries

- THE SYSTEM SHALL offer the switch in Settings -> Play on Android.
- THE SYSTEM SHALL offer the same switch in the player's picture adjustment
  panel on mobile.
- THE SYSTEM SHALL NOT offer the switch on desktop.

## Panel lifetime

- THE SYSTEM SHALL treat the panel's gravity row as a global preference, not a
  session adjustment.
- WHEN the panel resets the picture adjustment, THE SYSTEM SHALL leave the
  gravity switch unchanged.

## Platform

- THE SYSTEM SHALL apply sensor modes on Android only.
- THE SYSTEM SHALL keep the setting out of desktop imports.
- IF the Android activity cannot apply the request, THEN THE SYSTEM SHALL keep
  running with the current orientation rather than fail.
