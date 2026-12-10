import 'dart:math';

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:logic/src/data/combat_rules.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/data_packages.dart'
    show gameModeEntryRequirementsKey;
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart' show ItemCost, ShopRequirement;
import 'package:logic/src/state.dart' show CombatType;
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/modifier.dart' show ModifierDataSet;
import 'package:meta/meta.dart';

/// Combat stats for a player or monster.
@immutable
class Stats {
  const Stats({
    required this.minHit,
    required this.maxHit,
    required this.damageReduction,
    required this.attackSpeed,
  });

  /// Minimum damage dealt per attack.
  final int minHit;

  /// Maximum damage dealt per attack.
  final int maxHit;

  /// Percentage of damage reduced (0.0 to 1.0).
  final double damageReduction;

  /// Seconds between attacks.
  final double attackSpeed;

  /// Roll a random damage value between minHit and maxHit (inclusive).
  int rollDamage(Random random) {
    if (minHit == maxHit) return minHit;
    return minHit + random.nextInt((maxHit - minHit) + 1);
  }
}

/// [Stats] with the accuracy and evasion ratings hit chances read: what
/// the player and monsters both have.
abstract class CombatantStats extends Stats {
  const CombatantStats({
    required super.minHit,
    required super.maxHit,
    required super.damageReduction,
    required super.attackSpeed,
    required this.accuracy,
    required this.meleeEvasion,
    required this.rangedEvasion,
    required this.magicEvasion,
  });

  /// Accuracy rating.
  final int accuracy;

  /// Melee evasion rating.
  final int meleeEvasion;

  /// Ranged evasion rating.
  final int rangedEvasion;

  /// Magic evasion rating.
  final int magicEvasion;

  /// The mean of the three evasion ratings (Character.computeEvasion).
  double get averageEvasion =>
      (meleeEvasion + rangedEvasion + magicEvasion) / 3;
}

/// Monster levels used for combat calculations.
@immutable
class MonsterLevels {
  const MonsterLevels({
    required this.hitpoints,
    required this.attack,
    required this.strength,
    required this.defense,
    required this.ranged,
    required this.magic,
    this.corruption = 0,
  });

  factory MonsterLevels.fromJson(Map<String, dynamic> json) {
    return MonsterLevels(
      hitpoints: json['Hitpoints'] as int,
      attack: json['Attack'] as int,
      strength: json['Strength'] as int,
      // The json uses the british spelling of defense.
      defense: json['Defence'] as int, // cspell:disable-line
      ranged: json['Ranged'] as int,
      magic: json['Magic'] as int,
      corruption: json['Corruption'] as int? ?? 0,
    );
  }

  final int hitpoints;
  final int attack;
  final int strength;
  final int defense;
  final int ranged;
  final int magic;

  /// How readily the monster corrupts itself (Into the Abyss); 0 for a
  /// monster that never does. It is the monster's abyssal Corruption level
  /// (`Enemy.computeAbyssalLevels`).
  final int corruption;

  /// The levels in the same shape [MonsterLevels.fromJson] reads.
  Map<String, dynamic> toJson() => {
    'Hitpoints': hitpoints,
    'Attack': attack,
    'Strength': strength,
    'Defence': defense, // cspell:disable-line
    'Ranged': ranged,
    'Magic': magic,
    if (corruption != 0) 'Corruption': corruption,
  };

  /// A level by Melvor's skill name (`Hitpoints`, `Defence`, ...); 0 for a
  /// skill monsters don't have.
  int byMelvorName(String skill) => switch (skill) {
    'Hitpoints' => hitpoints,
    'Attack' => attack,
    'Strength' => strength,
    'Defence' => defense, // cspell:disable-line
    'Ranged' => ranged,
    'Magic' => magic,
    'Corruption' => corruption,
    _ => 0,
  };

  /// Calculates the combat level using the Melvor formula.
  /// Combat level = (Defense + Hitpoints + floor(Prayer / 2)) / 4
  ///              + max(Attack + Strength, Ranged * 1.5, Magic * 1.5) * 0.325
  int get combatLevel {
    final base = (defense + hitpoints) / 4;
    final melee = attack + strength;
    final rangedContrib = ranged * 1.5;
    final magicContrib = magic * 1.5;
    final maxOffense = [
      melee.toDouble(),
      rangedContrib,
      magicContrib,
    ].reduce((a, b) => a > b ? a : b);
    return (base + maxOffense * 0.325).floor();
  }
}

/// Bones dropped by a monster on death.
/// Each monster only drops one kind of bones, up to a specific quantity.
@immutable
class BonesDrop {
  const BonesDrop({required this.itemId, required this.quantity});

  factory BonesDrop.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return BonesDrop(
      itemId: MelvorId.fromJsonWithNamespace(
        json['itemID'] as String,
        defaultNamespace: namespace,
      ),
      quantity: json['quantity'] as int,
    );
  }

  final MelvorId itemId;
  final int quantity;
}

/// Type of attack the monster uses.
enum AttackType {
  melee,
  ranged,
  magic,
  random;

  factory AttackType.fromJson(String value) {
    return AttackType.values.firstWhere((e) => e.name == value);
  }

  /// Returns the corresponding CombatType for this attack type.
  ///
  /// A monster with a [random] attack type rolls a real one each spawn
  /// ([CombatAction.rollAttackType]); unrolled, it counts as melee.
  CombatType get combatType => switch (this) {
    AttackType.melee || AttackType.random => CombatType.melee,
    AttackType.ranged => CombatType.ranged,
    AttackType.magic => CombatType.magic,
  };
}

