import 'dart:math';

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/types/drop.dart';
import 'package:meta/meta.dart';

/// Duration for all thieving actions.
const thievingDuration = Duration(seconds: 3);

/// Drop rate for area unique drops (e.g., Crate of Basic Supplies).
/// Confirmed: 1/500 per the Melvor wiki.
const double areaUniqueDropRate = 1 / 500;

/// Chance that a thieving loot table drops something (vs nothing).
const double lootTableDropChance = 0.75;

/// The Miner NPC, whose common drops can come with a random bar
/// (`thievingMinerRandomBarChance`).
const minerNpcId = MelvorId('melvorF:MINER');

/// Bob the Farmer, whose common drops can come with a Herb Sack
/// (`thievingFarmerHerbSackChance`).
const farmerNpcId = MelvorId('melvorF:BOB_THE_FARMER');

/// The Herb Sack (Melvor: the thieving data's `bearLeprechaunItem`).
const herbSackItemId = MelvorId('melvorF:Herb_Sack');

/// The Lumberjack, who gives Bird Nests instead of gold with Ent +
/// Leprechaun (`summoningSynergy_Ent_Leprechaun`).
const lumberjackNpcId = MelvorId('melvorF:LUMBERJACK');

/// The Fisherman, slower but richer with Octopus + Leprechaun
/// (`summoningSynergy_Octopus_Leprechaun`).
const fishermanNpcId = MelvorId('melvorF:FISHERMAN');

/// The Blighted Treant, whose Shadow Drake Nests come in larger stacks
/// with `flatDrakeNestsFromThievingTreant`.
const blightedTreantNpcId = MelvorId('melvorItA:BlightedTreant');

/// The Shadow Drake Nest.
const shadowDrakeNestItemId = MelvorId('melvorItA:Shadow_Drake_Nest');

/// The Withering Ruins, whose common drops can come with a random abyssal
/// bar (`randomBarThievingWitheringRuinsChance`).
const witheringRuinsAreaId = MelvorId('melvorItA:WitheringRuins');

/// The Bird Nest (Melvor: the thieving data's `entLeprechaunItem`).
const birdNestItemId = MelvorId('melvorD:Bird_Nest');

/// Thieving area - groups NPCs together.
/// May include area-level drops that apply to all NPCs in the area.
@immutable
class ThievingArea {
  const ThievingArea({
    required this.id,
    required this.name,
    required this.npcIds,
    this.uniqueDrops = const [],
    this.realm = Realm.melvor,
  });

  factory ThievingArea.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final npcIds = (json['npcIDs'] as List<dynamic>)
        .map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

    final uniqueDropsJson = json['uniqueDrops'] as List<dynamic>? ?? [];
    final uniqueDrops = <Drop>[];
    for (final dropJson in uniqueDropsJson) {
      final dropMap = dropJson as Map<String, dynamic>;
      final itemId = MelvorId.fromJsonWithNamespace(
        dropMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = dropMap['quantity'] as int? ?? 1;
      uniqueDrops.add(
        ThievingAreaDrop(itemId, count: quantity, rate: areaUniqueDropRate),
      );
    }

    return ThievingArea(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      npcIds: npcIds,
      uniqueDrops: uniqueDrops,
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
    );
  }

  final MelvorId id;
  final String name;

  /// The realm whose NPCs this area holds; the page lists the selected
  /// realm's areas.
  final Realm realm;
  final List<MelvorId> npcIds;

  /// Drops that apply to all NPCs in this area.
  final List<Drop> uniqueDrops;
}

/// A rare item any NPC can drop (`Thieving.generalRareItems` in
/// thieving2.js), optionally only from the [npcIds] listed.
@immutable
class ThievingGeneralRare {
  const ThievingGeneralRare({
    required this.drop,
    this.npcIds,
    this.realms = const {},
  });

