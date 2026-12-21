import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:iris/features/background_playback/model/domain/media_ratio.dart';
import 'package:iris/features/background_playback/model/domain/segment_edit_draft.dart';
import 'package:iris/features/background_playback/model/enum/align_ring_assignment.dart';
import 'package:iris/features/background_playback/model/enum/bg_align_default.dart';
import 'package:iris/features/background_playback/model/enum/bg_align_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_apply_scope.dart';
import 'package:iris/features/background_playback/model/enum/bg_cross_action.dart';
import 'package:iris/features/background_playback/model/enum/bg_exhausted_action.dart';
import 'package:iris/features/background_playback/model/enum/bg_gate_stop_behavior.dart';
import 'package:iris/features/background_playback/model/enum/bg_pip_anchor.dart';
import 'package:iris/features/background_playback/model/enum/bg_quick_bar_align.dart';
import 'package:iris/features/background_playback/model/enum/bg_quick_panel.dart';
import 'package:iris/features/background_playback/model/enum/bg_queue_sync_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_reactivate_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_seek_link.dart';
import 'package:iris/features/background_playback/model/enum/bg_split_axis.dart';
import 'package:iris/features/background_playback/model/enum/bg_step_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_sticky_consume.dart';
import 'package:iris/features/background_playback/model/enum/bg_video_layout.dart';
import 'package:iris/features/background_playback/model/enum/bg_vm_scope_mode.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';
import 'package:iris/features/background_playback/model/enum/ratio_scope.dart';
import 'package:iris/features/background_playback/resolver/vm_tiled_plan.dart';
import 'package:iris/features/background_playback/services/background_alignment.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;

part 'background_playback_state.freezed.dart';
part 'background_playback_state.g.dart';

/// Persistent state of the 副音播放 (background playback) subsystem.
///
/// Split persistence:
/// - Session-only (excluded from JSON): [enabled], [controlTarget],
///   [currentIndex], [bgAutoPlay], [bgPanelVisible], [bgOutOfScope],
///   [bgQueueEnded] — the subsystem never auto-starts on a cold launch; the
///   user starts it from the More menu, and its queue/preferences survive for
///   the next session.
/// - Persisted: queue + two volume-ratio tracks (fg/bg percent, each with an
///   independent mute) + rate/shuffle/repeat + show-video + video layout.
@freezed
abstract class BackgroundPlaybackState with _$BackgroundPlaybackState {
  const BackgroundPlaybackState._();

  /// The global fg/bg ratio pair — the fallback every media without its own
  /// `bg.ratioItem.*` override resolves to (sub_media §5.5).
  MediaRatio get globalRatio =>
      MediaRatio(fgPercent: fgVolumePercent, bgPercent: bgVolumePercent);

  /// Whether the pair is actually IN EFFECT right now — the single predicate
  /// every "副音 is in use" reader must share.
  ///
  /// Besides the subsystem flag and the open user gate, three SESSION states
  /// make the pair inactive without touching the user's routing preference:
  /// - [bgOutOfScope]: the current foreground media is outside the run's
  ///   作用范围 (仅当前 left its anchor, 智能 met a media without a pairing, or
  ///   the user closed 副音 for it). Written ONLY by the runtime scope observer.
  /// - [bgExhausted]: the stopRestoreFg terminal state — 副音 is stopped for
  ///   good and the foreground must play un-ducked.
  /// - [bgQueueEnded]: the run walked off the end of its queue under
  ///   `Repeat.none`; nothing is left to sound, so the controls belong to the
  ///   video again until the queue is moved.
  ///
  /// They are session-only and never persisted: a relaunch starts clean.
  bool get bgPairInEffect =>
      enabled && gateOpen && !bgOutOfScope && !bgExhausted && !bgQueueEnded;

  /// Whether the pair can be addressed at all (routing rows, target switches):
  /// the subsystem is on, the gate is open and the run is not parked for good.
  /// Independent of which runtime is targeted and of audibility - a parked
  /// pair is still addressable, it just must not sound. 虚拟剪播 suspension is
  /// a separate fact every consumer ANDs in itself.
  bool get bgAddressable => enabled && gateOpen && !bgExhausted;

  /// Whether the shared controls ADDRESS the 副音 runtime right now (the blue
  /// frame, the queue panel, shuffle, prev/next, the keyboard target).
  ///
  /// Deliberately WEAKER than [bgPairInEffect]: a pair that is out of 作用范围
  /// or walked off its queue is still addressable - the engine may jump, it
  /// just must never sound - so the user keeps operating the queue and the
  /// projected slider there. The terminal stopRestoreFg state and a closed gate
  /// still hand the controls back, exactly like before.
  bool get bgUiTarget =>
      bgAddressable && controlTarget == ControlTarget.background;