/// A combat action for fighting a specific monster.
/// Unlike skill actions, combat doesn't complete after a duration - attacks
/// happen on timers and the action continues until stopped or player dies.
@immutable
class CombatAction extends Action {
  const CombatAction({
    required super.id,
    required super.name,
    required this.levels,
    required this.attackType,
    required this.attackSpeed,
    required this.lootChance,
    required this.minGpDrop,
    required this.maxGpDrop,
    this.bones,
    this.lootTable,
    this.media,
    this.canSlayer = true,
    this.isBoss = false,
    this.ignoreCompletion = false,
    this.killPet,
    this.equipmentStats = EquipmentStats.empty,
    this.damageType = DamageType.normal,
    this.attackSpellMaxHit,
    this.passives = const [],
    this.combatEffects = const [],
    this.barrierPercent = 0,
    AttackSelection? attacks,
  }) : _attacks = attacks,
       super(skill: Skill.attack);

  /// Parses a monster from Melvor JSON.
  ///
  /// [spells] resolves the monster's `selectedSpell` for magic attacks and
  /// [combatEffects] its passives and special attacks.
  factory CombatAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    SpellRegistry? spells,
    CombatEffectRegistry? combatEffects,
  }) {
    final levels = MonsterLevels.fromJson(
      json['levels'] as Map<String, dynamic>,
    );

    // Parse attack speed from equipmentStats.
    final equipmentStats = json['equipmentStats'] as List<dynamic>? ?? [];
    var attackSpeed = 2.4; // Default attack speed in seconds
    for (final stat in equipmentStats) {
      final statMap = stat as Map<String, dynamic>;
      if (statMap['key'] == 'attackSpeed') {
        // Value is in milliseconds, convert to seconds
        attackSpeed = (statMap['value'] as int) / 1000;
        break;
      }
    }

    // Parse currency drops for GP.
    final currencyDrops = json['currencyDrops'] as List<dynamic>? ?? [];
    var minGp = 0;
    var maxGp = 0;
    for (final drop in currencyDrops) {
      final dropMap = drop as Map<String, dynamic>;
      final currencyId = dropMap['currencyID'] as String;
      if (currencyId == 'melvorD:GP') {
        minGp = dropMap['min'] as int;
        maxGp = dropMap['max'] as int;
        break;
      }
    }

    // Parse bones drop.
    BonesDrop? bones;
    final bonesJson = json['bones'] as Map<String, dynamic>?;
    if (bonesJson != null) {
      bones = BonesDrop.fromJson(bonesJson, namespace: namespace);
    }

    // Parse loot table.
    Droppable? lootTable;
    final lootTableJson = json['lootTable'] as List<dynamic>? ?? [];
    final lootChanceRaw = json['lootChance'];
    final lootChance = lootChanceRaw is int
        ? lootChanceRaw
        : (lootChanceRaw as num?)?.toInt() ?? 0;
    if (lootTableJson.isNotEmpty && lootChance > 0) {
      final entries = lootTableJson
          .map(
            (lootJson) =>
                DropTableEntry.fromJson(lootJson as Map<String, dynamic>),
          )
          .toList();
      // lootChance is a percentage (0-100), convert to rate (0-1)
      lootTable = DropChance(DropTable(entries), rate: lootChance / 100);
    }

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    final selectedSpell = json['selectedSpell'] as String?;
    final attackSpellMaxHit = selectedSpell == null
        ? null
        : spells
              ?.attackSpell(
                MelvorId.fromJsonWithNamespace(
                  selectedSpell,
                  defaultNamespace: namespace,
                ),
              )
              ?.maxHit;
    return CombatAction(
      id: ActionId(Skill.combat.id, localId),
      name: json['name'] as String,
      levels: levels,
      attackType: AttackType.fromJson(json['attackType'] as String),
      attackSpeed: attackSpeed,
      lootChance: lootChance,
      minGpDrop: minGp,
      maxGpDrop: maxGp,
      bones: bones,
      lootTable: lootTable,
      media: json['media'] as String?,
      canSlayer: json['canSlayer'] as bool? ?? true,
      isBoss: json['isBoss'] as bool? ?? false,
      ignoreCompletion: json['ignoreCompletion'] as bool? ?? false,
      killPet: MonsterKillPet.maybeFromJson(json['pet'], namespace: namespace),
      equipmentStats: EquipmentStats.fromJson(
        json['equipmentStats'] as List<dynamic>?,
        namespace: namespace,
      ),
      damageType: DamageType.fromJsonField(
        json['damageType'],
        namespace: namespace,
      ),
      attackSpellMaxHit: attackSpellMaxHit,
      barrierPercent: json['barrierPercent'] as num? ?? 0,
      passives: [
        if (combatEffects != null)
          for (final id in json['passives'] as List<dynamic>? ?? const [])
            combatEffects.passive(
              MelvorId.fromJsonWithNamespace(
                id as String,
                defaultNamespace: namespace,
              ),
            ),
      ],
      attacks: combatEffects == null
          ? null
          : _attackSelection(json, combatEffects, namespace: namespace),
      combatEffects: [
        for (final applicator
            in json['combatEffects'] as List<dynamic>? ?? const [])
          EffectApplicator.fromJson(
            applicator as Map<String, dynamic>,
            namespace: namespace,
          ),
      ],
    );
  }

  /// The monster's special attacks with their chances: its
  /// `overrideSpecialChances` where given, else each attack's default.
  static AttackSelection _attackSelection(
    Map<String, dynamic> json,
    CombatEffectRegistry combatEffects, {
    required String namespace,
  }) {
    final ids = json['specialAttacks'] as List<dynamic>? ?? const [];
    if (ids.isEmpty) return AttackSelection.none;
    final overrides = json['overrideSpecialChances'] as List<dynamic>?;
    return AttackSelection([
      for (final (index, id) in ids.indexed)
        _chance(
          combatEffects.attack(
            MelvorId.fromJsonWithNamespace(
              id as String,
              defaultNamespace: namespace,
            ),
          ),
          overrides?[index] as num?,
        ),
    ]);
  }

  static AttackChance _chance(SpecialAttack attack, num? chance) =>
      (attack: attack, chance: chance ?? attack.defaultChance);

  /// The monster's levels
  final MonsterLevels levels;

  /// The type of attack this monster uses; [AttackType.random] rolls one
  /// each spawn ([rollAttackType]).
  final AttackType attackType;

  /// The attack type for one spawn (Enemy.computeAttackType): a monster
  /// with a [AttackType.random] attack type rolls melee, ranged or magic;
  /// null for any other monster, which keeps its own.
  AttackType? rollAttackType(Random random) => attackType == AttackType.random
      ? const [AttackType.melee, AttackType.ranged, AttackType.magic][random
            .nextInt(3)]
      : null;

  /// The attack type this monster fights with, given the type it [rolled]
  /// at spawn: its own, or for a [AttackType.random] monster the rolled one
  /// (melee before any roll).
  AttackType attackTypeFor(AttackType? rolled) =>
      attackType == AttackType.random ? rolled ?? AttackType.melee : attackType;

  /// Seconds between attacks.
  final double attackSpeed;

  /// Chance (0-100) that the loot table drops something.
  final int lootChance;

  /// Minimum GP dropped on kill.
  final int minGpDrop;

  /// Maximum GP dropped on kill.
  final int maxGpDrop;

  /// Bones dropped on kill (null if no bones).
  final BonesDrop? bones;

  /// The loot table for this monster (null if no loot).
  final Droppable? lootTable;

  /// The media path for the monster icon.
  final String? media;

  /// Whether this monster counts for slayer tasks.
  final bool canSlayer;

  /// Whether this monster is a boss.
  final bool isBoss;

  /// Whether this monster is left out of the monster log and completion.
  final bool ignoreCompletion;

  /// The pet for killing this monster enough times, if any.
  final MonsterKillPet? killPet;

  /// The monster's equipment stats (attack/defence/strength bonuses and
  /// damage reduction), which feed its combat stat formulas.
  final EquipmentStats equipmentStats;

  /// The damage the monster deals (`Monster.damageType`): Normal in the base
  /// game, Abyssal or Eternal for most of Into the Abyss's monsters.
  final DamageType damageType;

  /// Base max hit of the monster's selected attack spell, used when it
  /// attacks with magic. Null if it has no known spell.
  final double? attackSpellMaxHit;

  /// The monster's passives: permanent modifiers and effect applicators.
  final List<CombatPassive> passives;

  /// The monster's barrier as a percent of its max hitpoints
  /// (`Monster.barrierPercent`, Atlas of Discovery); 0 for none.
  final num barrierPercent;

  /// Whether the monster spawns with a barrier (`Monster.hasBarrier`).
  bool get hasBarrier => barrierPercent > 0;

  /// Effects the monster itself may apply (`Monster.combatEffects`), such
  /// as Random Evasion at the start of a fight. Melvor merges them with its
  /// passives' (Enemy.mergeEffectApplicators).
  final List<EffectApplicator> combatEffects;

  final AttackSelection? _attacks;

  /// The attacks the monster chooses between each turn.
  AttackSelection get attacks => _attacks ?? AttackSelection.none;

  /// The monster's max HP before modifiers with [numberMultiplier]
  /// (`GlobalState.numberMultiplier`) hit points per Hitpoints level
  /// (Character.computeMaxHP).
  int maxHp(int numberMultiplier) => levels.hitpoints * numberMultiplier;

  /// The monster's combat level.
  int get combatLevel => levels.combatLevel;

  /// Roll a random GP drop between minGpDrop and maxGpDrop (inclusive).
  int rollGpDrop(Random random) {
    if (minGpDrop >= maxGpDrop) return maxGpDrop;
    return minGpDrop + random.nextInt((maxGpDrop - minGpDrop) + 1);
  }
}

