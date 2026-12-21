# Decisions - background playback

Append-only. A reversed decision keeps its text and gains a `Superseded by`
line. Rule ids and decision numbers are never reused.

| ID | Decision | Status |
| --- | --- | --- |
| [0001](0001-second-independent-engine.md) | Sub Audio runs in a second, independent engine | accepted |
| [0002](0002-candidate-pool-is-the-reserved-tag-view.md) | The candidate pool is the reserved tag view, and it is never VM-merged | superseded by 0025 (no-VM-merge stands) |
| [0003](0003-retire-source-rules-and-tag-sources.md) | Retire the source-rule subsystem and the tag scenario sources | accepted |
| [0004](0004-bounded-key-anchored-window.md) | The runtime queue is a bounded, key-anchored window | accepted |
| [0005](0005-store-never-touches-a-player.md) | The store never touches a player | accepted |
| [0006](0006-gate-feature-and-resource-are-separate.md) | Gate, feature switch and resource ownership are separate axes | accepted |
| [0007](0007-follow-the-foreground-only.md) | Sub Audio follows the foreground; it never drives an episode skip | accepted |
| [0008](0008-overlap-resolves-by-activation-order.md) | Overlapping segments resolve by activation order | accepted |
| [0009](0009-position-and-binding-are-decoupled.md) | Position and binding are decoupled | accepted |
| [0010](0010-p-is-a-pure-alignment-handle.md) | P is a pure alignment offset handle | accepted |
| [0011](0011-shuffle-is-local.md) | Shuffle for the Sub Audio pool is local | superseded by 0033 (the 副音 workspace owns its order) |
| [0012](0012-anchor-from-the-real-durations.md) | Alignment anchors come from the two real durations | accepted |
| [0013](0013-progress-lock-has-two-axes.md) | Progress lock has two axes | accepted |
| [0014](0014-queue-end-re-activates.md) | A real queue end re-activates; it does not replay | accepted |
| [0015](0015-fake-cut-pauses-under-every-scope.md) | A fake cut pauses Sub Audio under every scope | accepted |
| [0016](0016-migrations-are-reentrant-and-rethrow.md) | Migrations are reentrant and rethrow failures | accepted |
| [0017](0017-completion-and-step-ownership.md) | A completed background master releases the foreground; a user step has one entry | accepted |
| [0018](0018-transport-ownership-and-open-settle.md) | The pair's transport has one owner, and a real command always lands | accepted |
| [0019](0019-probe-writeback-and-superseded-opens.md) | A probe write-back reaches the timeline; a refusal supersedes | accepted |
| [0020](0020-editor-draws-the-file-it-names.md) | The editor draws and measures the media it actually names | accepted |
| [0021](0021-switch-direction-and-refresh-anchor.md) | A switch keeps its direction, a refresh keeps its track | accepted |
| [0022](0022-a-step-reports-the-landing-it-can-take.md) | A strict step reports the landing the seek can take | accepted |
| [0023](0023-a-tail-exact-step-stays-in-the-burst.md) | A tail exact step stays in the burst | accepted |
| [0024](0024-secondary-seeks-and-steps-ride-the-foreground-path.md) | Secondary seeks and steps ride the foreground's path | accepted |
| [0025](0025-the-sub-audio-workspace-owns-sources.md) | The Sub Audio workspace owns scenario sources | accepted |
| [0026](0026-the-queue-is-the-background-scenarios-page.md) | The Sub Audio queue is the background scenario's resolved page | accepted |
| [0027](0027-the-provider-owns-the-sub-audio-position.md) | The playback provider owns the Sub Audio scenario position; the store owns the window | superseded by 0043 (the store+pool runtime owns the queue; position booking is an explicit helper) |
| [0028](0028-sync-happens-on-events.md) | Sync happens on events; a tick only detects a stall | accepted |
| [0029](0029-the-landing-honours-the-lists-cycle.md) | The landing honours the Sub Audio list's own cycle | accepted |
| [0030](0030-the-control-target-splits.md) | The control target splits into a UI target and a transport target | accepted |
| [0031](0031-the-parked-slider-shows-the-projection.md) | The parked slider shows the projection | superseded by 0032 (the projected axis and its one-shot commit stand) |
| [0032](0032-the-parked-projection-is-slider-local.md) | The parked projection is slider-local | accepted |
| [0033](0033-the-sub-audio-source-set-is-an-explicit-mode.md) | The Sub Audio source set is an explicit mode | superseded by 0042 (the read-path trigger only; the modes/rows contract stands) |
| [0034](0034-two-scenario-plays-and-one-scheduler.md) | Two scenario plays and one scheduler | accepted |
| [0035](0035-pip-and-split-are-real-layouts.md) | Pip and split are real layouts | accepted |
| [0036](0036-a-preview-row-plays-on-the-addressed-instance.md) | A preview row plays on the instance that owns the preview | accepted |
| [0037](0037-a-step-keeps-the-seek-window.md) | A step keeps the seek window, and an unknown duration is not zero | accepted |
| [0038](0038-the-shuffle-mirror-is-adopted-once.md) | The shuffle mirror is adopted once, by a marker | accepted |
| [0039](0039-the-projected-slider-returns-the-thumb.md) | The projected slider hands the thumb back after a commit | accepted |
| [0040](0040-shared-surfaces-keep-the-contract.md) | Shared surfaces keep the instance's contract | accepted |
| [0041](0041-surface-changes-reach-the-runtime-and-one-picture-action.md) | Surface changes reach the runtime, and one picture action serves every surface | accepted |
| [0042](0042-source-sync-is-an-explicit-event.md) | Source sync runs on explicit events, never in a resolve read path | accepted |
| [0043](0043-the-sub-audio-runtime-owns-its-queue.md) | The Sub Audio runtime owns its queue; retire the provider/feed shell | accepted |
| [0044](0044-controls-stay-with-the-video-by-default.md) | The controls stay with the video when Sub Audio starts | accepted || [0045](0045-the-loop-phases-from-its-own-head-and-a-scrub-never-resyncs.md) | A looping file phases from its own head, and a scrub never resyncs | accepted |
| [0046](0046-a-one-time-marker-is-retired-by-the-first-explicit-choice.md) | A one-time marker is retired by the first explicit choice | accepted |
| [0047](0047-an-explicit-release-drops-the-resident-engine.md) | An explicit release drops the resident engine | accepted |
| [0048](0048-shared-surfaces-dispatch-to-the-addressed-instance.md) | Shared surfaces dispatch to the addressed instance | accepted |
| [0049](0049-a-sub-audio-search-plays-on-the-sub-audio-instance.md) | A Sub Audio search plays on the Sub Audio instance | accepted |
| [0050](0050-the-source-mode-owns-the-reserved-tag-row.md) | The source mode owns the reserved tag row | accepted |
| [0051](0051-a-projected-dial-previews-every-live-tick.md) | A projected dial previews every live tick | accepted |
| [0052](0052-a-mode-change-removes-its-rows-in-one-transaction.md) | A mode change removes its rows in one transaction | accepted |
| [0053](0053-the-transport-hold-follows-the-landed-move.md) | The transport hold follows the landed move | accepted |
| [0054](0054-a-sub-audio-browse-file-row-plays-on-the-sub-audio-runtime.md) | A Sub Audio browse file row plays on the Sub Audio runtime | accepted |
| [0055](0055-a-duplicated-file-is-identified-by-its-occurrence.md) | A duplicated file is identified by its occurrence | accepted |
| [0056](0056-a-refused-projected-commit-drops-its-preview.md) | A refused projected commit drops its preview | accepted |
| [0057](0057-a-projected-scrub-never-drives-the-foreground-transport.md) | A projected scrub never drives the foreground transport | accepted |