  /// Whether the 副音 engine may take the TRANSPORT (play/pause, step) right
  /// now: the pair is audible AND targeted. This is the only predicate a
  /// transport route may test - a parked engine must never start from the play
  /// button.
  bool get bgTransportTarget =>
      bgPairInEffect && controlTarget == ControlTarget.background;

  /// Whether the video surface may show the 副音 picture right now (the pair
  /// must be audible, over the display target).
  bool get bgOwnsDisplay =>
      bgPairInEffect && displayTarget == ControlTarget.background;

  /// Whether the picture row reads as "the 副音 picture is shown": fullscreen
  /// follows the display target, pip/split follow [showBgVideo] (the
  /// foreground picture never leaves, so the display target is irrelevant).
  bool get bgPictureShown => bgVideoLayout == BgVideoLayout.fullscreen
      ? displayTarget == ControlTarget.background
      : showBgVideo;

  const factory BackgroundPlaybackState({
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool enabled,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(ControlTarget.foreground)
    ControlTarget controlTarget,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(-1)
    int currentIndex,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool bgAutoPlay,

    /// Whether the user-level gate permits 副音 to play against the current
    /// foreground. Opened by a gate press or a fresh armed launch; closed by an
    /// explicit stop (quick-bar gate OFF / the bg stop button). While closed the
    /// scope observer never auto-resumes or auto-starts 副音 — across every
    /// scope — until the user opens the gate again. Distinct from [bgAutoPlay],
    /// which a scope pause or the play/pause transport may toggle without
    /// touching the user's stop intent. Session-only.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool gateOpen,

    /// Float-panel collapse state (pill). Session-only: hidden ≠ closed —
    /// the subsystem keeps playing; the pill / panel is restored via the More
    /// menu or a control-bar show.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(true)
    bool bgPanelVisible,

    /// Layout of the 副音 video surface (see `services/bg_surface_layout.dart`).
    @Default(BgVideoLayout.fullscreen) BgVideoLayout bgVideoLayout,

    /// Where the pip window sits when [bgVideoLayout] is `pip`.
    @Default(BgPipAnchor.bottomRight) BgPipAnchor bgPipAnchor,

    /// Pip window size as a percent of the player area, per axis.
    @Default(30) int bgPipSizePercent,

    /// Orientation of the split when [bgVideoLayout] is `split`.
    @Default(BgSplitAxis.horizontal) BgSplitAxis bgSplitAxis,

    /// Percent of the usable axis taken by the foreground pane in a split.
    @Default(70) int bgSplitPrimaryPercent,

    /// Foreground ↔ 副音 linkage (D 节): when the foreground switches media,
    /// re-resolve the mapping of the NEW foreground file at its current
    /// position (default OFF — 副音 plays on untouched; it never stops or
    /// restarts because of a foreground change).
    @Default(false) bool bgFollowsFgSwitch,

    /// Locks the natural-playback rate of 副音 to the foreground app rate
    /// (default ON). Mapped segments override the rate with their own
    /// alignment math regardless of this flag.
    @Default(true) bool bgRateLock,

    /// Allows the same physical file to play in both runtimes at once
    /// (default OFF = double-play guard ON). Code-level skip in launch/step;
    /// exposed as a meta row only.
    @Default(false) bool allowSameFgBgFile,

    /// Mapping timeline switches (E 节).
    ///
    /// [mappingEnabled]: use the current foreground file's saved timeline
    /// ("自动使用已保存的映射"). Defaults ON: a media with a saved timeline
    /// auto-applies it. Turning it off makes 副音 ignore every saved timeline
    /// and play naturally. Persisted as the `bg.useSavedMapping` AUX row.
    /// [ignoreNoBg]: treat `silence` segments as gaps (natural 副音) instead.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(true)
    bool mappingEnabled,
    @Default(false) bool ignoreNoBg,

    /// ── A-中心-B 段编辑器 (session-only) ──
    ///
    /// While [segmentEditMode] is on, the A-B editor owns the current fg/bg
    /// pair: transport is frozen (prev/next blocked, end-of-media pauses
    /// instead of advancing) and [segmentEditDraft] carries the span being
    /// adjusted. Neither field is persisted — the editor is a live session.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool segmentEditMode,
    @JsonKey(includeToJson: false, includeFromJson: false)
    SegmentEditDraft? segmentEditDraft,

    /// Session: the A-B editor was opened from the mapping manager, so its
    /// Save writes into the session staging draft instead of the database
    /// (the manager's explicit Apply commits it later). Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool segmentEditStageOnly,

    /// Session: active mapped-file override (non-null while a playMedia
    /// segment is driving 副音 instead of the natural queue).
    @JsonKey(includeToJson: false, includeFromJson: false) FileItem? mappedFile,

    /// Session: natural-next advance latch (see [mappedExitAdvanced]).
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool mappedExitAdvanced,

    /// Session: a `silence` mapping segment is holding 副音 paused (distinct
    /// from the user pausing the engine manually).
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool mappedSilenceOn,

    /// Session: one-shot engine seek request while a mapped segment is
    /// active (proportional reposition). [mappedSeekTargetMs] carries the
    /// target; bumping [mappedSeekSeq] re-fires the scope effect.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int mappedSeekSeq,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(-1)
    int mappedSeekTargetMs,

    /// Session: rate while a mapped segment is active (overrides lock).
    @JsonKey(includeToJson: false, includeFromJson: false) double? mappedRate,

    /// Session: per-segment volume split of the ACTIVE mapped segment (v27).
    /// Null pair = fall back to the per-media / global ratio.
    @JsonKey(includeToJson: false, includeFromJson: false) int? mappedFgPercent,
    @JsonKey(includeToJson: false, includeFromJson: false) int? mappedBgPercent,

    /// ── 进度锁定 mapping (fg-driven) ──
    ///
    /// One-shot 副音 queue jump requested by the lock mapping when a foreground
    /// seek maps to a DIFFERENT 副音 file. [lockTargetIndex] selects the queue
    /// entry; bumping [lockSeekSeq] re-fires the scope's seek effect, which
    /// lands [lockSeekTargetMs] once that file has opened. Same-file targets
    /// never come through here — the scope seeks the engine directly.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int lockSeekSeq,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(-1)
    int lockSeekTargetMs,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(-1)
    int lockTargetIndex,

    /// ── Startup preload (sub_media §1) ──
    ///
    /// Keeps the secondary engine constructed (no file loaded, stopped) from
    /// launch so enabling 副音 reuses it instead of paying the
    /// Player/VideoController construction — that construction is what paints
    /// the black flash. Persisted via the `bg.` AUX row.
    ///
    /// Default OFF: 副音 loads its resources on demand (the first enable pays
    /// the construction) and keeps them for the rest of the session. Also
    /// mirrors `background_playback_settings_contribution`.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool keepWarmPlayer,

    /// Whether the 副音 feature is armed (enabled, stopped) when the app
    /// launches. Independent of [keepWarmPlayer]: arming builds the run and
    /// leaves it stopped (no file, [gateOpen] on), while keepWarmPlayer only
    /// holds an idle engine while the run is OFF. Persisted as the
    /// `bg.startArmed` AUX row; a runtime change takes effect on the NEXT
    /// launch (never mid-session).
    ///
    /// Default OFF: nothing 副音-related runs at launch unless the user asks.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool startArmed,

    /// What the quick-bar gate / bg stop button does when it closes the gate:
    /// keep the media loaded paused ([BgGateStopBehavior.pause]) or unload the
    /// decoder/file handle ([BgGateStopBehavior.unload]). The run and the warm
    /// native instance always survive either way. Persisted as the
    /// `bg.gateStopBehavior` AUX row.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgGateStopBehavior.pause)
    BgGateStopBehavior gateStopBehavior,

    /// ── 作用范围 (activation scope) ──
    ///
    /// Which foreground media a 副音 run applies to: only the current one, the
    /// "smart" saved-pairing rule ("已保存副音 fg 自动播放"), or every media.
    /// Persisted as the `bg.applyScope` AUX row; it survives a restart only
    /// while [scopePersist] is on.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgApplyScope.currentOnly)
    BgApplyScope applyScope,

    /// Whether [applyScope] survives a restart ("跨重启保存"). When false the
    /// cold load resets the scope to [BgApplyScope.currentOnly].
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(true)
    bool scopePersist,

    /// What a「仅当前」re-activation lands on when the gate reopens (same bg /
    /// next bg). Persisted as the `bg.reactivateMode` AUX row.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgReactivateMode.nextBg)
    BgReactivateMode bgReactivateMode,

    /// The media the current 副音 run is anchored to
    /// ([BgApplyScope.currentOnly]): leaving it pauses 副音, returning resumes.
    @JsonKey(includeToJson: false, includeFromJson: false)
    String? scopeAnchorKey,

    /// ── 对齐默认方案 ──
    ///
    /// LEGACY: the persisted default alignment, kept for data compatibility
    /// only. The UI no longer offers a choice and nothing reads it — every
    /// fresh anchor is decided by `resolveAutoAlignAnchor`. Persisted as the
    /// `bg.alignDefault` AUX row.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgAlignDefault.sameClock)
    BgAlignDefault alignDefault,

    /// Media the user explicitly closed 副音 for, keyed by media key.
    ///
    /// Independent of [applyScope]: closing "对当前" silences THIS media only
    /// and leaves every other media untouched. Session state — it never
    /// survives a restart.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(<String>{})
    Set<String> bgOffMediaKeys,

    /// Whether the CURRENT suspension was caused by 虚拟剪播 (virtual cut) rather than
    /// by the user.
    ///
    /// 虚拟剪播 pauses 副音 for the duration of a cut (its virtual timeline has no
    /// meaning on the cut picture) and must resume it when the foreground moves
    /// on — but ONLY when 副音 was actually sounding when the cut began. The
    /// flag is set by [BackgroundPlaybackStore.suspendForFakeCut] from the live
    /// `bgAutoPlay`, and cleared by every explicit transport/gate/scope action,
    /// so a user pause is never undone by the auto-resume. Session state.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool bgSuspendedByFakeCut,

    /// Routing (controls / picture) that [BackgroundPlaybackStore
    /// .suspendForFakeCut] handed back to the video, remembered so
    /// [BackgroundPlaybackStore.resumeAfterFakeCut] can restore it.
    ///
    /// Separate from [bgSuspendedByFakeCut] on purpose: that flag is about the
    /// TRANSPORT ("was 副音 actually sounding"), while the routing can be lost
    /// even by a run that was already paused but owned the controls — the old
    /// code overwrote the targets unconditionally and never restored them, so
    /// a bg-master run came back as foreground and could not be recovered.
    /// Session state.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool fakeCutHeldRouting,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(ControlTarget.foreground)
    ControlTarget controlTargetBeforeFakeCut,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(ControlTarget.foreground)
    ControlTarget displayTargetBeforeFakeCut,

    /// Whether starting 副音 hands the shared controls to it (第 3 轮追加需求).
    /// Off by default: starting 副音 leaves the controls on the foreground, and
    /// the user opts in from the meta switch (ENG-7 / decision 0044).
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool autoFocusControl,

    /// ── 进度联动 (第 3 轮问题 3，拆成两轴) ──
    ///
    /// [seekLink] decides whether a foreground seek moves 副音 with it;
    /// [lockLevel] how much of the shared transport mirrors (high = seek
    /// forward/back step + play/pause, low = play/pause only). Fully
    /// independent overrides the level. Both persisted as `bg.*` AUX rows.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgSeekLink.linked)
    BgSeekLink seekLink,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgLockLevel.high)
    BgLockLevel lockLevel,

    /// ── 换集行为 (bg 上下集) ──
    ///
    /// Whether a user step on 副音 also moves the foreground (see
    /// [BgStepMode]). Persisted as the `bg.stepMode` AUX row; defaults to
    /// [BgStepMode.swapOnly] — most of the time the user only wants to swap the
    /// 副音 track and keep the video where it is.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgStepMode.swapOnly)
    BgStepMode stepMode,

    /// Session: bumped by every discrete 副音 step/jump so the runtime observer
    /// can tell a STEP apart from a slider seek — in [BgStepMode.swapOnly] a
    /// step must never be mirrored onto the foreground.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int bgStepSeq,

    /// Session: bumped ONLY by a USER-initiated switch (`step`/`jumpTo` with
    /// `userInitiated`) — the runtime observer re-applies the alignment mode on
    /// the newly opened file so a manual switch lands where the setting says
    /// (e.g. `sameClock` → `bgPos = fgPos`). System moves ([bgStepSeq],
    /// completion chains) never raise it. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int bgUserAlignSeq,

    /// ── 对齐编辑侧环归属 ──
    ///
    /// Which physical ring hosts the FOREGROUND media in the align editor's
    /// dual-ring dial (side type). Persisted as the
    /// `dialring.alignRingAssignment` AUX row.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(AlignRingAssignment.fgOuter)
    AlignRingAssignment alignRingAssignment,

    /// ── 跨视频切换 (sub_media §cross-video, two independent switches) ──
    ///
    /// What the 副音 queue does when the FOREGROUND moves to a new LIST ITEM —
    /// a real media file, or a whole virtual-merged item. Default [newBg]:
    /// each new item starts a new 副音 track. Persisted as `bg.itemSwitch`.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgCrossAction.newBg)
    BgCrossAction bgItemSwitch,

    /// What the 副音 queue does when a VIRTUAL video switches to a different
    /// physical SEGMENT (the segment switch really loads another file).
    /// Default [keepPlaying]: 副音 tiles across the virtual file, so different
    /// bg files fill it and the 副音 list keeps looping continuously.
    /// Persisted as `bg.segmentSwitch`.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgCrossAction.keepPlaying)
    BgCrossAction bgSegmentSwitch,

    /// Session: a Virtual Merge session is active. Published by the VM link so
    /// the bg side can tell a VM block switch (owned by [bgSegmentSwitch]) from
    /// a real list-item change (owned by [bgItemSwitch]) without importing any
    /// VM type itself.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool vmSessionActive,

    /// How the 作用范围「仅当前」rule reads a Virtual Merge foreground (see
    /// [BgVmScopeMode]). Persisted as the `bg.vmScopeMode` AUX row; default is
    /// per-block (independent block matching).
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgVmScopeMode.perBlock)
    BgVmScopeMode bgVmScopeMode,

