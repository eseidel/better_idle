/// A paid Melvor expansion whose data can be layered on top of the base game.
///
/// Expansions are off unless asked for: base-game play never sees their
/// content. The enum order is the order Melvor registers them in
/// (`loadGameData` in cloudManager.js), which matters because later packages
/// modify objects defined by earlier ones.
enum Expansion {
  /// Throne of the Herald.
  throneOfTheHerald(
    namespace: 'melvorTotH',
    dataPath: 'assets/data/melvorTotH.json',
  ),

  /// Atlas of Discovery (Cartography and Archaeology).
  atlasOfDiscovery(
    namespace: 'melvorAoD',
    dataPath: 'assets/data/melvorExpansion2.json',
  ),

  /// Into the Abyss (Harvesting, Corruption, abyssal levels).
  intoTheAbyss(namespace: 'melvorItA', dataPath: 'assets/data/melvorItA.json');

  const Expansion({required this.namespace, required this.dataPath});

  /// The namespace the expansion's data package registers its objects under.
  final String namespace;

  /// The data package's path relative to the Melvor CDN.
  final String dataPath;
}
