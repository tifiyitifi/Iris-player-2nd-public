# AGENTS.md — IRIS Project Guide

IRIS is a lightweight, cross-platform video/audio player built with Flutter. It targets
**Android** and **Windows** desktop (CI also emits Linux-compatible builds), and supports
local files, WebDAV, and FTP. Package `iris`, version `2.1.3+2998` (`pubspec.yaml`), MPL-2.0.

> `.ai_knowledge/`, `.opensquilla/`, `.commandcode/` are gitignored, local-only, and stale.
> Do not read them as rules and do not reference them.

## CRITICAL RULES

- NEVER push directly to `main` or `dev`. Push branches only; touch `main`/`dev` only when
  explicitly asked.
- NEVER bump the Drift `schemaVersion` without adding a matching migration script under
  `lib/models/db/migration/`.
- Commit finished AI work to the working branch (NOT the `-ai-tmp` record branch) with a
  suitable English conventional-commit message — use the user's if provided, otherwise author
  one.
- NEVER whole-tree restore across branches (`git restore --source=<ref> .`). Return AI work
  only via the recorded per-file list; prefer `.githooks/ai-checkpoint.ps1`.

## Tech Stack

| Concern | Library | Notes |
|---|---|---|
| State | `flutter_zustand` | Zustand stores. NOT Riverpod. |
| DB | `drift` (SQLite) | Tables / DAOs / repositories / migrations. Schema **v57**. |
| Models | `freezed` + `json_serializable` | All domain models and DTOs. |
| Widgets | `flutter_hooks` | `HookWidget` preferred over `StatefulWidget`. |
| Playback | `media_kit` + `fvp` | Two swappable backends (`AppState.playerBackend`). |
| Secret/legacy persistence | `flutter_secure_storage` | Legacy settings blob. |
| Localization | Flutter ARB | `en` + `zh`, deferred loading. |
| Theming | `dynamic_color` + `google_fonts` | Material 3. |

## Repo Map

`lib/features/*` are vertical slices, one module per feature:

- `app_identity` — custom desktop entries (icon/name bound to a scenario + tag).
- `background_playback` — 副音 (secondary-audio) mapping + candidate-source rules.
- `media_library` — library browsing, recursive scan, selection, play queue.
- `meta_settings` — metadata-driven settings engine (defs / values / feature flags).
- `osd` — desktop keyboard transient HUD.
- `paginated_browser` — generic paged-browser component.
- `phone` — phone gesture guide + one-handed scrubber.
- `playback_tools` — screenshot, frame-step, open-with.
- `scenario_playback` — scenario-driven playback.
- `settings_transfer` — import/export + transfer audit.
- `speed` — speed-gesture model + settings contribution.
- `tag_play` — tag-based virtual collections + tag-view playback.
- `virtual_media` — virtual-media (VM) rules, merging, playback planner.
- `webdav_discovery` — SSDP/subnet discovery + connect coordination.
- `window` — desktop playlist dock.
- `windows` — Windows shell integration (context menu, keyboard, recycle bin, desktop bar).

Other key paths:

- `lib/models/db/` — global Drift layer: `app_database.dart` (schema), `db_module.dart`
  (DAO→repository wiring), `tables/`, `dao/`, `repositories/`, `adapters/`,
  `migration/` (`v2`–`v57`).
- `lib/store/` — global Zustand stores; `persistent_store.dart` is the `PersistentStore<T>`
  base class (`load`/`save` lifecycle).
- `lib/pages/` — top-level pages (`home/`, `player/`, `bootstrap_gate.dart`).
- `lib/widgets/adaptive/` — canonical keyboard-form shell (`keyboard_form_shell.dart`,
  `keyboard_inset_padder.dart`).
- `lib/l10n/` — `app_en.arb` (template) / `app_zh.arb`.
- `test/` — unit/widget tests; shared fixtures in `test/helpers/`.

## Architecture

- **State:** global state lives in Zustand stores extending `PersistentStore<T>`. Consume in
  widgets via `useXStore().select(context, (s) => s.value)`. Keep widgets dumb; put logic,
  mutations, and DB access in stores.
- **DB:** Drift runs on the UI isolate (`NativeDatabase`, not `createInBackground`) — never
  persist per keystroke; debounce or commit on blur/submit.
