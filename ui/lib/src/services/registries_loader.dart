import 'package:logic/logic.dart';

/// Loads the game data for each set of expansions once and keeps it, so
/// switching between saves that play different expansions doesn't reload.
class RegistriesLoader {
  RegistriesLoader(this._load);

  final Future<Registries> Function(Set<Expansion> expansions) _load;
  final Map<String, Future<Registries>> _loaded = {};

  /// The base game's data, with no expansions.
  Future<Registries> get base => forExpansions(const {});

  /// The game data with exactly [expansions] layered on the base game.
  Future<Registries> forExpansions(Set<Expansion> expansions) {
    final key = [
      for (final expansion in Expansion.values)
        if (expansions.contains(expansion)) expansion.namespace,
    ].join(',');
    return _loaded[key] ??= _load(expansions);
  }
}
