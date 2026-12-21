# 0009 - An armed tap lock follows the live guard configuration

- Status: accepted
- Date: 2026-12-19
- Extends: 0002, 0003

## Context

A confirmed double tap arms a per-region single-tap lock for a time window
(0002/0003). `TapSuppressionWindow.clear()` existed for "the configuration
changed" but was never called: disabling the guard, moving the region or
switching the profile left the old rect swallowing taps until the window
expired on its own.

## Decision

The gesture hook derives a value signature of the guard-relevant layout
(region rect, action, guard flag, window) and clears the armed locks whenever
it changes. An ordinary rebuild (same values, new map instance) keeps them.
