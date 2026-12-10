import 'dart:math';

import 'package:logic/src/activity/mining_persistent_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

const _miningSwingDuration = Duration(seconds: 3);

enum RockType { essence, ore }

/// Parses a Melvor category ID to determine the RockType.
RockType parseRockType(String? category) {
  if (category == 'melvorD:Essence') {
    return RockType.essence;
  }
  return RockType.ore;
}

/// A Melvor mining category (Ore, Essence, Gem, and the abyssal ones), with
/// whether mining its rocks can turn up gem veins (Melvor: `MiningCategory`).
@immutable
class MiningCategory {
  const MiningCategory({
    required this.id,
    this.givesGemVeins = false,
    this.givesAbyssalGemVeins = false,
  });

  factory MiningCategory.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => MiningCategory(
    id: MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    ),
    givesGemVeins: json['givesGemVeins'] as bool? ?? false,
    givesAbyssalGemVeins: json['givesAbyssalGemVeins'] as bool? ?? false,
  );

  final MelvorId id;

  /// Whether mining a level 100+ rock of this category rolls for a gem vein
  /// (Melvor: `Mining.rollForRandomGemVein`).
  final bool givesGemVeins;

  /// Whether mining a rock of this category rolls for an abyssal gem vein
  /// (Melvor: `Mining.rollForRandomAbyssalGemVein`).
  final bool givesAbyssalGemVeins;
}

/// A mining rock action parsed from Melvor data.
///
/// Mining actions have rock HP and respawn mechanics.
@immutable
class MiningAction extends SkillAction {
  MiningAction({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required super.recipe,
    required int respawnSeconds,
    required this.rockType,
    required this.category,
    required this.productId,
    required this.baseQuantity,
    required this.hasPassiveRegen,
    required this.giveGems,
    required this.media,
    this.superiorGemChancePercent,
    this.gemReplacementId,
    this.totalMasteryRequired = 0,
    this.isVeinRock = false,
    this.gemVeinWeight,
    this.abyssalGemVeinWeight,
    super.placement,
  }) : respawnTime = Duration(seconds: respawnSeconds),
       super(skill: Skill.mining, duration: _miningSwingDuration);