    /// Session: the 作用范围 identity to use INSTEAD of the physical file key
    /// while a Virtual Merge session is active in [BgVmScopeMode.wholeVirtual]
    /// ("将虚拟视频视作完整视频匹配"). Published by the VM-side link
    /// (`VmSubAudioLinkScope`) so the 副音 feature stays VM-agnostic; null =
    /// ordinary physical-file identity (and always null under `perBlock`).
    @JsonKey(includeToJson: false, includeFromJson: false)
    String? vmScopeKeyOverride,

    /// Session: bumped when a Virtual Merge block carrying a SAVED mapping is
    /// left. The runtime observer then restarts its per-run alignment chain so
    /// the following blocks re-align from 00:00 ("后续块会重新0000对齐").
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int vmAlignResetSeq,

    /// Session: per-segment overrides of the wholeVirtual tiled plan, keyed
    /// by the physical segment's `mediaKey`. A user adjustment on one inner
    /// segment (align-dialog pick, mapping-editor save, dialog-confirmed
    /// manual bg switch) lands here for THIS app launch only; every other
    /// segment keeps the precomputed tiling. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(<String, VmTiledSlot>{})
    Map<String, VmTiledSlot> vmTiledOverrides,

    /// Session: bumped by every tiled-plan/override change so the VM link
    /// re-resolves the entrance target. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int vmTiledSeq,