/// Somewhere the player fights: a combat area, slayer area, dungeon or
/// stronghold. Melvor: `CombatArea` and its subclasses.
abstract interface class CombatZone {
  MelvorId get id;
  String get name;
  String? get media;
  List<MelvorId> get monsterIds;

  /// What must be met before a fight here starts. Melvor:
  /// `CombatManager.checkAreaEntryRequirements`.
  List<ShopRequirement> get entryRequirements;

  /// Entry requirements that replace [entryRequirements] in a game mode,
  /// by mode id: Ancient Relics chains its dungeons one after another
  /// (`CombatArea.gamemodeEntryRequirements`). See [entryRequirementsIn].
  Map<MelvorId, List<ShopRequirement>> get gameModeEntryRequirements;

  /// The realm, allowed damage types and combat triangle of fights here.
  ZoneCombatRules get rules;
}

/// A [CombatZone]'s rules in a given game mode.
extension CombatZoneInGameMode on CombatZone {
  /// What must be met before a fight here starts in the game mode
  /// [gameModeId] (`CombatArea.entryRequirements`).
  List<ShopRequirement> entryRequirementsIn(MelvorId gameModeId) =>
      gameModeEntryRequirements[gameModeId] ?? entryRequirements;
}

/// Reads each game mode's entry requirements for an area, as
/// `applyDataModifications` resolved them, each list led by
/// [alwaysRequired] (a dungeon's `unlockRequirement`).
Map<MelvorId, List<ShopRequirement>> parseGameModeEntryRequirements(
  Map<String, dynamic> json, {
  required String namespace,
  List<ShopRequirement> alwaysRequired = const [],
}) => {
  for (final entry
      in (json[gameModeEntryRequirementsKey] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>())
    MelvorId.fromJsonWithNamespace(
      entry['gamemodeID'] as String,
      defaultNamespace: namespace,
    ): {
      ...alwaysRequired,
      ...ShopRequirement.parseEntryRequirements(
        entry['requirements'] as List<dynamic>,
        namespace: namespace,
      ),
    }.toList(),
};

/// A combat area containing multiple monsters.
@immutable
class CombatArea implements CombatZone {
  const CombatArea({
    required this.id,
    required this.name,
    required this.monsterIds,
    this.difficulty = const [],
    this.media,
    this.entryRequirements = const [],
    this.gameModeEntryRequirements = const {},
    this.rules = ZoneCombatRules.none,
  });

  factory CombatArea.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final monsterIds = (json['monsterIDs'] as List<dynamic>)
        .map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

    final difficultyRaw = json['difficulty'] as List<dynamic>? ?? [];
    final difficulty = difficultyRaw.map((e) => e as int).toList();

    return CombatArea(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      monsterIds: monsterIds,
      difficulty: difficulty,
      media: json['media'] as String?,
      entryRequirements: ShopRequirement.parseEntryRequirements(
        json['entryRequirements'] as List<dynamic>?,
        namespace: namespace,
      ),
      gameModeEntryRequirements: parseGameModeEntryRequirements(
        json,
        namespace: namespace,
      ),
      rules: ZoneCombatRules.fromJson(json, namespace: namespace),
    );
  }

  @override
  final MelvorId id;
  @override
  final String name;
  @override
  final List<MelvorId> monsterIds;
  final List<int> difficulty;
  @override
  final String? media;
  @override
  final List<ShopRequirement> entryRequirements;
  @override
  final Map<MelvorId, List<ShopRequirement>> gameModeEntryRequirements;
  @override
  final ZoneCombatRules rules;
}