- **Startup:** `main.dart` → `AppPaths.init()` (portable-mode decision; MUST precede any DB
  or store init) → desktop `windowManagerEnsureReady()` → `runApp(StoreScope(BootstrapGate))`.
  Heavy init lives in `lib/app_startup.dart:completeStartupInitialization()` (DB,
  `DbModule.init`, feature bootstraps, `fvp.registerWith`). Feature availability is gated at
  runtime via `DefVisibility.registerPrefix` — unavailable functionality must never be shown.
- **Settings:** new features/settings ship through the metadata-driven stack
  (`lib/features/meta_settings/`, Drift + AUX rows, `useMetadataSettings` gate ON). The legacy
  `PersistentStore` secure-storage path is FROZEN — do not add options to it.
- **New features are modular:** add a module under `lib/features/<name>/` following the
  vertical-slice layout (`model/` incl. `db/{tables,dao,repositories,adapters}`, `domain`,
  `enum`; `store/`; `view/`; `services/`; plus `resolver/`, `playback/`, `contributions/`,
  `commands/` as needed). Do NOT scatter feature code into `lib/pages/` or unrelated modules;
  only genuinely cross-cutting pieces go in `lib/widgets/` / `lib/utils/`. Mirror the existing
  16 modules.
- **Models:** Freezed as `abstract class Model with _$Model`, with the mandatory `part`
  headers and `@Default()` for defaults.
- **Imports:** always absolute `package:iris/...`; never relative.

## Commands

Codegen — mandatory after ANY Freezed or Drift change:
```bash
flutter pub get; dart run build_runner build --delete-conflicting-outputs
```

Tests (TDD is mandatory for behavior changes: Red → Green → Refactor):
```bash
flutter test                       # full suite
flutter test test/<file>_test.dart # single test
```

Lint: `flutter analyze` (flutter_lints; `invalid_annotation_target` ignored, custom_lint off).

Build:
```bash
flutter build windows
flutter build apk --split-per-abi
dart run msix:build --store true
dart run msix:pack --store true --output-name IRIS-windows-store
```

Localization: add the key to `lib/l10n/app_en.arb` in the same change, consume via
`getLocalizations(context).key` (`lib/utils/get_localizations.dart`), then run
`flutter gen-l10n`; mirror `app_zh.arb` before release.

Disk hygiene: local builds leave CI-shaped artifacts behind (`IRIS/` staging, root release
packages, `build/` caches). Report first, then delete with `-Apply`:
```bash
pwsh -NoProfile -File scripts/clean-dev-space.ps1                        # report, standard level
pwsh -NoProfile -File scripts/clean-dev-space.ps1 -Level safe -Apply     # throwaway files only
pwsh -NoProfile -File scripts/clean-dev-space.ps1 -Apply                 # build caches, keeps build/app/outputs
pwsh -NoProfile -File scripts/clean-dev-space.ps1 -Level deep -Apply -IncludeGlobalCaches
```
It never deletes a git-tracked file, the signing material (`android/key.properties`,
`android/app/keystore.jks`), or anything outside the checkout. `-Keep`/`-KeepLast` decide
which release families survive; `-OlderThanDays` shields a package built minutes ago.

## Conventions

- **Localization:** never hardcode user-facing strings; never build display text by
  concatenation — use ARB placeholders with runtime args. Every new feature ships its
  `app_en.arb` key in the same change (zero exemptions). Developer logs, technical constants
  (URLs, storage keys, enum names, route paths), and test names are out of scope.
- **Feedback:** never use SnackBar / `ScaffoldMessenger.showSnackBar`; use a Dialog
  (`showDialog`) for info, confirmation, and errors.
- **Feature docs:** a Sub Audio behaviour change starts with a
  `docs/features/background-playback/rules.md` row and its ADR;
  `scripts/check-bg-rules.ps1` must pass. A Virtual Media behaviour change starts
  with a `docs/features/virtual_media/rules.md` row and its ADR;
  `scripts/check-vm-rules.ps1` must pass. SHAs are private provenance only.
- **Comments:** explain the "Why"/design intent, not the "What"; concise English.

### Feature Documentation (SDD / TDD / BDD-style)

