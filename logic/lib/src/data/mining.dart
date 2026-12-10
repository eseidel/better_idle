import 'dart:math';

import 'package:logic/src/activity/mining_persistent_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/drop.dart';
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

/// The rock Astrology locates meteorites for (Melvor:
/// `Mining.addMeteoriteVein`).
const meteoriteRockId = MelvorId('melvorTotH:Meteorite_Ore');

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
    required this.productId,
    required this.baseQuantity,
    required this.hasPassiveRegen,
    required this.giveGems,
    required this.media,
    this.superiorGemChancePercent,
    this.abyssalGemChancePercent,
    this.gemReplacementId,
    this.totalMasteryRequired = 0,
    this.fixedMaxHp,
    this.gemVeinWeight = 0,
    this.givesGemVeins = false,
    this.abyssalGemVeinWeight = 0,
    this.givesAbyssalGemVeins = false,
    super.placement,
  }) : respawnTime = Duration(seconds: respawnSeconds),
       super(skill: Skill.mining, duration: _miningSwingDuration);

  factory MiningAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    MelvorId? gemReplacementId,
    bool givesGemVeins = false,
    bool givesAbyssalGemVeins = false,
  }) {
    final productId = MelvorId.fromJsonWithNamespace(
      json['productId'] as String,
      defaultNamespace: namespace,
    );
    final baseRespawnInterval = json['baseRespawnInterval'] as int;
    final baseQuantity = json['baseQuantity'] as int? ?? 1;
    final category = json['category'] as String?;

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
      productId: productId,
      baseQuantity: baseQuantity,
      hasPassiveRegen: json['hasPassiveRegen'] as bool? ?? true,
      giveGems: json['giveGems'] as bool? ?? true,
      media: json['media'] as String,
      superiorGemChancePercent: (json['superiorGemChance'] as num?)?.toDouble(),
      abyssalGemChancePercent: (json['abyssalGemChance'] as num?)?.toDouble(),
      gemReplacementId: gemReplacementId,
      totalMasteryRequired: json['totalMasteryRequired'] as int? ?? 0,
      fixedMaxHp: json['fixedMaxHP'] as int?,
      gemVeinWeight: json['gemVeinWeight'] as int? ?? 0,
      givesGemVeins: givesGemVeins,
      abyssalGemVeinWeight: json['abyssalGemVeinWeight'] as int? ?? 0,
      givesAbyssalGemVeins: givesAbyssalGemVeins,
      placement: RealmPlacement.fromJson(json, namespace: namespace),
    );
  }

  /// The type of rock (ore or essence).
  final RockType rockType;

  /// Set for a vein: a rock with no HP of its own that has only the HP
  /// found for it, never regenerates and never respawns. Throne of the
  /// Herald's gem rocks (Onyx, Oricha, Cerulean) and Meteorite are veins
  /// (Melvor: `MiningRock.fixedMaxHP`).
  final int? fixedMaxHp;

  /// Whether this rock is a vein (see [fixedMaxHp]).
  bool get isVein => fixedMaxHp != null;

  /// This gem vein's weight when a gem vein is found, or 0 if it isn't one
  /// (Melvor: `Mining.getRandomGemVein`).
  final int gemVeinWeight;

  /// Whether mining this rock can find a gem vein: a level 100+ rock in a
  /// category that gives gem veins, Ore (Melvor: `rollForRandomGemVein`).
  final bool givesGemVeins;

  /// This abyssal gem vein's weight when an abyssal gem vein is found, or 0
  /// if it isn't one (Melvor: `Mining.getRandomAbyssalGemVein`).
  final int abyssalGemVeinWeight;

  /// Whether mining this rock can find an abyssal gem vein: any rock in a
  /// category that gives them, the abyssal ores (Melvor:
  /// `rollForRandomAbyssalGemVein`).
  final bool givesAbyssalGemVeins;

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

  /// Percent chance per swing of an abyssal gem (Nightopal, Shadowpearl,
  /// Moonstone, Voidheart), or null when the rock never gives them. The
  /// abyssal ores and outcrops have 1%, raised by the abyssalGemChance
  /// modifier (Melvor: `Mining.getRockAbyssalGemChance`).
  final double? abyssalGemChancePercent;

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
  MelvorId get categoryId => switch (rockType) {
    RockType.essence => const MelvorId('melvorD:Essence'),
    RockType.ore => const MelvorId('melvorD:Ore'),
  };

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

  /// A gem is doubled on the doubling chance alone
  /// (Mining.addRandomGemReward, `chanceToDoubleGems`).
  @override
  ItemDoubling doublingOf(Droppable drop) =>
      drop is MiningGemDrop ? ItemDoubling.chance : super.doublingOf(drop);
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

  /// The gem veins a mining swing can find, with their weights.
  Iterable<MiningAction> get gemVeins =>
      actions.where((a) => a.gemVeinWeight > 0);

  /// The abyssal gem veins a mining swing can find, with their weights.
  Iterable<MiningAction> get abyssalGemVeins =>
      actions.where((a) => a.abyssalGemVeinWeight > 0);

  /// The Meteorite vein Astrology can locate, if Throne of the Herald is
  /// loaded.
  MiningAction? get meteorite => byId(meteoriteRockId);

  /// Create a cached version for faster lookups.
  MiningRegistry withCache() {
    if (_byId != null) return this;
    return MiningRegistry._withCache(actions, _actionMap);
  }
}