/// Which category each combat area, slayer area, dungeon and stronghold is
/// listed under, in Melvor's listing order (`CombatAreaCategory`,
/// combatAreas.js).
///
/// An area's category scopes modifiers such as
/// `damageDealtToMonstersInArea`: `CombatArea.setCategory` adds it to the
/// area's modifier query.
class CombatAreaCategories {
  /// [categoryOf] maps each area to its category in listing order:
  /// categories in the order they are registered, areas in each category's
  /// order.
  CombatAreaCategories(Map<MelvorId, MelvorId> categoryOf)
    : _categoryOf = categoryOf,
      _order = {for (final (i, id) in categoryOf.keys.indexed) id: i};

  /// No categories (test registries).
  static final none = CombatAreaCategories(const {});

  final Map<MelvorId, MelvorId> _categoryOf;
  final Map<MelvorId, int> _order;

  /// The category [areaId] is listed under, or null if none lists it.
  MelvorId? categoryFor(MelvorId areaId) => _categoryOf[areaId];

  /// [areaId]'s position in Melvor's listing; areas no category lists sort
  /// after every listed one.
  int orderOf(MelvorId areaId) => _order[areaId] ?? _order.length;
}

/// Registry for combat areas.
@immutable
class CombatAreaRegistry {
  CombatAreaRegistry(List<CombatArea> areas) : _areas = areas {
    _byId = {for (final area in _areas) area.id: area};
  }

  final List<CombatArea> _areas;
  late final Map<MelvorId, CombatArea> _byId;

  /// Returns all combat areas.
  List<CombatArea> get all => _areas;

  /// Returns a combat area by ID, or null if not found.
  CombatArea? byId(MelvorId id) => _byId[id];
}

/// A pet the player earns by killing a monster [kills] times (Melvor:
/// `BaseManager.onEnemyDeath`, the monster's `pet`): the Golden Golbin.
@immutable
class MonsterKillPet {
  const MonsterKillPet({required this.petId, required this.kills});

  /// Parses a monster's `pet` ({id, quantity}) if present.
  static MonsterKillPet? maybeFromJson(
    Object? json, {
    required String namespace,
  }) {
    if (json == null) return null;
    final map = json as Map<String, dynamic>;
    return MonsterKillPet(
      petId: MelvorId.fromJsonWithNamespace(
        map['id'] as String,
        defaultNamespace: namespace,
      ),
      kills: map['quantity'] as int,
    );
  }

  final MelvorId petId;

  /// The kills that earn the pet.
  final int kills;
}

/// A 1-in-[weight] pet chance for completing a dungeon or stronghold, or
/// for a kill in a slayer area (Melvor: `PetManager.rollForPet`).
@immutable
class DungeonPetDrop {
  const DungeonPetDrop({required this.petId, required this.weight});

  factory DungeonPetDrop.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => DungeonPetDrop(
    petId: MelvorId.fromJsonWithNamespace(
      json['petID'] as String,
      defaultNamespace: namespace,
    ),
    weight: json['weight'] as int,
  );