Every feature — existing or new — is documented in `docs/features/<feature>/` with the
same fixed shape. The style is normative, not optional; only the *formality* is light:
there is no Gherkin parser and no BDD runner, Flutter's `test()` stays the executor, and
`rules.md` is the register that ties a sentence to a literal test name. A new feature is
born with the full set (copy `docs/features/virtual_media/` as the reference), not with
docs added later.

| File | Owns |
| --- | --- |
| `README.md` | what the user sees, scope / out of scope, version facts, code map |
| `spec.md` | SDD: one EARS requirement per sentence |
| `design.md` | SDD: mechanism, data model, invariants |
| `rules.md` | BDD-style case register: one observable behaviour per row + coverage tokens |
| `recurrences.md` | symptoms and couplings that keep coming back |
| `testing.md` | TDD: the gate table (what to run, on which device) |
| `tasks.md` | open work and accepted gaps |
| `decisions/` | append-only ADRs, numbered, plus `README.md` index |

Rules of the register:

- A behaviour change starts with its `rules.md` row and its ADR, then its failing test,
  then the code (Red → Green → Refactor). Work that only touches docs/refactor still
  updates the row it invalidates.
- Coverage tokens: `F:<file>#<literal test name>` (must fail when the rule breaks),
  `F:<file>` (parameterised/generated tests only), `D:<nnnn>` (governing decision),
  `M` (device step in `testing.md`), `-:<reason>` (deliberately untested).
- Rows are **append-only**: a rule that stops being true is superseded, never deleted;
  ADRs keep their text and gain `Superseded by: NNNN`.
- One sentence lives in one document; do not copy prose between `spec.md`, `design.md`
  and `rules.md`. `docs/README.md` is the norm for what each file owns.
- Each feature with a register owns a `scripts/check-<feature>-rules.ps1` (ASCII-only,
  self-testing, resolves every `F:`/`D:`/decision link) and it must be green before a
  commit. A register row may not claim coverage it does not have.

## Local Privacy Gate

The repository is shared and may be published; the machine it is built on is not. A
local-only git gate keeps real paths, account names, media titles, local data files and
credential URLs out of commits, commit messages and pushes.