    /// Session: one-shot tiled entrance target (wholeVirtual + tiled plan).
    /// Mirrors the lock-mapping rollover shape: [tiledTargetIndex] selects
    /// the queue entry, bumping [tiledSeekSeq] lands [tiledSeekTargetMs]
    /// once that file has opened, then the scope consumes it. Never
    /// persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int tiledSeekSeq,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(-1)
    int tiledSeekTargetMs,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(-1)
    int tiledTargetIndex,

    /// Session: one-shot manual-switch signal. User-initiated queue moves
    /// (`step`/`jumpTo` with `userInitiated`) bump [userBgSwitchSeq] and
    /// record the landed [userBgSwitchIndex]; the VM link consumes it to
    /// ask (dialog) how the current segment should remember this switch
    /// for the rest of the launch. System moves never raise it. Never
    /// persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int userBgSwitchSeq,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(-1)
    int userBgSwitchIndex,

    /// Session: bumped by SYSTEM bg seeks (tiled entrances, alignment landing
    /// seeks, replay) that must never be mirrored back onto the foreground.
    /// The runtime observer consumes it like [bgStepSeq] but unconditionally
    /// re-anchors, independent of stepMode. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int bgSystemSeekSeq,

    /// Session: bumped by SYSTEM foreground seeks (the bg-master mirror's own
    /// seek/roll) that must never be mirrored back onto the 副音 queue.
    /// Symmetric to [bgSystemSeekSeq]: without it the mirror's own fg landing
    /// is read as a user fg seek, rolls the bg queue and ping-pongs the two
    /// timelines. The runtime observer re-anchors on the landing. Never
    /// persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int fgSystemSeekSeq,

