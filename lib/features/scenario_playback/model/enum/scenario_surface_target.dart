/// Which playback instance a scenario surface addresses.
///
/// The scenario browser (queue / sources / browse / preview) is one interface
/// layer serving two instances: the foreground's playing workspace and the
/// 副音 (background) workspace. The target is the ONLY thing that differs -
/// every page resolves its scenario through it instead of reading the global
/// [PlaybackScenarioStoreState.activeScenarioId] directly.
enum ScenarioSurfaceTarget { foreground, background }
