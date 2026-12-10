import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Plain-text description of [req], e.g. "Complete Undead Graveyard 25
/// times". Shared by every screen that shows what is still locked.
String describeRequirement(ShopRequirement req, Registries registries) {
  String times(int count) => count == 1 ? 'once' : '$count times';
  String plural(int count, String noun) =>
      '$count $noun${count == 1 ? '' : 's'}';
  return switch (req) {
    SkillLevelRequirement(:final skill, :final level) =>
      '${skill.name} level $level',
    AbyssalLevelRequirement(:final skill, :final level) =>
      '${skill.name} abyssal level $level',
    AllSkillLevelsRequirement(:final level) => 'All skills at level $level',
    DungeonCompletionRequirement(:final dungeonId, :final count) =>
      'Complete ${_dungeonName(registries, dungeonId)} ${times(count)}',
    SlayerItemRequirement(:final itemId) =>
      'Equip ${registries.items.byId(itemId).name}',
    ShopPurchaseRequirement(:final purchaseId, :final count) =>
      'Buy ${registries.shop.byId(purchaseId)?.name ?? purchaseId.name}'
          '${count == 1 ? '' : ' x$count'}',
    ItemFoundRequirement(:final itemId) =>
      'Find ${registries.items.byId(itemId).name}',
    PoiDiscoveryRequirement() => 'Discover ${_poiNames(registries, req)}',
    MonsterKilledRequirement(:final monsterId, :final count) =>
      'Kill ${registries.combat.monsterById(monsterId).name}'
          '${count == 1 ? '' : ' $count times'}',
    TownshipTaskRequirement(:final count, :final realm) =>
      'Complete ${plural(count, '${realm == Realm.melvor ? '' : 'abyssal '}'
      'Township task')}',
    TownshipBuildingRequirement(:final buildingId, :final count) =>
      'Build ${plural(count, buildingId.name.replaceAll('_', ' '))}',
    CompletionRequirement(:final percent) => '$percent% game completion',
    DonationRequirement(:final count) =>
      'Donate ${plural(count, 'artefact')} to the museum',
    SlayerTaskRequirement(:final category, :final count) =>
      'Complete ${plural(count, '${category.name} Slayer task')}',
    UnsupportedRequirement(:final description) =>
      '$description (not yet supported)',
  };
}

String _poiNames(Registries registries, PoiDiscoveryRequirement req) {
  final map = registries.cartography.worldMapById(req.worldMapId);
  return [
    for (final id in req.poiIds) map?.poiById(id)?.name ?? id.name,
  ].join(', ');
}

String _dungeonName(Registries registries, MelvorId id) {
  for (final dungeon in registries.dungeons.all) {
    if (dungeon.id == id) return dungeon.name;
  }
  return id.name.replaceAll('_', ' ');
}

/// The icon that best stands for [req], or null for a text-only line.
String? _requirementIcon(ShopRequirement req, Registries registries) =>
    switch (req) {
      SkillLevelRequirement(:final skill) ||
      AbyssalLevelRequirement(:final skill) => skill.assetPath,
      SlayerItemRequirement(:final itemId) ||
      ItemFoundRequirement(
        :final itemId,
      ) => registries.items.byId(itemId).media,
      DungeonCompletionRequirement(:final dungeonId) =>
        registries.dungeons.all
            .where((dungeon) => dungeon.id == dungeonId)
            .firstOrNull
            ?.media,
      _ => null,
    };

/// One line per unmet requirement, in the unmet-requirement color, each
/// with an icon where one fits.
class UnmetRequirements extends StatelessWidget {
  const UnmetRequirements({
    required this.requirements,
    required this.registries,
    super.key,
  });

  final List<ShopRequirement> requirements;
  final Registries registries;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: Style.unmetRequirementColor, fontSize: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final req in requirements)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_requirementIcon(req, registries) case final icon?) ...[
                CachedImage(assetPath: icon, size: 14),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(describeRequirement(req, registries), style: style),
              ),
            ],
          ),
      ],
    );
  }
}