  /// Parses [json] if present.
  static DungeonPetDrop? maybeFromJson(
    Object? json, {
    required String namespace,
  }) => json == null
      ? null
      : DungeonPetDrop.fromJson(
          json as Map<String, dynamic>,
          namespace: namespace,
        );

  final MelvorId petId;
  final int weight;
}

/// A dungeon (similar structure to combat area).
@immutable
class Dungeon implements CombatZone {
  const Dungeon({
    required this.id,
    required this.name,
    required this.monsterIds,
    this.difficulty = const [],
    this.rewardItemIds = const [],
    this.oneTimeRewardId,
    this.dropBones = true,
    this.media,
    this.pet,
    this.fixedPetClears = false,
    this.pauseOnBosses = false,
    this.entryRequirements = const [],
    this.gameModeEntryRequirements = const {},
    this.gameModeRewardItemIds = const {},
    this.bossOnlyPassiveIds = const [],
    this.nonBossPassiveIds = const [],
    this.eventId,
    this.rules = ZoneCombatRules.none,
  });

  factory Dungeon.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final monsterIds = (json['monsterIDs'] as List<dynamic>)
        .map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

    final difficultyRaw = json['difficulty'] as List<dynamic>? ?? [];
    final difficulty = difficultyRaw.map((e) => e as int).toList();

    final rewardItemIdsRaw = json['rewardItemIDs'] as List<dynamic>? ?? [];
    final rewardItemIds = rewardItemIdsRaw
        .map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

    final pet = DungeonPetDrop.maybeFromJson(json['pet'], namespace: namespace);
    final oneTimeRewardId = json['oneTimeRewardID'] as String?;
    final unlockRequirements = ShopRequirement.parseEntryRequirements(
      json['unlockRequirement'] as List<dynamic>?,
      namespace: namespace,
    );
    MelvorId id(Object? raw) => MelvorId.fromJsonWithNamespace(
      raw! as String,
      defaultNamespace: namespace,
    );