- **Engine:** `scripts/check-local-paths.ps1` (ASCII-only, self-tests on every run; exit
  2 means the checker itself is broken). Modes: default (staged, or the working diff when
  nothing is staged), `-All` (audit the tracked tree; already-committed paths are
  warnings), `-Message` (the message file the commit-msg hook was given:
  `COMMIT_EDITMSG` or `MERGE_MSG`) and `-Pushed` (the exact range the pre-push hook
  reports; it also checks commit messages and every commit's added lines).
- **Install once per clone:** `pwsh -NoProfile -File scripts/init-local-privacy-gate.ps1`.
  It sets `core.hooksPath=.githooks` and scaffolds `.local_privacy/deny-list.txt` from
  `scripts/local-gate-deny-list.example.txt`, then adds the account and the checkout
  folder name. The deny list is gitignored; a fresh clone has to rebuild it.
- **Hooks:** `pre-commit` (gate first, then the version bump), `commit-msg`,
  `pre-merge-commit` and `pre-push`. Commit-time checks skip `*-ai-tmp-commit-*` record
  branches (local audit trail, never pushed); `pre-push` never skips.
- **Rejected:** drive/UNC/home paths outside the documented stand-in roots; the machine
  profile and this checkout; `Users/<placeholder>` only; local data files (`*.sqlite`,
  `*.db`, `*.wal`, `*.shm`, `*.journal`, `portable.flag`, `userdata/`, local scratch
  directories); deny-list terms; `scheme://user:password@host` URLs; and a real CJK
  title + episode in prose files (`CHANGELOG.md`, `AGENTS.md`, `README*`, `docs/**`).
  Tests, UI strings and `lib/**` code are outside the title rule; their generic examples
  are stand-ins.
- **Limits:** the deny list is local, so CI cannot run the gate; `--no-verify` skips the
  commit hooks (pre-push is the last line); binary files are only name-checked; `-All`
  downgrades an already-committed path to a warning.
- **Private LAN addresses:** an address in a test fixture only warns. The address is a
  generic example and stays; but a fixture that carries one was often copied from a real
  setup, so the names after it must be replaced with neutral placeholders.

### Local Files

- Tracked files never carry a real local path, library root, media title or account
  name. Use stand-ins (`C:\work\...`, `D:/Videos/...`, `E:/vault/...`, `a.mp4`, `USER`).
  The stand-in roots the checker accepts are in `scripts/check-local-paths.ps1`; a real
  name below one of them is not detectable there, so add it to
  `.local_privacy/deny-list.txt`.
- A downloaded file is personal even when its name is not a local path: the gate
  rejects a `via <tool>` stem and a catalog label code (`ABC-123`) in every file,
  tests included. Use `a.mp4` / `sample-a.mp4` in fixtures; a real title belongs
  in the gitignored `.local_privacy/` notes and the deny list.
- A real path or title that genuinely explains a bug belongs in the gitignored
  `.local_privacy/` notes, never in a tracked file, test, comment, changelog, commit
  message or issue.

## Keyboard / IME Contract

- Input popups use the canonical shell: `showAdaptiveKeyboardForm` + `KeyboardFormScaffold`
  + `KeyboardInsetPadder` (`lib/widgets/adaptive/`). Single-field prompts use
  `showKeyboardTextPrompt`. Never hand-roll a shell or padder.
- Never read `MediaQuery.viewInsetsOf` inside a form — only the leaf padder may. Input-bearing
  popups MUST NOT be `AlertDialog`.
- Never rebuild a form per keystroke or persist per keystroke; controllers own the text and
  commit on submit/blur. `autofocus` is desktop-only.
- Ship a `debugOnFormBuild` seam + a widget test asserting zero form rebuilds on `viewInsets`
  change (`test/keyboard_form_shell_test.dart` is the reference).

## Gotchas

- **Android versionCode:** lives in `android/version.properties`, auto-incremented by
  `.githooks/pre-commit` (base 2025). Enable hooks and the privacy gate with
  `pwsh -NoProfile -File scripts/init-local-privacy-gate.ps1` (it sets
  `core.hooksPath=.githooks`). Never edit it downward.
- **pubspec build number:** `pubspec.yaml`'s `version: X.Y.Z+N` build number is kept
  equal to the Android `versionCode` by the same `pre-commit` hook (via
  `scripts/sync-version-code.sh`). Never hand-edit the `+N`; a release commit changes only
  `X.Y.Z`.
- **Split vs universal APK:** `flutter build apk --split-per-abi` rewrites versionCode to
  `ABI×1000 + base` (arm64 = base+2000), while `flutter run` keeps the plain base. Installing
  a split APK then running via Android Studio is a versionCode DOWNGRADE → forced uninstall +
  data loss. Manual installs must use the universal APK (or keep the SAME split form already
  installed). Run `scripts/check-apk-install.ps1` (or `.sh`) before any manual `adb install`.
  For a scripted same-form install, `scripts/build_install.ps1` detects the connected device ABI,
  builds only that split, runs the guard, installs, and reads back the versionCode; `-SkipBuild`
  reuses a fresh APK and `-DryRun` only prints the plan.
- **Git deps pinned:** `drives_windows` is pinned to a commit because newer main requires
  `win32 ^6`, conflicting with `package_info_plus` (`win32 ^5`); bump both together.
  `media_stream` tracks `main`.
- **Windows semantics:** `wrapPlatformSemantics` (`lib/main.dart`) intentionally excludes the
  Windows semantics tree to dodge an engine AXTree-corruption bug. Do not remove it as a
  "fix".
- **Portable mode:** presence of `portable.flag` next to the exe redirects all data to
  `userdata/`; `AppPaths.init()` must run before any DB/store init.
- **CHANGELOG encoding:** `CHANGELOG.md` is strict-valid UTF-8 without BOM; Chinese
  mojibake in GBK viewers (codepage 936 console, `Get-Content` without `-Encoding utf8`,
  legacy Notepad) is a viewer artifact, not corruption. Do NOT re-encode or add BOM.
- **Ordering semantics (natural sort):** `media_nodes.natural_name` holds the key from
  `lib/utils/natural_sort_key.dart`, and `ORDER BY natural_name` IS the natural order
  (`1 < 2 < 10`). Any change to that ordering must bump
  `SharedMediaOrder.formatVersion` AND clear `media_orders` / `scenario_shared_index` /
  `scenario_queue_builds`, or persisted orders keep serving the old sequence.
  In-memory sorts must compare `naturalNameValue` / `naturalSortKey`, never a hand-rolled
  digit rule — SQL and Dart have to agree column for column
  (`test/scenario_order_comparator_dao_parity_test.dart` enforces it past one page).

## Release Process (private → public mirror)

Public releases are cut from a dedicated **squash branch** that mirrors the public
repository's `main`; the development branch is never rewritten.

1. **Release commit on the development branch.** Add ONE `chore(release): vX.Y.Z` commit: a new
   `## vX.Y.Z` CHANGELOG section (English `### Changelog` + Chinese `### 更新日志`) plus the
   `X.Y.Z` bump in `pubspec.yaml`. Let the `pre-commit` hook bump `versionCode` and sync the
   `+N`; push fast-forward.
2. **Squash one commit onto the squash branch.** The tip tree must be byte-identical to the
   development branch's release commit, and its parent must be the current public `main` tip
   (fast-forward). Build it WITHOUT checking the branch out, so the working tree is untouched:
   ```bash
   tree=$(git show -s --format=%T <dev-release-commit>)
   new=$(git commit-tree "$tree" -p <squash-tip> -m "feat: X.Y.Z — <headline items>")
   git branch -f <squash-branch> "$new"
   git diff <squash-branch> <dev-release-commit> -- .   # must be empty
   ```
   Message style: `feat: X.Y.Z — <three or four headline items>`.
3. **Publish.** Push the squash branch to the **public** repository's `main` (fast-forward). A
   push to `main` there triggers that repo's `ci.yml` → `build-android` + `build-windows` →
   `release` (tag `vX.Y.Z`, notes extracted from `CHANGELOG.md` by `extract_log.py`, all
   artifacts plus `SHA256SUMS.txt`).

- Preferred path is the manual `workflow_dispatch` sync workflow
  (`.github/workflows/sync-to-public.yml`): it uses a repository secret for public-repo write
  access, so credentials are centralised and auditable. Dispatch it **on the squash branch**
  and leave the message override empty so the baked commit message is kept. A direct
  fast-forward push is the fallback when the secret / `gh` is unavailable.
- Publishing needs write access to the public repository (the CI secret, or the local git
  credential helper for a direct push). Never commit a real token.

Desensitized on purpose: repository URLs and token/secret names are placeholders here because
this file is mirrored to the public repository.

### Local release publisher

`scripts/release-publish.ps1` is the tracked, repository-agnostic release engine: preflight,
release-notes check, feature rule registers, one `chore(release)` commit, the release gate,
the development push, a squash commit on the public tip and the public push, with an optional
CI watch and a JSON report. It contains no project names, branch names, local paths or
credentials; every repository-specific value comes from parameters or a JSON profile.

- Copy `scripts/release-profile.example.json` to a local, gitignored path and pass it with
  `-Config` (or set `RELEASE_PUBLISH_CONFIG`). Never commit the filled-in profile.
- `-SelfTest` runs the pure-function checks without touching git.
- `-DryRun` prints the resolved settings and the pending release changes.
- `-Bump patch|minor|major` derives the version from `versionFile`; `-Version` sets it
  explicitly. They are mutually exclusive.
- `-SkipGate`, `-SkipBuild`, `-NoPush`, `-NoFetch`, `-Watch` and `-ReportPath` control the
  remaining steps.
- The script only ever fast-forwards the public branch and never forces a push.

## AI Session Conventions

- Reply in the user's language (Chinese or mixed).
- **Commits:** commit to `X` (NOT `-ai-tmp`, the checkpoint branch) the working-tree changes,
  with an English conventional-commit message — the user's if given, otherwise AI-authored.
- `-ai-tmp` record branches are only for automatic checkpoints (audit trail).
- **Checkpoint:** `.githooks/ai-checkpoint.ps1 -Message "<conventional message>"`. Guardrails:
  (R1) create `<X>-ai-tmp-commit-YYYYMMDD[-N]` fresh from the current tip of `X`; (R2) reset
  `android/version.properties` to `X`'s value after stash pop; (R3) return ONLY the recorded
  per-file list — never whole-tree; (R4) verify the final path set equals the pre-stash
  snapshot.
- Commit messages: English, conventional-commit style (`feat(...)`, `fix(...)`, `chore(...)`,
  `docs(...)`).