  factory MiningAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    required MiningCategory Function(MelvorId categoryId) categoryById,
    MelvorId? gemReplacementId,
  }) {
    final productId = MelvorId.fromJsonWithNamespace(
      json['productId'] as String,
      defaultNamespace: namespace,
    );
    final baseRespawnInterval = json['baseRespawnInterval'] as int;
    final baseQuantity = json['baseQuantity'] as int? ?? 1;
    final category = json['category'] as String?;
    // Demo-era rocks name their category by `type` (Melvor: `MiningRock`).
    final categoryId = category != null
        ? MelvorId.fromJsonWithNamespace(category, defaultNamespace: namespace)
        : MelvorId('melvorD:${json['type'] as String? ?? 'Ore'}');

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    return MiningAction(
      id: ActionId(Skill.mining.id, localId),
      name: json['name'] as String,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      recipe: Recipe(outputs: {productId: baseQuantity}),
      respawnSeconds: baseRespawnInterval ~/ 1000,
      rockType: parseRockType(category),
      category: categoryById(categoryId),
      productId: productId,
      baseQuantity: baseQuantity,
      hasPassiveRegen: json['hasPassiveRegen'] as bool? ?? true,
      giveGems: json['giveGems'] as bool? ?? true,
      media: json['media'] as String,
      superiorGemChancePercent: (json['superiorGemChance'] as num?)?.toDouble(),
      gemReplacementId: gemReplacementId,
      totalMasteryRequired: json['totalMasteryRequired'] as int? ?? 0,
      isVeinRock: json['fixedMaxHP'] != null,
      gemVeinWeight: json['gemVeinWeight'] as int?,
      abyssalGemVeinWeight: json['abyssalGemVeinWeight'] as int?,
      placement: RealmPlacement.fromJson(json, namespace: namespace),
    );
  }

  /// The type of rock (ore or essence).
  final RockType rockType;

  /// The Melvor mining category this rock belongs to.
  final MiningCategory category;

  /// Whether this rock's HP comes only from veins: gem veins (Onyx, Oricha,
  /// Cerulean and the abyssal gems) and astrology finds (Meteorite and the
  /// starfall ores). It starts empty, never regenerates or respawns, and
  /// each swing spends one HP (Melvor: rocks with `fixedMaxHP`).
  final bool isVeinRock;

  /// This rock's weight when a gem vein is found, or null when gem veins
  /// never land on it (Melvor: `MiningRock.gemVeinWeight`).
  final int? gemVeinWeight;

  /// This rock's weight when an abyssal gem vein is found, or null when
  /// they never land on it (Melvor: `MiningRock.abyssalGemVeinWeight`).
  final int? abyssalGemVeinWeight;

  /// Whether mining this rock rolls for a gem vein: a level 100+ rock in a
  /// category that gives them (Melvor: `Mining.rollForRandomGemVein`).
  bool get rollsGemVeins => unlockLevel >= 100 && category.givesGemVeins;

  /// Whether mining this rock rolls for an abyssal gem vein (Melvor:
  /// `Mining.rollForRandomAbyssalGemVein`).
  bool get rollsAbyssalGemVeins => category.givesAbyssalGemVeins;

  /// Time for the rock to respawn after being depleted.
  final Duration respawnTime;

  /// The Melvor product ID (e.g., "melvorD:Copper_Ore").
  final MelvorId productId;

  /// Base quantity of ore produced per mining action.
  final int baseQuantity;

  /// Whether the rock passively regenerates HP.
  final bool hasPassiveRegen;

  /// Whether the miningGemChance modifier raises this rock's gem chance.
  ///
  /// Every rock rolls the base 1% gem chance (`Mining.getRockGemChance`);
  /// this only gates the modifier.
  final bool giveGems;

  /// Percent chance per swing of a superior gem (Onyx, Oricha, Cerulean,
  /// Zephyte), or null when the rock never gives them. Throne of the
  /// Herald's gem rocks have 10%; Meteorite has 0, reachable only through
  /// the qualitySuperiorGemChance modifier.
  final double? superiorGemChancePercent;

  /// The item this rock gives in place of a random gem: Runestone for Pure
  /// Essence (`Mining.addRandomGemReward`).
  final MelvorId? gemReplacementId;

  /// The media path for the rock icon.
  final String media;

  /// The sum of Mining mastery levels needed to mine this rock, on top of
  /// its level: 270 for Dragonite (Melvor: rockTicking.js
  /// `isMasteryActionUnlocked`).
  final int totalMasteryRequired;

  /// Number of ticks for the rock to respawn.
  int get respawnTicks => ticksFromDuration(respawnTime);

  /// Ticks for the rock to respawn when the `miningNodeRespawnInterval`
  /// modifier changes the interval by [intervalPercent], never under 250ms
  /// (Melvor: `Mining.startRespawningRock`).
  int respawnTicksWith({required int intervalPercent}) {
    if (intervalPercent == 0) return respawnTicks;
    final ms = respawnTime.inMilliseconds * (100 + intervalPercent) ~/ 100;
    return (max(ms, 250) + msPerTick - 1) ~/ msPerTick;
  }

  /// Rock HP before modifiers (Melvor: `Mining.baseRockHP`).
  static const int baseHp = 5;

  /// The Melvor mining category this rock belongs to, for category-scoped
  /// modifiers such as `noMiningNodeDamageChance`.
  @override
  MelvorId get categoryId => category.id;

  /// The most HP this rock can have: [baseHp] plus `flatMiningNodeHP`, which
  /// carries the +1 per mastery level bonus, the Mining Skillcape, pets and
  /// agility obstacles. Never below 1 (Melvor: `Mining.getRockMaxHP`).
  int maxHp(ModifierAccessors modifiers) =>
      max(1, baseHp + modifiers.flatMiningNodeHP(actionId: id.localId));

  /// Returns progress (0.0 to 1.0) toward respawn completion, or null if
  /// not respawning.
  double? respawnProgress(MiningState miningState) {
    final remaining = miningState.respawnTicksRemaining;
    if (remaining == null) return null;
    return 1.0 - (remaining / respawnTicks);
  }
}

/// Registry for mining skill data.
@immutable
class MiningRegistry {
  const MiningRegistry(this.actions) : _byId = null;

  const MiningRegistry._withCache(this.actions, this._byId);

  /// All mining rock actions.
  final List<MiningAction> actions;

  final Map<MelvorId, MiningAction>? _byId;

  Map<MelvorId, MiningAction> get _actionMap {
    if (_byId != null) return _byId;
    return {for (final a in actions) a.id.localId: a};
  }

  /// Look up a mining action by its local ID.
  MiningAction? byId(MelvorId localId) => _actionMap[localId];

  /// The rock a gem vein lands on, picked by `gemVeinWeight` (Melvor:
  /// `Mining.getRandomGemVein`), or null when no rock takes gem veins.
  MiningAction? pickGemVeinRock(Random random) =>
      _pickWeighted(random, (rock) => rock.gemVeinWeight);

  /// The rock an abyssal gem vein lands on, picked by
  /// `abyssalGemVeinWeight` (Melvor: `Mining.getRandomAbyssalGemVein`).
  MiningAction? pickAbyssalGemVeinRock(Random random) =>
      _pickWeighted(random, (rock) => rock.abyssalGemVeinWeight);

  MiningAction? _pickWeighted(
    Random random,
    int? Function(MiningAction rock) weightOf,
  ) {
    var total = 0;
    for (final rock in actions) {
      total += weightOf(rock) ?? 0;
    }
    if (total <= 0) return null;
    var roll = random.nextInt(total);
    for (final rock in actions) {
      final weight = weightOf(rock) ?? 0;
      if (roll < weight) return rock;
      roll -= weight;
    }
    throw StateError('unreachable: weighted roll out of range');
  }

  /// Create a cached version for faster lookups.
  MiningRegistry withCache() {
    if (_byId != null) return this;
    return MiningRegistry._withCache(actions, _actionMap);
  }
}