    return Dungeon(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      monsterIds: monsterIds,
      difficulty: difficulty,
      rewardItemIds: rewardItemIds,
      oneTimeRewardId: oneTimeRewardId == null
          ? null
          : MelvorId.fromJsonWithNamespace(
              oneTimeRewardId,
              defaultNamespace: namespace,
            ),
      dropBones: json['dropBones'] as bool? ?? true,
      media: json['media'] as String?,
      pet: pet,
      fixedPetClears: json['fixedPetClears'] as bool? ?? false,
      pauseOnBosses: json['pauseOnBosses'] as bool? ?? false,
      // Melvor hides a dungeon behind its `unlockRequirement` and refuses
      // to start it behind its `entryRequirements`; either way it can't be
      // fought, so both gate entry here.
      entryRequirements: {
        ...unlockRequirements,
        ...ShopRequirement.parseEntryRequirements(
          json['entryRequirements'] as List<dynamic>?,
          namespace: namespace,
        ),
      }.toList(),
      gameModeEntryRequirements: parseGameModeEntryRequirements(
        json,
        namespace: namespace,
        alwaysRequired: unlockRequirements,
      ),
      // Each mode's reward items, a later entry for a mode replacing an
      // earlier one (Dungeon.applyDataModification).
      gameModeRewardItemIds: {
        for (final reward
            in (json['gamemodeRewardItemIDs'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          id(reward['gamemodeID']): [
            for (final item in reward['rewardItemIDs'] as List<dynamic>)
              id(item),
          ],
      },
      bossOnlyPassiveIds: [
        for (final raw in json['bossOnlyPassives'] as List<dynamic>? ?? [])
          MelvorId.fromJsonWithNamespace(
            raw as String,
            defaultNamespace: namespace,
          ),
      ],
      nonBossPassiveIds: [
        for (final raw in json['nonBossPassives'] as List<dynamic>? ?? [])
          MelvorId.fromJsonWithNamespace(
            raw as String,
            defaultNamespace: namespace,
          ),
      ],
      eventId: switch (json['eventID']) {
        final String raw => MelvorId.fromJsonWithNamespace(
          raw,
          defaultNamespace: namespace,
        ),
        _ => null,
      },
      rules: ZoneCombatRules.fromJson(json, namespace: namespace),
    );
  }

  @override
  final MelvorId id;
  @override
  final String name;
  @override
  final List<MelvorId> monsterIds;
  final List<int> difficulty;

  @override
  final List<ShopRequirement> entryRequirements;

  @override
  final Map<MelvorId, List<ShopRequirement>> gameModeEntryRequirements;

  @override
  final ZoneCombatRules rules;

  /// Items rewarded on dungeon completion (e.g. chests, scrolls). See
  /// [rewardItemIdsIn].
  final List<MelvorId> rewardItemIds;

  /// Items a game mode adds to [rewardItemIds], by mode id: Ancient Relics
  /// hands out food boxes and the like (`Dungeon.gamemodeRewards`).
  final Map<MelvorId, List<MelvorId>> gameModeRewardItemIds;

  /// The items a completion rewards in the game mode [gameModeId]
  /// (`Dungeon.rewards`).
  List<MelvorId> rewardItemIdsIn(MelvorId gameModeId) => [
    ...rewardItemIds,
    ...?gameModeRewardItemIds[gameModeId],
  ];

  /// An item given on a completion while the player has never found it,
  /// e.g. Into the Mist's Beginning of the End.
  final MelvorId? oneTimeRewardId;

  /// Combat passives the dungeon's bosses get.
  final List<MelvorId> bossOnlyPassiveIds;

  /// Combat passives every other monster in the dungeon gets, e.g. Into the
  /// Mist's Afflicted.
  final List<MelvorId> nonBossPassiveIds;

  /// Whether monsters in this dungeon drop bones.
  final bool dropBones;

  @override
  final String? media;
  final DungeonPetDrop? pet;

  /// Whether [pet] comes after a fixed number of completions (its weight)
  /// instead of a 1-in-weight roll per completion.
  final bool fixedPetClears;

  /// Whether the run waits before each boss until the player resumes it
  /// (Melvor: `Dungeon.pauseOnBosses`, `CombatManager.spawnEnemy`).
  final bool pauseOnBosses;

  /// The [CombatEvent] selecting this dungeon starts instead of a run, e.g.
  /// Impending Darkness. Melvor: `Dungeon.event`, which
  /// `CombatManager.selectDungeon` starts in place of the fight.
  final MelvorId? eventId;
}

/// A multi-stage combat event fought across slayer areas: Impending
/// Darkness, the only one. Melvor: `CombatEvent` (combatManager.js).
@immutable
class CombatEvent {
  const CombatEvent({
    required this.id,
    required this.itemRewardIds,
    required this.petId,
    required this.slayerAreaIds,
    required this.passiveSelectionIds,
    required this.enemyPassiveIds,
    required this.bossPassiveIds,
    required this.firstBossMonsterId,
    required this.finalBossMonsterId,
  });

  factory CombatEvent.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId id(dynamic raw) => MelvorId.fromJsonWithNamespace(
      raw as String,
      defaultNamespace: namespace,
    );
    List<MelvorId> ids(String key) => [
      for (final raw in json[key] as List<dynamic>? ?? const []) id(raw),
    ];
    return CombatEvent(
      id: id(json['id']),
      itemRewardIds: ids('itemRewardIDs'),
      petId: id(json['petID']),
      slayerAreaIds: ids('slayerAreaIDs'),
      passiveSelectionIds: ids('passiveSelectionIDs'),
      enemyPassiveIds: ids('enemyPassives'),
      bossPassiveIds: ids('bossPassives'),
      firstBossMonsterId: id(json['firstBossMonster']),
      finalBossMonsterId: id(json['finalBossMonster']),
    );
  }

  /// The passive that makes slayer area effects stronger during the event
  /// (`CombatManager.getAreaEffectMagnitude`).
  static const strongerAreaEffectsPassiveId = MelvorId(
    'melvorF:EventPassive12',
  );

  /// How much [strongerAreaEffectsPassiveId] adds to an area effect's
  /// magnitude.
  static const strongerAreaEffectsBonus = 5;

  final MelvorId id;

  /// The item each stage grants when its last area is cleared, in stage
  /// order. The event has one stage per reward.
  final List<MelvorId> itemRewardIds;

  /// The pet unlocked by finishing the last stage.
  final MelvorId petId;

  /// The slayer areas every stage is fought across.
  final List<MelvorId> slayerAreaIds;

  /// The combat passives the player picks enemy buffs from, one per stage.
  final List<MelvorId> passiveSelectionIds;

  /// Passives every event monster gets except the two bosses.
  final List<MelvorId> enemyPassiveIds;

  /// Passives the last regular monster of each area gets.
  final List<MelvorId> bossPassiveIds;

  /// The boss that ends every stage but the last.
  final MelvorId firstBossMonsterId;

  /// The boss that ends the last stage.
  final MelvorId finalBossMonsterId;

  /// The enemy passive Melvor builds in code rather than data, because it
  /// grows with the event's stage.
  static const controlledAfflictionId = MelvorId(
    'melvorF:ControlledAffliction',
  );

  /// Controlled Affliction at [stage]: +50 flat max hitpoints and a 30%
  /// chance to inflict Affliction, growing by 50 and 5% each stage.
  /// Melvor: `ControlledAffliction` (passives.js).
  static CombatPassive controlledAffliction(int stage) =>
      _controlledAffliction[stage] ??= CombatPassive(
        id: controlledAfflictionId,
        name: 'Controlled Affliction',
        modifiers: ModifierDataSet.fromJson({
          'flatMaxHitpoints': 50 * (stage + 1),
        }, namespace: 'melvorD'),
        applicators: [
          EffectApplicator.fromJson({
            'effectID': 'melvorD:Affliction',
            'chance': 30 + 5 * stage,
          }, namespace: 'melvorD'),
        ],
      );

  // Memoized so every fight at a stage sees the same passive object, and
  // monster stats cached by passive stay cached.
  static final _controlledAffliction = <int, CombatPassive>{};

  /// How many stages the event has.
  int get stageCount => itemRewardIds.length;

  /// Whether [monsterId] is one of the event's bosses.
  bool isBoss(MelvorId monsterId) =>
      monsterId == firstBossMonsterId || monsterId == finalBossMonsterId;

  /// The boss closing [stage]: [finalBossMonsterId] on the last stage,
  /// [firstBossMonsterId] before it (`CombatManager.loadNextEnemy`).
  MelvorId bossForStage(int stage) =>
      stage == stageCount - 1 ? finalBossMonsterId : firstBossMonsterId;
}

/// Registry for dungeons.
@immutable
class DungeonRegistry {
  DungeonRegistry(List<Dungeon> dungeons) : _dungeons = dungeons {
    _byId = {for (final dungeon in _dungeons) dungeon.id: dungeon};
  }