    /// Session: bumped by `restartForCurrent` (explicit "use bg for the
    /// current foreground"): the runtime observer restarts its per-run
    /// alignment chain (cleared queue progress, re-align). Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int bgRunSeq,

    /// Session: bumped by an explicit "release resources": the runtime drops
    /// its resident engine (the residency latch is keyed on this) and the
    /// next enable builds a fresh one. Never persisted - a release is a
    /// session action, not a preference.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int engineReleaseSeq,

    /// Session: file-local ms ceiling for bg seeks under 仅当前 + 高同步
    /// (the mapped foreground position must stay within the fg file's
    /// 0–100%), published by the runtime observer; null = free seek. Never
    /// persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    int? bgSeekCeilingLocalMs,

    /// Session: file-local ms floor for bg seeks under 仅当前 + 高同步 (the bg
    /// position mapped to fg 00:00 — before it, 副音 does not exist). Paired
    /// with [bgSeekCeilingLocalMs]; null = free floor. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    int? bgSeekFloorLocalMs,

    /// ── 快速控制栏 (第 3 轮问题 5) ──
    ///
    /// [quickBarEnabled] shows the 副音 quick-control surface (a column beside
    /// the side panel, a row inside the linear bars). [quickBarAlign] is where
    /// that row sits in the linear layouts; the side layout ignores it.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(true)
    bool quickBarEnabled,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgQuickBarAlign.right)
    BgQuickBarAlign quickBarAlign,

    /// ── 快速栏浮窗 (第 4 轮问题 3/4) ──
    ///
    /// Which quick 副音 floating card is open. Session-only — the cards are
    /// non-modal, mounted in the player Stack, draggable and never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgQuickPanel.none)
    BgQuickPanel openQuickPanel,

    /// ── Display target (sub_media §5.3) ──
    ///
    /// Which engine's picture the video surface shows. Deliberately separate
    /// from [controlTarget]: showing 副音's picture does not retarget the
    /// controls, and vice versa.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(ControlTarget.foreground)
    ControlTarget displayTarget,

    /// ── Volume ratio (sub_media §5.5) ──
    ///
    /// [volumeRatioEnabled] false = the saved ratio is ignored and both sides
    /// run at the master volume. [ratioExplicitSave] is the meta switch
    /// (default ON = the dialog commits only on Save; OFF = live drag,
    /// committed on release). The GLOBAL pair stays the KV-backed
    /// [fgVolumePercent]/[bgVolumePercent] below (the float panel's two tracks
    /// edit the same pair); per-media overrides persist via `bg.ratioItem.*`
    /// AUX rows and are empty by default, so a media with no override falls
    /// back to the global pair.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(true)
    bool volumeRatioEnabled,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(true)
    bool ratioExplicitSave,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(RatioScope.global)
    RatioScope ratioScope,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(<String, MediaRatio>{})
    Map<String, MediaRatio> perMediaRatio,

    /// Remembered "start at this share" for the alignment popup, in percent of
    /// the 副音 file (default 30). Persisted as the `bg.alignPercent` AUX row.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(30)
    int alignPercent,

    /// Session: the running pair's alignment anchor mode (see [BgAlignMode]).
    /// Never persisted — the default lives in [alignDefault] and [alignPercent].
    /// Every (re-)alignment derives its anchor from the live foreground moment;
    /// there is no stored anchor.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgAlignMode.sameClock)
    BgAlignMode alignMode,

    /// Session: the AUTHORITATIVE lock offset (`fgAnchor - bgAnchor`, ms) set by
    /// a user alignment — the alignment dialog's mode tap (「更新到当前」/
    /// 「00:00↔00:00」/ percent) and the runtime's first-open / user-switch
    /// alignment. While non-null the runtime observer uses it as the lock offset
    /// instead of re-deriving one from position samples, so a user alignment
    /// outranks the linkage level and is never silently overwritten by the sync
    /// mirror. Cleared on a run restart / gate close. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    int? alignOffsetMs,

    /// Session: the queue-VIRTUAL counterpart of [alignOffsetMs] — the same
    /// `fg - bgVirtual` offset expressed on the 副音 queue's axis, which is what
    /// the position mirror, the seek window and the cross-file continuation
    /// actually compare against.
    ///
    /// [alignOffsetMs] is FILE-LOCAL (the aligned file's axis), so it only maps
    /// onto the virtual axis through THAT file's prefix: the pin is
    /// `alignOffsetMs - prefix`, where the prefix is the aligned file's virtual
    /// start IN THE CURRENT window ([alignOffsetAnchorKey] is what locates it).
    /// It is therefore RE-DERIVED whenever the window's composition or durations
    /// change — a cross-file continuation keeps the pair but moves the queue,
    /// and a rebuild (shuffle / candidate re-resolve / tag sync) moves the
    /// aligned file to a different prefix, so a stale pin would shift the pair
    /// by that difference — a phantom drift the 高同步 correction then keeps
    /// "fixing". The one case that keeps the previous value is the aligned file
    /// having LEFT the window, where its prefix is unknowable. Cleared with
    /// [alignOffsetMs].
    @JsonKey(includeToJson: false, includeFromJson: false)
    int? alignVirtualOffsetMs,

    /// Session: the queue index [alignVirtualOffsetMs] was pinned on — the index
    /// of [alignOffsetAnchorKey] in the window at pin time. Cleared with
    /// [alignOffsetMs].
    @JsonKey(includeToJson: false, includeFromJson: false)
    int? alignOffsetAnchorIndex,

    /// Session: the media KEY of the aligned 副音 file — the file
    /// [alignOffsetMs] is expressed on, and therefore the file whose PREFIX the
    /// queue-VIRTUAL pin must be derived from.
    ///
    /// The prefix is a property of the CURRENT window, and the window is rebuilt
    /// underneath a live run (a shuffle toggle, a candidate re-resolve, a tag
    /// sync). The numeric [alignOffsetAnchorIndex] is meaningless across such a
    /// rebuild — the index was taken in the OLD order — so the key is what lets
    /// the runtime find the aligned file's NEW index and re-derive the pin.
    /// Keeping the old pin instead left the pair off by the prefix difference,
    /// which the 高同步 correction then kept "fixing" (repeated wrong seeks).
    /// Cleared with [alignOffsetMs].
    @JsonKey(includeToJson: false, includeFromJson: false)
    String? alignOffsetAnchorKey,

    /// Session: bumped by every user/auto alignment (`setAlignOffset`) so the
    /// runtime observer re-pins [alignVirtualOffsetMs] even when the file-local
    /// value repeats (sameClock landing on 0 again after a queue switch).
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int alignOffsetSeq,

    /// Session: one-shot cross-file CONTINUATION request under
    /// [BgExhaustedAction.nextBg]. Bumped by a natural 副音 completion
    /// (`bgContinuationFromAlign` false) or by an alignment whose mapped bg
    /// position falls outside the CURRENT file (`true` — the「对齐后当前 fg 位置
    /// 没有 bg」case). The runtime observer locates the LOOPING 副音 timeline at
    /// the current foreground position and continues there, preserving
    /// [alignOffsetMs]; while its explanation dialog is up both runtimes stay
    /// paused. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int bgContinuationSeq,
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool bgContinuationFromAlign,

    /// ── 时长探测 (副音队列的 duration 解析) ──
    ///
    /// Media keys of the live queue whose duration the probe could NOT resolve
    /// (probe empty, or the write-back hit no `media_nodes` row). The queue list
    /// flags those rows in red and offers a retry; the position mapping refuses
    /// to act on them (see [BgQueueTimeline.unknownIndices]). Session-only:
    /// cleared by a new probe pass, never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(<String>{})
    Set<String> bgDurationFailedKeys,

    /// Media keys of the live queue whose duration is still unknown and NOT
    /// (yet) a failure — a probe in flight, or a network storage the probe
    /// deliberately skips. Session-only.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(<String>{})
    Set<String> bgDurationUnknownKeys,

    /// Whether a duration probe pass is currently in flight (drives the
    /// queue list's "正在读取时长…" state). Session-only.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool bgDurationProbing,

    /// Session: bumped by the queue list's「重新读取时长」action so the probe
    /// observer runs one more pass for the current queue. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int bgDurationProbeSeq,

    /// Session: bumped every time a duration probe pass PUBLISHES its outcome.
    ///
    /// The runtime observer keys its queue-duration read on this, so a duration
    /// the probe just wrote back to `media_nodes` reaches the playback timeline
    /// (and with it `fullyKnown` / the prefix math the cross-file roll and the
    /// continuation need) without waiting for a queue rebuild the write-back
    /// never causes. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(0)
    int bgDurationResolvedSeq,

    /// MANDATORY remaining-副音 threshold, in seconds (default 5; clamped to
    /// 1..120 — it can never be disabled). When the aligned 副音 has less than
    /// this much left (`bgDur - bgPos`), the alignment popup is raised. Persisted
    /// as the `bg.alignAutoPauseRemainSec` AUX row.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(kDefaultAlignWarnRemainSec)
    int alignAutoPauseRemainSec,

    /// What happens when the current 副音 file finishes while the video keeps
    /// playing (see [BgExhaustedAction]). Persisted as the `bg.exhaustedAction`
    /// AUX row. Default [BgExhaustedAction.nextBg].
    ///
    /// This setting alone owns the 副音-file boundary: the 作用范围 decides WHICH
    /// foreground media gets 副音 at all, never what happens when a 副音 file
    /// runs out (there used to be a second, scope-driven decision table that no
    /// production path ever consulted).
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgExhaustedAction.nextBg)
    BgExhaustedAction bgExhaustedAction,

    /// Session: the run reached its terminal "副音 exhausted" state under
    /// [BgExhaustedAction.stopRestoreFg]. While set, the foreground volume is
    /// no longer ducked (it plays at the master volume again) even though the
    /// subsystem stays [enabled]. Cleared on disable/re-enable/restart. Never
    /// persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool bgExhausted,

    /// Session: the current foreground media is OUTSIDE this run's 作用范围 —
    /// 副音 is paused for it and the pair is not a pair. WRITTEN by the runtime
    /// scope observer (`BackgroundRuntimeScope`); cleared by the paths that
    /// re-establish the pair on purpose (`openGate` re-anchors under 仅当前, the
    /// 虚拟剪播 resume, `restartForCurrent`, and every teardown). A queue move
    /// (`step` / `jumpTo`) deliberately does NOT clear it — the observer owns
    /// the verdict, so a jump can never activate the pair on a media outside the
    /// scope. Kept separate from [controlTarget] so returning to the anchored
    /// media restores the user's routing preference instead of silently
    /// rewriting it. Never persisted (a relaunch starts in scope).
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool bgOutOfScope,

    /// Session: the queue ran off its end under `Repeat.none` — there is
    /// nothing left for 副音 to sound, so the controls/picture belong to the
    /// video again. Distinguished from [bgExhausted] (the stopRestoreFg
    /// terminal): that one is a user-chosen "stop and return the audio", while
    /// this one only says the LIST is over. (The third stop, the 仅当前 + 高同步
    /// window boundary that pauses BOTH runtimes, is a different event and keeps
    /// its pair; see `shouldPauseBgPastWindow` in the runtime observer.)
    /// Cleared by any play/step/jump/gate-open. Never persisted.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool bgQueueEnded,

    /// Physical minimum length of an A–B mapping segment, in milliseconds
    /// (default 500; clamped to 100..5000). Persisted as the
    /// `bg.minSegmentSpanMs` AUX row. Threaded into every `SegmentSpanMath`
    /// clamp so a handle can never collapse a segment below this.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(500)
    int minSegmentSpanMs,

    /// Whether a P (alignment) pull-away respects the sealed user pile
    /// (`bg.pAlignKeepMaxLength` AUX row). True (default) seals the pile the
    /// user bundled in the air: a pull-away off a boundary spends only the
    /// new pile above the seal, never the seal itself. False treats both
    /// seals as 0, so the pile may be consumed down to nothing.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(true)
    bool pAlignKeepMaxLength,

    /// Which handles spend a bundled pile before translating
    /// (`bg.stickyConsume` AUX row). Orthogonal to [pAlignKeepMaxLength]: this
    /// axis decides WHETHER a drag spends a pile at all, that one decides HOW
    /// FAR it may spend (down to the sealed pile, or all the way to zero).
    /// Default [BgStickyConsume.all] = both P and A/B spend piles.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgStickyConsume.all)
    BgStickyConsume stickyConsume,

    /// APB foreground zoom window multiplier (`bg.fgWindowZoom` AUX row):
    /// when `fgDur > zoom × bgDur`, the align editor shows only that much
    /// foreground time so the A–B mapping does not collapse to a near-point.
    /// Clamped to 1.0..10.0; 1.0 disables the zoom.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(2.0)
    double fgWindowZoom,

    /// Whether the q handle's pan PUSHES the mapping once A/B reach 12/11
    /// o'clock (`bg.fgWindowPushBg` AUX row). False (default) clamps the pan at
    /// the boundary; true slides the alignment over the fixed bg window so the
    /// pan may continue.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool fgWindowPushBg,

    /// Snap-to-saved-boundary (卡值） mode (`bg.snapEnabled` AUX row): A / P / B
    /// stop exactly at saved segment boundaries like at the 0% / 100% ends.
    /// False (default) keeps the handles free.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(false)
    bool snapEnabled,

    /// How many recently released snap walls stay passable
    /// (`bg.snapReleaseLimit` AUX row). Clamped to 1..10000; default 1 = only
    /// the most recent release survives, an older one blocks again.
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(1)
    int snapReleaseLimit,
    @Default(false) bool showBgVideo,
    @Default(30) int fgVolumePercent,
    @Default(false) bool fgMuted,
    @Default(100) int bgVolumePercent,
    @Default(false) bool bgMuted,
    @Default(1.0) double rate,
    @Default(true) bool shuffle,

    /// Seed of 副音's OWN shuffle order, applied to the resolved candidate
    /// stream (see `BackgroundScenarioPool.resolvePage`). 0 = not shuffled.
    ///
    /// Deliberately a background-local value: the candidate stream IS the
    /// reserved tag's view, and writing the shuffle into that shared view state
    /// reordered the FOREGROUND tag browser of the same tag. The permutation
    /// lives here instead, so only 副音's queue/panel see it.
    @Default(0) int shuffleSeed,
    @Default(Repeat.all) Repeat bgRepeat,
    @Default(<FileItem>[]) List<FileItem> queue,

    /// Scenario virtual index of [queue]'s FIRST item.
    ///
    /// The 副音 queue is a WINDOW over the background scenario's resolved
    /// stream, not the whole list: a 500k-item list never has to be
    /// materialized. Step/jump walk the window and SLIDE it (re-resolve the
    /// page) whenever the target index falls outside. Persisted alongside
    /// [queue] so the snapshot stays internally consistent.
    @Default(0) int queueWindowStart,

    /// Total item count of the background scenario's resolved stream, i.e. the
    /// size of the space [queueWindowStart] indexes into. 0 = unknown (a
    /// caller-supplied list); step then falls back to the window length.
    @Default(0) int queueTotal,

    /// How a live run absorbs a membership change of a tag its sources read
    /// from (`bg.queueSyncMode` AUX row). [queue] is a snapshot resolved at
    /// start time, so a newly tagged media only reaches the open queue panel
    /// once something reconciles it; this picks HOW the running queue is
    /// rewritten — [BgQueueSyncMode.rebuild] re-resolves the window on any
    /// change (reorder, removal or growth), [BgQueueSyncMode.append] only on a
    /// growth. Both keep the file that is playing (the queue is a WINDOW over
    /// the scenario). Default [BgQueueSyncMode.rebuild].
    @JsonKey(includeToJson: false, includeFromJson: false)
    @Default(BgQueueSyncMode.rebuild)
    BgQueueSyncMode queueSyncMode,
  }) = _BackgroundPlaybackState;

  factory BackgroundPlaybackState.fromJson(Map<String, dynamic> json) =>
      _$BackgroundPlaybackStateFromJson(json);
}
