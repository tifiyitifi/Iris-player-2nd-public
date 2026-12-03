# 0006 - A share row opens with its UNC head restored

Status: accepted

## Context

`media_nodes` stores each row's path relative to its storage base, and the
canonical DB form strips any leading separator (`canonicalDbPath`). For a
Windows network shortcut the base is a UNC path (`\\server\share`), so the
absolute path a DB-resolved row rebuilds is `server/share/name.mp4`. The last
step to a playable address, `playableUri`, prepends exactly one `/`:
`/server/share/name.mp4`.

That is not a rooted Windows path. It is a path whose first component is empty,
so ffmpeg resolves it as relative, prefixes it for long-path support and asks the
OS to open `\\?\\server\share\name.mp4` - which no filesystem accepts. The
player reports `Invalid argument` and the item never plays.

Only rows resolved from the database were affected: a live listing hands over the
picker's `entity.path`, which still carries `\\`. The symptom therefore looked
like "only items added to a scenario cannot play" (the items that happened to
live on the share).

## Decision

`mediaNodePlayableUri` - the single DB-to-player address builder used by the
scenario, queue, tag, search, history, background-playback and Virtual-Media
read paths - detects a UNC base on the storage record and rebuilds the head as
the forward-slash UNC form (`//server/share/...`). Both forms were verified to
open: `\\server\share\...` and `//server/share/...`; the single-rooted form does
not.

Detection is shape-based on the base (`\\` or `//` head), not on
`StorageType.network`: a mapped network drive (`Z:`) already carries a root and
must keep the plain drive-letter form. A row's own segments are matched against
the base case-insensitively, because SMB is case-insensitive; an absolute row
keeps its spelling, a storage-relative one is prefixed with the base.

Nothing is rewritten in the database: the stored relative path stays the
identity, and `uri` stays NULL for ordinary rows.

## Consequences

- Every DB-resolved row on a share opens with a valid UNC address, including
  scenario items, tag views, search results and history.
- The rebuild is derived from the storage record, so moving the share's base
  path still needs no media-node write.
- Explorer reveal already had its own network-share candidate; it now gets a
  valid address on the first candidate instead of the fallback.

## Alternatives rejected

- Restoring the head inside `canonicalDbPath`: that form is the DB identity and
  is compared across every producer; reintroducing `\\` there would mint two
  keys for one row and break relativization, keys and migrations.
- Fixing only the scenario provider: every other DB-resolved producer shares the
  same defect, and the builders already converge on `mediaNodePlayableUri`.
- Storing the absolute URI in `media_nodes.uri`: that column exists for SAF
  document URIs, and baking a local path into it would freeze the share
  address into every row.

## Follow-ups

- Extended by 0007: the restored head is necessary but not sufficient — the
  player's own path sanitizer must leave a share head alone as well.