  factory ThievingGeneralRare.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId id(Object? value) => MelvorId.fromJsonWithNamespace(
      value! as String,
      defaultNamespace: namespace,
    );
    final npcs = json['npcs'] as List<dynamic>?;
    return ThievingGeneralRare(
      // Chance is a percentage.
      drop: Drop(
        id(json['itemID']),
        rate: (json['chance'] as num).toDouble() / 100,
      ),
      npcIds: npcs?.map(id).toSet(),
      realms: {
        for (final realm in json['realms'] as List<dynamic>? ?? const [])
          Realm.fromJsonField(realm, namespace: namespace),
      },
    );
  }

  final Drop drop;

  /// The only NPCs that drop it, or null for every NPC.
  final Set<MelvorId>? npcIds;

  /// The realms whose NPCs drop it, or empty for every realm. Into the
  /// Abyss's general rares drop only from abyssal NPCs.
  final Set<Realm> realms;

  /// Whether pickpocketing [npcId], in [realm], can give this rare
  /// (Melvor: `isCorrectRealmForGeneralRareDrop` and `npcs`).
  bool appliesTo(MelvorId npcId, Realm realm) =>
      (realms.isEmpty || realms.contains(realm)) &&
      (npcIds?.contains(npcId) ?? true);
}

// TODO(eseidel): roll this into defaultRewards?
List<Droppable> _thievingRewards(
  SkillAction action,
  RecipeSelection selection,
) {
  final thievingAction = action as ThievingAction;
  final areaDrops = thievingAction.area.uniqueDrops;
  final npcUniqueDrop = thievingAction.uniqueDrop;
  final generalRares = thievingAction.generalRareDrops;
  final actionDropTable = thievingAction.dropTable;
  if (actionDropTable != null) {
    return [actionDropTable, ...areaDrops, ?npcUniqueDrop, ...generalRares];
  }
  assert(
    thievingAction.recipe.outputs.isEmpty,
    'ThievingAction ${thievingAction.name} has outputs but no drop table.',
  );
  return [...areaDrops, ?npcUniqueDrop, ...generalRares];
}

/// Thieving action with success/fail mechanics.
/// On success: grants each of its [ThievingAction.currencyDrops] and rolls
/// for drops. On failure: deals 1-maxHit damage and stuns the player.
/// Into the Abyss's NPCs can only be robbed with the damage types
/// they allow.
@immutable
class ThievingAction extends SkillAction {
  const ThievingAction({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required this.perception,
    required this.baseMaxHit,
    required this.currencyDrops,
    required this.area,
    this.allowedDamageTypes = const {},
    super.placement,
    super.recipe,
    this.dropTable,
    this.uniqueDrop,
    this.media,
    this.generalRareDrops = const [],
  }) : super(
         skill: Skill.thieving,
         duration: thievingDuration,
         rewardsAtLevel: _thievingRewards,
       );