  final List<Dungeon> _dungeons;
  late final Map<MelvorId, Dungeon> _byId;

  /// Returns all dungeons.
  List<Dungeon> get all => _dungeons;

  /// Returns a dungeon by ID.
  /// Throws [StateError] if the dungeon is not found.
  Dungeon byId(MelvorId id) {
    final dungeon = _byId[id];
    if (dungeon == null) {
      throw StateError('Missing dungeon with id: $id');
    }
    return dungeon;
  }
}

/// A stronghold difficulty. Harder tiers need the previous tier's
/// enhancements worn, give enemies stronger passives and reward better
/// enhancements. Melvor: `Stronghold.TierIDs`.
enum StrongholdTier {
  standard('Standard'),
  augmented('Augmented'),
  superior('Superior');

  const StrongholdTier(this.jsonName);

  /// The key Melvor's data and saves use for this tier.
  final String jsonName;

  static StrongholdTier fromJson(String json) =>
      values.firstWhere((tier) => tier.jsonName == json);
}

/// What one tier of a stronghold asks of the player and gives back.
@immutable
class StrongholdTierInfo {
  const StrongholdTierInfo({
    this.requiredItemIds = const [],
    this.passiveIds = const [],
    this.rewardItems = const [],
    this.rewardChance = 100,
  });

  factory StrongholdTierInfo.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId id(dynamic raw) => MelvorId.fromJsonWithNamespace(
      raw as String,
      defaultNamespace: namespace,
    );
    final rewards = json['rewards'] as Map<String, dynamic>? ?? const {};
    return StrongholdTierInfo(
      requiredItemIds: [
        for (final raw in json['requiredItems'] as List<dynamic>? ?? [])
          id(raw),
      ],
      passiveIds: [
        for (final raw in json['passives'] as List<dynamic>? ?? []) id(raw),
      ],
      rewardItems: [
        for (final raw in rewards['items'] as List<dynamic>? ?? [])
          ItemCost.fromJson(raw as Map<String, dynamic>, namespace: namespace),
      ],
      rewardChance: (rewards['chance'] as num? ?? 100).toDouble(),
    );
  }

  /// Items that must be worn to fight this tier, and stay worn throughout.
  final List<MelvorId> requiredItemIds;

  /// Combat passives the enemies get in this tier.
  final List<MelvorId> passiveIds;

  /// Items granted on completion, if the [rewardChance] roll succeeds.
  final List<ItemCost> rewardItems;

  /// Percent chance (0-100) that a completion grants [rewardItems].
  final double rewardChance;
}

/// A stronghold: a dungeon-like run of monsters fought at a chosen
/// [StrongholdTier].
@immutable
class Stronghold implements CombatZone {
  const Stronghold({
    required this.id,
    required this.name,
    required this.monsterIds,
    this.difficulty = const [],
    this.media,
    this.entryRequirements = const [],
    this.gameModeEntryRequirements = const {},
    this.tiers = const {StrongholdTier.standard: StrongholdTierInfo()},
    this.bossOnlyPassiveIds = const [],
    this.pet,
    this.rules = ZoneCombatRules.none,
  });

  factory Stronghold.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId id(dynamic raw) => MelvorId.fromJsonWithNamespace(
      raw as String,
      defaultNamespace: namespace,
    );
    final monsterIds = [
      for (final raw in json['monsterIDs'] as List<dynamic>) id(raw),
    ];

    final difficultyRaw = json['difficulty'] as List<dynamic>? ?? [];
    final difficulty = difficultyRaw.map((e) => e as int).toList();

    final tiersJson = json['tiers'] as Map<String, dynamic>? ?? const {};
    final petJson = json['pet'] as Map<String, dynamic>?;

    return Stronghold(
      id: id(json['id']),
      name: json['name'] as String,
      monsterIds: monsterIds,
      difficulty: difficulty,
      media: json['media'] as String?,
      entryRequirements: ShopRequirement.parseEntryRequirements(
        json['entryRequirements'] as List<dynamic>?,
        namespace: namespace,
      ),
      gameModeEntryRequirements: parseGameModeEntryRequirements(
        json,
        namespace: namespace,
      ),
      tiers: {
        for (final MapEntry(:key, :value) in tiersJson.entries)
          StrongholdTier.fromJson(key): StrongholdTierInfo.fromJson(
            value as Map<String, dynamic>,
            namespace: namespace,
          ),
      },
      bossOnlyPassiveIds: [
        for (final raw in json['bossOnlyPassives'] as List<dynamic>? ?? [])
          id(raw),
      ],
      pet: petJson == null
          ? null
          : DungeonPetDrop(
              petId: id(petJson['petID']),
              weight: petJson['weight'] as int,
            ),
      rules: ZoneCombatRules.fromJson(json, namespace: namespace),
    );
  }

  @override
  final MelvorId id;
  @override
  final String name;
  @override
  final List<MelvorId> monsterIds;
  final List<int> difficulty;
  @override
  final String? media;
  @override
  final List<ShopRequirement> entryRequirements;
  @override
  final Map<MelvorId, List<ShopRequirement>> gameModeEntryRequirements;
  @override
  final ZoneCombatRules rules;

  /// The tiers this stronghold can be fought at.
  final Map<StrongholdTier, StrongholdTierInfo> tiers;

  /// Combat passives the final monster gets, at every tier.
  final List<MelvorId> bossOnlyPassiveIds;

  /// The pet a [StrongholdTier.superior] completion can roll for.
  final DungeonPetDrop? pet;

  /// What [tier] of this stronghold asks for and gives.
  StrongholdTierInfo tier(StrongholdTier tier) =>
      tiers[tier] ??
      (throw ArgumentError('$name has no ${tier.jsonName} tier'));

  /// Display name of this stronghold at [tier], as Melvor shows it
  /// (`Stronghold.getTierName`).
  String nameAt(StrongholdTier tier) => switch (tier) {
    StrongholdTier.standard => name,
    StrongholdTier.augmented => 'Augmented $name',
    StrongholdTier.superior => 'Superior $name',
  };
}

