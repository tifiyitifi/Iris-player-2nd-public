enum ScenarioSourceKind {
  /// A path/folder-based source resolved against the media database.
  folder,

  /// A single-path source producing exactly one playable item.
  file,

  /// A tag's active member files. The resolver expands it into one segment
  /// per contributing storage; the tag's own membership stays in `tag_play`.
  tagMembers,
}