  factory ThievingAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    required ThievingArea area,
    List<Drop> generalRareDrops = const [],
  }) {
    // Parse loot table using DropTableEntry.
    final lootTableJson = json['lootTable'] as List<dynamic>? ?? [];
    Droppable? dropTable;
    if (lootTableJson.isNotEmpty) {
      final entries = lootTableJson
          .map(
            (lootJson) => DropTableEntry.fromThievingJson(
              lootJson as Map<String, dynamic>,
              namespace: namespace,
            ),
          )
          .toList();
      dropTable = ThievingLootDrop(
        DropTable(entries),
        rate: lootTableDropChance,
      );
    }

    final perception = json['perception'] as int;

    // Parse NPC-specific unique drop (e.g., Lumberjack's Top).
    ThievingUniqueDrop? uniqueDrop;
    final uniqueDropJson = json['uniqueDrop'] as Map<String, dynamic>?;
    if (uniqueDropJson != null) {
      final itemId = MelvorId.fromJsonWithNamespace(
        uniqueDropJson['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = uniqueDropJson['quantity'] as int? ?? 1;
      uniqueDrop = ThievingUniqueDrop(
        itemId: itemId,
        count: quantity,
        perception: perception,
      );
    }

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    return ThievingAction(
      id: ActionId(Skill.thieving.id, localId),
      name: json['name'] as String,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      perception: perception,
      baseMaxHit: json['maxHit'] as num,
      currencyDrops: parseCurrencyStacks(
        json['currencyDrops'] as List<dynamic>?,
      ),
      allowedDamageTypes: {
        for (final id in json['allowedDamageTypeIDs'] as List<dynamic>? ?? [])
          DamageType.fromJsonField(id, namespace: namespace),
      },
      placement: RealmPlacement.fromJson(json, namespace: namespace),
      area: area,
      dropTable: dropTable,
      uniqueDrop: uniqueDrop,
      media: json['media'] as String?,
      generalRareDrops: generalRareDrops,
    );
  }

  /// NPC perception - used to calculate success rate.
  final int perception;

  /// The most damage a failure deals, in displayed hit points before the
  /// game mode's number multiplier (Melvor's `maxHit`, 2.2 for the Man).
  final num baseMaxHit;

  /// The most damage a failure deals with [numberMultiplier]
  /// (`GlobalState.numberMultiplier`) internal hit points per displayed one:
  /// floor(maxHit * numberMultiplier) (Thieving.failNPCPickpocket).
  int maxHit(int numberMultiplier) => (baseMaxHit * numberMultiplier).floor();

  /// The most of each currency a success grants; each rolls from its
  /// floor up to this (`ThievingNPC.currencyDrops`).
  final List<CurrencyStack> currencyDrops;

  /// The damage types the player must deal to pickpocket this NPC, or
  /// empty for any (Melvor: `ThievingNPC.allowedDamageTypes`).
  final Set<DamageType> allowedDamageTypes;

  /// Whether a player dealing [type] damage can pickpocket this NPC
  /// (Melvor: `ThievingNPC.canUseWithDamageType`).
  bool allowsDamageType(DamageType type) =>
      allowedDamageTypes.isEmpty || allowedDamageTypes.contains(type);

  /// The most of [currency] a success grants, 0 if it grants none.
  int maxCurrency(Currency currency) {
    for (final drop in currencyDrops) {
      if (drop.currency == currency) return drop.amount;
    }
    return 0;
  }

  /// The area this NPC belongs to.
  final ThievingArea area;

  /// The drop table for this NPC.
  final Droppable? dropTable;

  /// The NPC-specific unique drop (e.g., Lumberjack's Top).
  final ThievingUniqueDrop? uniqueDrop;

  /// The media path for the NPC icon.
  final String? media;

  /// Rare items any NPC can drop that this one does (Bobby's Pocket; the
  /// Thieving Shorts only from Throne of the Herald's NPCs).
  final List<Drop> generalRareDrops;

  /// Rolls damage dealt on failure, 1 to [maxHit] inclusive.
  int rollDamage(Random random, {required int numberMultiplier}) {
    final most = maxHit(numberMultiplier);
    if (most <= 1) return 1;
    return 1 + random.nextInt(most);
  }

  /// Rolls how much of [drop]'s currency a success grants, between the
  /// floor and [CurrencyStack.amount] inclusive.
  ///
  /// [minPercent] is the `minThievingCurrencyGain` modifier for that
  /// currency: the floor is that percentage of the maximum, and at least 1
  /// (Melvor: `getMinCurrencyRoll`).
  static int rollCurrency(
    CurrencyStack drop,
    Random random, {
    int minPercent = 0,
  }) {
    final most = drop.amount;
    final floor = currencyFloor(drop, minPercent: minPercent);
    if (most <= floor) return floor;
    return floor + random.nextInt(most - floor + 1);
  }

  /// The least [rollCurrency] gives for [drop]: [minPercent] of the
  /// maximum, and at least 1.
  static int currencyFloor(CurrencyStack drop, {int minPercent = 0}) =>
      max(1, drop.amount * minPercent ~/ 100);

  /// Rolls whether a pickpocket with [stealth] succeeds against this NPC.
  bool rollSuccess(Random random, int stealth) =>
      random.nextDouble() < thievingSuccessChance(stealth, perception);

  /// The bonus doubling chance, in percent, that [stealth] gives against
  /// this NPC (Melvor: `Thieving.getNPCSleightOfHand`).
  double sleightOfHandPercent(int stealth) =>
      perception <= 0 ? 0 : 100 * stealth / 4 / perception;

  /// A pickpocket's own items, its loot, uniques and Thieving's rare items,
  /// share one doubling roll (Thieving.actionRewards, `quantityMultiplier`).
  @override
  ItemDoubling doublingOf(Droppable drop) =>
      drop is RareDrop ? ItemDoubling.none : ItemDoubling.chance;
}

/// The player's stealth against an NPC: the Thieving level plus the
/// `thievingStealth` modifier (Melvor: `Thieving.getStealthAgainstNPC`).
///
/// Mastery adds stealth only through that modifier (+1 per mastery level and
/// +75 at 99 from Thieving's mastery level bonuses, plus the pool bonuses), so
/// it is not a separate term here.
int calculateStealth(int thievingLevel, {int thievingStealthBonus = 0}) =>
    thievingLevel + thievingStealthBonus;

/// Estimates stealth from levels alone, for the solver, which plans without
/// a modifier provider.
///
/// Counts only Thieving's mastery level bonuses (+1 stealth per mastery level
/// and +75 at mastery 99), not gear, pool or other modifiers.
int estimateStealth(int thievingLevel, int masteryLevel) => calculateStealth(
  thievingLevel,
  thievingStealthBonus: masteryLevel + (masteryLevel >= 99 ? 75 : 0),
);

/// Calculates the success chance for a thieving attempt.
///
/// Success chance = min(1, (100 + stealth) / (100 + perception))
/// (Melvor: `Thieving.getNPCSuccessRate`).
///
/// Returns a value between 0.0 and 1.0.
double thievingSuccessChance(int stealth, int perception) {
  return ((100 + stealth) / (100 + perception)).clamp(0.0, 1.0);
}

/// A rare Abnormal Log from the Lumberjack: with Clue Chaser's Insignia
/// worn and a Red Herring in the bank's first slot, a successful pickpocket
/// of a Lumberjack at mastery 99, with a full Melvor mastery pool, gives it
/// 0.01% of the time (Melvor: thieving2.js `easterEgg`).
@immutable
class ThievingEasterEgg {
  const ThievingEasterEgg({
    required this.equippedId,
    required this.positionedId,
    required this.rewardId,
  });

  factory ThievingEasterEgg.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId id(String key) => MelvorId.fromJsonWithNamespace(
      json[key] as String,
      defaultNamespace: namespace,
    );
    return ThievingEasterEgg(
      equippedId: id('equippedID'),
      positionedId: id('positionedID'),
      rewardId: id('rewardID'),
    );
  }

  /// The NPC it comes from.
  static const npcId = MelvorId('melvorF:LUMBERJACK');

  /// Chance per successful pickpocket once every condition holds: 0.01%.
  static const double chance = 0.0001;

  /// The item that must be equipped.
  final MelvorId equippedId;

  /// The item that must be in the first slot of the first bank tab.
  final MelvorId positionedId;

  /// The item given.
  final MelvorId rewardId;
}

/// Unified registry for all thieving-related data.
@immutable
class ThievingRegistry {
  ThievingRegistry({
    required List<ThievingAction> actions,
    required List<ThievingArea> areas,
    this.easterEgg,
  }) : _actions = actions,
       _areas = areas {
    _byId = {for (final a in _actions) a.id.localId: a};
  }

  final List<ThievingAction> _actions;
  final List<ThievingArea> _areas;
  late final Map<MelvorId, ThievingAction> _byId;

  /// All thieving actions (NPCs).
  List<ThievingAction> get actions => _actions;

  /// The Abnormal Log, when the data has it.
  final ThievingEasterEgg? easterEgg;

  /// All thieving areas.
  List<ThievingArea> get areas => _areas;

  /// Look up a thieving action by its local ID.
  ThievingAction? byId(MelvorId localId) => _byId[localId];
}
