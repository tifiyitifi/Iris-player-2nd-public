# 0007 - The player address must stay a real UNC path

Status: accepted

## Context

Decision 0006 restores the share head a canonical DB path drops, so a
DB-resolved row now reaches the player as `//server/share/name.mp4`. That was
still not enough: the same failure came back verbatim
(`Cannot open file '\\?\\\server\share\...': Invalid argument`).

The extra layer is media_kit: `Player.open` classifies the address with
`URIParser`, and for `URIType.file` it hands it to
`safe_local_storage.addPrefix` ("append `\\?\` for long file paths"). In
safe_local_storage 2.0.1 that guard only recognised a BACKSLASH network head:

```dart
const String kWindowsNetworkPathPrefix = '\\\\';
final hasNetworkPrefix = path.startsWith(kWindowsNetworkPathPrefix);  // forward-slash input fails this
result = '$prefix${normalize(path.replaceAll('/', '\\'))}';            // ...but the prefix sees the backslash form
```

The address was therefore judged a local path, prefixed with `\\?\` and then
normalised to backslashes — `\\?\\\server\share\name.mp4`. libmpv passes the
string to `CreateFileW`, which rejects it (`ERROR_INVALID_PARAMETER` ->
"Invalid argument"). A drive path is fine, because `\\?\C:\...` is legal, which
is why only share rows broke.

## Decision

`safe_local_storage` is a direct dependency constrained to `^2.0.6`, the first
release that also treats a forward-slash head as a network path
(`kWindowsNetworkPathPrefixes = ['\\', '/']`). With it, a `//server/share/…`
address survives the sanitizer as `\\server\share\…` — a valid UNC path — while
a drive path keeps `\\?\C:\…`.

The pin is declared in `pubspec.yaml` rather than inherited transitively through
media_kit, so a lockfile refresh cannot silently downgrade the one package whose
behaviour this contract depends on. `test/player_open_address_test.dart` runs the
real chain (`mediaNodePlayableUri` -> `sanitizePlayableUri` ->
`Media.normalizeURI` -> `addPrefix`) and fails on 2.0.1.

## Consequences

- Share rows open from every DB-resolved surface (scenario, queue, tag, search,
  history, background playback, Virtual Media) without a database rewrite.
- Drive-letter rows keep the long-path prefix they always had.
- The address form to remember is the forward-slash UNC:
  `//server/share/…` into the player, `\\server\share\…` at the Win32 call.
  A single-rooted `/server/…` is never valid for a share.

## Alternatives rejected

- Writing `\\?\UNC\server\share\…` ourselves: media_kit rewrites any local URI
  through `addPrefix`, so a hand-built extended head is mangled again.
- Forking media_kit or its sanitizer: a one-line guard already exists upstream;
  taking the fixed release is smaller and stays reviewable.
- Mapping the share to a drive letter inside the app: it changes the storage the
  user configured, and a mapped drive is already handled by the drive path rule.