/// Registry for strongholds.
@immutable
class StrongholdRegistry {
  StrongholdRegistry(List<Stronghold> strongholds)
    : _strongholds = strongholds {
    _byId = {for (final stronghold in _strongholds) stronghold.id: stronghold};
  }

  final List<Stronghold> _strongholds;
  late final Map<MelvorId, Stronghold> _byId;

  /// Returns all strongholds.
  List<Stronghold> get all => _strongholds;

  /// Returns a stronghold by ID.
  /// Throws [StateError] if the stronghold is not found.
  Stronghold byId(MelvorId id) {
    final stronghold = _byId[id];
    if (stronghold == null) {
      throw StateError('Missing stronghold with id: $id');
    }
    return stronghold;
  }
}

/// Unified registry for all combat-related data.
@immutable
class CombatRegistry {
  CombatRegistry({
    required List<CombatAction> monsters,
    required this.areas,
    required this.dungeons,
    required this.strongholds,
    this.randomMonsterPools = const {},
    CombatAreaCategories? areaCategories,
    List<CombatEvent> events = const [],
  }) : _monsters = monsters,
       areaCategories = areaCategories ?? CombatAreaCategories.none,
       _events = {for (final event in events) event.id: event} {
    _byId = {for (final m in _monsters) m.id.localId: m};
  }

  /// Creates a test registry with the given monsters and empty sub-registries.
  CombatRegistry.test(
    List<CombatAction> monsters, {
    Map<MelvorId, List<MelvorId>> randomMonsterPools = const {},
  }) : this(
         monsters: monsters,
         areas: CombatAreaRegistry(const []),
         dungeons: DungeonRegistry(const []),
         strongholds: StrongholdRegistry(const []),
         randomMonsterPools: randomMonsterPools,
       );

  /// The placeholder monster in Into the Mist's slots, replaced by a random
  /// monster from the `itmMonsters` pool each run.
  static const randomItmMonsterId = MelvorId('melvorF:RandomITM');

  /// The placeholder monster in the Lair of the Spider Queen's slots,
  /// replaced by a random monster from the `spiderLairMonsters` pool.
  static const randomSpiderLairMonsterId = MelvorId(
    'melvorTotH:RandomSpiderLair',
  );

  /// The data key of each random monster pool, by the placeholder it fills.
  /// Melvor wires these two by hand (`Game.registerDataPackage`).
  static const List<({MelvorId placeholder, String dataKey})>
  randomMonsterPoolKeys = [
    (placeholder: randomItmMonsterId, dataKey: 'itmMonsters'),
    (placeholder: randomSpiderLairMonsterId, dataKey: 'spiderLairMonsters'),
  ];

  /// Placeholder monster IDs mapped to the pool a real monster is drawn
  /// from when the placeholder comes up in a dungeon or stronghold.
  final Map<MelvorId, List<MelvorId>> randomMonsterPools;

  final List<CombatAction> _monsters;
  late final Map<MelvorId, CombatAction> _byId;

  /// All combat areas.
  final CombatAreaRegistry areas;

  /// All dungeons.
  final DungeonRegistry dungeons;

  /// All strongholds.
  final StrongholdRegistry strongholds;

  /// The category each combat area, slayer area, dungeon and stronghold is
  /// listed under.
  final CombatAreaCategories areaCategories;

  final Map<MelvorId, CombatEvent> _events;

  /// All combat events.
  Iterable<CombatEvent> get events => _events.values;

  /// Looks up a combat event by ID.
  /// Throws [StateError] if the event is not found.
  CombatEvent eventById(MelvorId id) =>
      _events[id] ?? (throw StateError('Missing combat event with id: $id'));

  /// The dungeon that starts [event], whose completion count finishing the
  /// event raises (`CombatManager.increaseEventProgress`), or null.
  Dungeon? dungeonForEvent(CombatEvent event) =>
      dungeons.all.where((dungeon) => dungeon.eventId == event.id).firstOrNull;

  /// All monsters.
  List<CombatAction> get monsters => _monsters;

  /// Look up a monster by its local ID.
  /// Throws [StateError] if the monster is not found.
  CombatAction monsterById(MelvorId localId) {
    final monster = _byId[localId];
    if (monster == null) {
      throw StateError('Missing monster with id: $localId');
    }
    return monster;
  }

  /// Returns [monsterIds] with each placeholder replaced by a monster drawn
  /// at random from its pool, as Melvor does for each Into the Mist and
  /// Spider Lair slot (CombatManager.loadNextEnemy). Returns [monsterIds]
  /// itself when it has no placeholders.
  List<MelvorId> rollMonsterIds(List<MelvorId> monsterIds, Random random) {
    if (!monsterIds.any(randomMonsterPools.containsKey)) return monsterIds;
    return [
      for (final id in monsterIds)
        switch (randomMonsterPools[id]) {
          final pool? => pool[random.nextInt(pool.length)],
          null => id,
        },
    ];
  }
}
