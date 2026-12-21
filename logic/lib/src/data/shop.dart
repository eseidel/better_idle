import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/json.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:meta/meta.dart';

/// An item cost for a shop purchase.
@immutable
class ItemCost extends Equatable {
  const ItemCost({required this.itemId, required this.quantity});

  factory ItemCost.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return ItemCost(
      itemId: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      quantity: json['quantity'] as int,
    );
  }

  final MelvorId itemId;
  final int quantity;

  /// Deserializes an [ItemCost] from a dynamic JSON value.
  /// Returns null if [json] is null.
  static ItemCost? maybeFromJson(dynamic json, {required String namespace}) {
    if (json == null) return null;
    return ItemCost.fromJson(
      json as Map<String, dynamic>,
      namespace: namespace,
    );
  }

  @override
  List<Object?> get props => [itemId, quantity];
}

/// The complete cost structure for a shop purchase.
@immutable
class ShopCost extends Equatable {
  const ShopCost({required this.currencies, required this.items});

  factory ShopCost.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final currenciesJson = json['currencies'] as List<dynamic>? ?? [];
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    return ShopCost(
      currencies: currenciesJson
          .map((e) => CurrencyCost.fromJson(e as Map<String, dynamic>))
          .toList(),
      items: itemsJson
          .map(
            (e) => ItemCost.fromJson(
              e as Map<String, dynamic>,
              namespace: namespace,
            ),
          )
          .toList(),
    );
  }

  final List<CurrencyCost> currencies;
  final List<ItemCost> items;

  /// Returns true if this purchase uses dynamic pricing (e.g., bank slots)
  /// where cost changes after each purchase.
  bool get hasDynamicPricing {
    return currencies.any(
      (c) => c.currency == Currency.gp && c.type == CostType.bankSlot,
    );
  }

  /// Returns all currency costs as a list of (Currency, amount) pairs.
  ///
  /// For purchases with dynamic bank slot pricing, calculates the cost
  /// based on [bankSlotsPurchased]. For fixed pricing, returns the fixed costs.
  /// When [hasMerchantsPermit] is true, glove-type costs are discounted 10%.
  /// Linear costs grow by their scaling for each of the [purchased] earlier
  /// buys (Shop.getCurrencyCost).
  List<(Currency, int)> currencyCosts({
    required int bankSlotsPurchased,
    required bool hasMerchantsPermit,
    int purchased = 0,
  }) {
    if (hasDynamicPricing) {
      final cost = calculateBankSlotCost(bankSlotsPurchased);
      return [(Currency.gp, cost)];
    }
    final result = <(Currency, int)>[];
    for (final c in currencies) {
      switch (c.type) {
        case CostType.fixed:
          if (c.fixedCost != null) {
            result.add((c.currency, c.fixedCost!));
          }
        case CostType.linear:
          if (c.fixedCost != null) {
            result.add((c.currency, c.fixedCost! + c.scaling * purchased));
          }
        case CostType.glove:
          if (c.fixedCost != null) {
            var cost = c.fixedCost!;
            if (hasMerchantsPermit) {
              cost = (cost * 0.9).floor();
            }
            result.add((c.currency, cost));
          }
        case CostType.bankSlot:
          break; // Handled above via hasDynamicPricing
      }
    }
    return result;
  }

  @override
  List<Object?> get props => [currencies, items];
}

/// Resolved cost information for a [ShopPurchase] with per-part
/// affordability. Returned by [GlobalState.resolveShopCost].
class ResolvedShopCost {
  const ResolvedShopCost({
    required this.canAfford,
    required this.currencyCosts,
    required this.canAffordCurrencyMap,
    required this.itemCosts,
    this.unmetRequirements = const [],
  });

  /// Whether the player can afford all costs.
  final bool canAfford;

  /// Currency costs as (Currency, amount) pairs.
  final List<(Currency, int)> currencyCosts;

  /// Per-currency affordability.
  final Map<Currency, bool> canAffordCurrencyMap;

  /// Item costs as (Item, quantity, canAfford) tuples.
  final List<(Item, int, bool)> itemCosts;

  /// Requirements not yet met (skill levels, prior purchases, etc.).
  final List<ShopRequirement> unmetRequirements;

  /// Whether the player can purchase: can afford and all requirements met.
  bool get canPurchase => canAfford && unmetRequirements.isEmpty;
}

/// What a shop purchase contains/grants.
@immutable
class ShopContents extends Equatable {
  const ShopContents({
    required this.modifiers,
    this.conditionalModifiers = const [],
    this.items = const [],
    this.itemCharges,
    this.lootBox = false,
    this.petId,
    this.bankTab = false,
  });

  factory ShopContents.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final modifiersJson = json['modifiers'] as Map<String, dynamic>? ?? {};
    final itemsJson = json['items'] as List<dynamic>? ?? [];
    final itemChargesJson = json['itemCharges'] as Map<String, dynamic>?;

    return ShopContents(
      modifiers: ModifierDataSet.fromJson(modifiersJson, namespace: namespace),
      conditionalModifiers:
          maybeList<ConditionalModifier>(
            json['conditionalModifiers'],
            (e) => ConditionalModifier.fromJson(e, namespace: namespace),
          ) ??
          const [],
      items: itemsJson
          .map(
            (e) => ItemCost.fromJson(
              e as Map<String, dynamic>,
              namespace: namespace,
            ),
          )
          .toList(),
      itemCharges: ItemCost.maybeFromJson(
        itemChargesJson,
        namespace: namespace,
      ),
      lootBox: json['lootBox'] as bool? ?? false,
      petId: json['petID'] == null
          ? null
          : MelvorId.fromJsonWithNamespace(
              json['petID'] as String,
              defaultNamespace: namespace,
            ),
      bankTab: json['bankTab'] as bool? ?? false,
    );
  }

  final ModifierDataSet modifiers;

  /// Modifiers that apply only while their condition holds, such as Into
  /// the Abyss's depth relics while dealing Abyssal damage.
  final List<ConditionalModifier> conditionalModifiers;

  /// Items granted by this purchase.
  final List<ItemCost> items;

  /// Item charges granted by this purchase.
  /// When present, purchasing this adds charges to the specified item
  /// instead of adding items to inventory. If the player doesn't own
  /// the item, they receive it first.
  final ItemCost? itemCharges;

  /// Whether buying this opens a Golbin Crate: an item unlocked for the
  /// raid rather than anything granted directly.
  final bool lootBox;

  /// The pet buying this unlocks, if any (`Shop.buyItemOnClick`:
  /// `petManager.unlockPet`), such as the Township pets.
  final MelvorId? petId;

  /// Whether buying this allows one more bank tab (Extra Bank Tab,
  /// `Bank.addTabs`).
  final bool bankTab;

  /// Bank space modifier value, or null if not present.
  int? get bankSpace => modifiers.byName('bankSpace')?.totalValue.toInt();

  @override
  List<Object?> get props => [
    modifiers,
    conditionalModifiers,
    items,
    itemCharges,
    lootBox,
    petId,
    bankTab,
  ];
}

/// Base class for shop requirements.
@immutable
sealed class ShopRequirement extends Equatable {
  const ShopRequirement();

  /// Returns true if the requirement is met by the current game state.
  bool isMet(GlobalState state);

  /// Parses one requirement. A type this game does not implement becomes an
  /// [UnsupportedRequirement], which is never met, so whatever it gates
  /// stays locked rather than becoming free. Lists of requirements go
  /// through [parseEntryRequirements].
  static ShopRequirement fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final type = json['type'] as String;
    final requirement = switch (type) {
      'SkillLevel' => SkillLevelRequirement.fromJson(json),
      'AbyssalLevel' => AbyssalLevelRequirement.fromJson(json),
      'ShopPurchase' => ShopPurchaseRequirement.fromJson(
        json,
        namespace: namespace,
      ),
      'DungeonCompletion' => DungeonCompletionRequirement.fromJson(
        json,
        namespace: namespace,
      ),
      // An abyss depth is a dungeon here, counted like any other.
      'AbyssDepthCompletion' => DungeonCompletionRequirement.fromJson(
        json,
        namespace: namespace,
        idKey: 'depthID',
      ),
      'TownshipTask' => TownshipTaskRequirement.fromJson(
        json,
        namespace: namespace,
      ),
      'Completion' => CompletionRequirement.fromJson(json),
      'SlayerTask' => SlayerTaskRequirement.fromJson(json),
      'TownshipBuilding' => TownshipBuildingRequirement.fromJson(json),
      'AllSkillLevels' => AllSkillLevelsRequirement.fromJson(json),
      'ItemFound' => ItemFoundRequirement.fromJson(json, namespace: namespace),
      'CartographyPOIDiscovery' => PoiDiscoveryRequirement.fromJson(
        json,
        namespace: namespace,
      ),
      'MonsterKilled' => MonsterKilledRequirement.maybeFromJson(
        json,
        namespace: namespace,
      ),
      'ArchaeologyItemsDonated' => DonationRequirement.fromJson(json),
      _ => null,
    };
    return requirement ?? UnsupportedRequirement(type);
  }

  /// Parses a list of requirements (`requirements`, `unlockRequirements`,
  /// `entryRequirements` and the like): every requirement list in the data
  /// goes through here, so all of them treat an unknown type the same way,
  /// as an [UnsupportedRequirement] that keeps the thing locked.
  ///
  /// A `SlayerItem` requirement learns the Slayer level the list asks for,
  /// which decides whether `bypassSlayerItems` waives it (Melvor:
  /// `Game.postDataRegistration` sets `SlayerArea.slayerLevelRequired`).
  static List<ShopRequirement> parseEntryRequirements(
    List<dynamic>? json, {
    required String namespace,
  }) {
    final raw = [
      for (final e in json ?? const <dynamic>[]) e as Map<String, dynamic>,
    ];
    var slayerLevel = 0;
    for (final req in raw) {
      if (req['type'] == 'SkillLevel' && req['skillID'] == 'melvorD:Slayer') {
        slayerLevel = req['level'] as int;
      }
    }
    return [
      for (final req in raw)
        if (req['type'] == 'SlayerItem')
          SlayerItemRequirement(
            itemId: MelvorId.fromJsonWithNamespace(
              req['itemID'] as String,
              defaultNamespace: namespace,
            ),
            areaSlayerLevel: slayerLevel,
          )
        else
          fromJson(req, namespace: namespace),
    ];
  }
}

/// Requires an item to be worn, such as the Mirror Shield for the Strange
/// Cave. The `bypassAllSlayerItems` modifier always waives it, and
/// `bypassSlayerItems` (the Slayer Skillcape) waives it for places needing
/// under Slayer level 100. Melvor: `SlayerItemRequirement.isMet`.
@immutable
class SlayerItemRequirement extends ShopRequirement {
  const SlayerItemRequirement({required this.itemId, this.areaSlayerLevel = 0});

  final MelvorId itemId;

  /// The Slayer level the place this gates asks for, or 0 if none.
  final int areaSlayerLevel;

  /// Whether a modifier waives wearing [itemId].
  bool isBypassed(GlobalState state) {
    final modifiers = state.createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    return modifiers.bypassAllSlayerItems > 0 ||
        (areaSlayerLevel < 100 && modifiers.bypassSlayerItems > 0);
  }

  @override
  bool isMet(GlobalState state) =>
      isBypassed(state) || state.equipment.hasItemEquipped(itemId);

  /// Whether the player has ever found [itemId] or gear that waives it (a
  /// `bypassAllSlayerItems` item, or below Slayer level 100 a
  /// `bypassSlayerItems` one): enough for a slayer task to ask for a monster
  /// behind it (`Slayer.checkRequirements` with a soft requirement).
  bool isFound(GlobalState state) {
    if (state.hasFoundItem(itemId)) return true;
    for (final item in state.registries.items.all) {
      if (item.validSlots.isEmpty) continue;
      final modifiers = item.modifiers;
      final bypasses =
          modifiers.byName('bypassAllSlayerItems') != null ||
          (areaSlayerLevel < 100 &&
              modifiers.byName('bypassSlayerItems') != null);
      if (bypasses && state.hasFoundItem(item.id)) return true;
    }
    return false;
  }

  @override
  List<Object?> get props => [itemId, areaSlayerLevel];
}

/// Requires a skill to be at a certain level.
@immutable
class SkillLevelRequirement extends ShopRequirement {
  const SkillLevelRequirement({required this.skill, required this.level});

  /// Returns an [UnsupportedRequirement] for a skill this game does not
  /// implement, so content gated on it stays locked.
  static ShopRequirement fromJson(Map<String, dynamic> json) {
    final skillId = MelvorId(json['skillID'] as String);
    final skill = Skill.maybeFromId(skillId);
    final level = json['level'] as int;
    if (skill == null) return UnsupportedRequirement('$skillId level $level');
    return SkillLevelRequirement(skill: skill, level: level);
  }

  final Skill skill;
  final int level;

  @override
  bool isMet(GlobalState state) => state.skillState(skill).skillLevel >= level;

  @override
  List<Object?> get props => [skill, level];
}

/// Requires a skill's abyssal level (Into the Abyss) to be at least [level].
@immutable
class AbyssalLevelRequirement extends ShopRequirement {
  const AbyssalLevelRequirement({required this.skill, required this.level});

  /// Returns an [UnsupportedRequirement] for a skill this game does not
  /// implement, so content gated on it stays locked.
  static ShopRequirement fromJson(Map<String, dynamic> json) {
    final skillId = MelvorId(json['skillID'] as String);
    final skill = Skill.maybeFromId(skillId);
    final level = json['level'] as int;
    if (skill == null) {
      return UnsupportedRequirement('$skillId abyssal level $level');
    }
    return AbyssalLevelRequirement(skill: skill, level: level);
  }

  final Skill skill;
  final int level;

  @override
  bool isMet(GlobalState state) =>
      state.skillState(skill).abyssalLevel >= level;

  @override
  List<Object?> get props => [skill, level];
}

/// A requirement on a system this game does not implement yet, such as an
/// expansion-only skill. It is never met, so whatever it gates stays locked
/// rather than becoming free.
@immutable
class UnsupportedRequirement extends ShopRequirement {
  const UnsupportedRequirement(this.description);

  /// What the requirement asks for, for display and debugging.
  final String description;

  @override
  bool isMet(GlobalState state) => false;

  @override
  List<Object?> get props => [description];
}

/// Requires owning a previous shop purchase.
@immutable
class ShopPurchaseRequirement extends ShopRequirement {
  const ShopPurchaseRequirement({
    required this.purchaseId,
    required this.count,
  });

  factory ShopPurchaseRequirement.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return ShopPurchaseRequirement(
      purchaseId: MelvorId.fromJsonWithNamespace(
        json['purchaseID'] as String,
        defaultNamespace: namespace,
      ),
      count: json['count'] as int,
    );
  }

  final MelvorId purchaseId;
  final int count;

  @override
  bool isMet(GlobalState state) =>
      state.shop.purchaseCount(purchaseId) >= count;

  @override
  List<Object?> get props => [purchaseId, count];
}

/// Requires completing a dungeon a certain number of times.
@immutable
class DungeonCompletionRequirement extends ShopRequirement {
  const DungeonCompletionRequirement({
    required this.dungeonId,
    required this.count,
  });

  /// Reads the dungeon's id from [idKey]: `dungeonID`, or `depthID` for an
  /// `AbyssDepthCompletion`.
  factory DungeonCompletionRequirement.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    String idKey = 'dungeonID',
  }) {
    return DungeonCompletionRequirement(
      dungeonId: MelvorId.fromJsonWithNamespace(
        json[idKey] as String,
        defaultNamespace: namespace,
      ),
      count: json['count'] as int,
    );
  }

  final MelvorId dungeonId;
  final int count;

  @override
  bool isMet(GlobalState state) =>
      state.dungeonCompletionCount(dungeonId) >= count;

  @override
  List<Object?> get props => [dungeonId, count];
}

/// Requires having ever found an item (Melvor's item log), whether or not it
/// is still held.
@immutable
class ItemFoundRequirement extends ShopRequirement {
  const ItemFoundRequirement({required this.itemId});

  factory ItemFoundRequirement.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return ItemFoundRequirement(
      itemId: MelvorId.fromJsonWithNamespace(
        json['itemID'] as String,
        defaultNamespace: namespace,
      ),
    );
  }

  final MelvorId itemId;

  @override
  bool isMet(GlobalState state) => state.hasFoundItem(itemId);

  @override
  List<Object?> get props => [itemId];
}

/// Requires having discovered points of interest on a world map
/// (`CartographyPOIDiscoveryRequirement`).
@immutable
class PoiDiscoveryRequirement extends ShopRequirement {
  const PoiDiscoveryRequirement({
    required this.worldMapId,
    required this.poiIds,
  });

  factory PoiDiscoveryRequirement.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId id(Object? value) => MelvorId.fromJsonWithNamespace(
      value! as String,
      defaultNamespace: namespace,
    );
    return PoiDiscoveryRequirement(
      worldMapId: id(json['worldMapID']),
      poiIds: [for (final poi in json['poiIDs'] as List<dynamic>) id(poi)],
    );
  }

  final MelvorId worldMapId;
  final List<MelvorId> poiIds;

  @override
  bool isMet(GlobalState state) {
    final discovered = state.cartography.map(worldMapId).discoveredPoints;
    return poiIds.every(discovered.contains);
  }

  @override
  List<Object?> get props => [worldMapId, poiIds];
}

/// Requires having killed a monster a number of times (Melvor's
/// `MonsterKilledRequirement`, which reads `MonsterStats.KilledByPlayer`).
@immutable
class MonsterKilledRequirement extends ShopRequirement {
  const MonsterKilledRequirement({
    required this.monsterId,
    required this.count,
  });

  /// Parses the `{monsterID, count}` form. Returns null for the
  /// `{monsterIDs, killedWithType}` form, which describes a kill condition
  /// rather than a lifetime count.
  static MonsterKilledRequirement? maybeFromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final monsterId = json['monsterID'] as String?;
    if (monsterId == null) return null;
    return MonsterKilledRequirement(
      monsterId: MelvorId.fromJsonWithNamespace(
        monsterId,
        defaultNamespace: namespace,
      ),
      count: json['count'] as int? ?? 1,
    );
  }

  final MelvorId monsterId;
  final int count;

  @override
  bool isMet(GlobalState state) =>
      state.statistics.monsterKillCount(monsterId) >= count;

  @override
  List<Object?> get props => [monsterId, count];
}

/// Requires completing a certain number of Township tasks.
@immutable
class TownshipTaskRequirement extends ShopRequirement {
  const TownshipTaskRequirement({
    required this.count,
    this.realm = Realm.melvor,
  });

  factory TownshipTaskRequirement.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return TownshipTaskRequirement(
      count: json['count'] as int,
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
    );
  }

  final int count;

  /// Only main tasks of this realm count (requirements.js
  /// `TownshipTaskCompletionRequirement`, `getTasksCompletedInRealm`).
  final Realm realm;

  @override
  bool isMet(GlobalState state) =>
      state.township.completedMainTaskCountIn(realm) >= count;

  @override
  List<Object?> get props => [count, realm];
}

/// Requires a certain percentage of game completion.
@immutable
class CompletionRequirement extends ShopRequirement {
  const CompletionRequirement({required this.percent});

  factory CompletionRequirement.fromJson(Map<String, dynamic> json) {
    return CompletionRequirement(percent: json['percent'] as int);
  }

  /// The required completion percentage (0-100).
  final int percent;

  @override
  bool isMet(GlobalState state) => state.completionPercent >= percent;

  @override
  List<Object?> get props => [percent];
}

/// Requires having donated [count] artefacts to the museum
/// (`ArchaeologyItemsDonatedRequirement`: `museum.donationCount >= count`).
@immutable
class DonationRequirement extends ShopRequirement {
  const DonationRequirement({required this.count});

  factory DonationRequirement.fromJson(Map<String, dynamic> json) =>
      DonationRequirement(count: json['count'] as int);

  /// How many artefacts must have been donated.
  final int count;

  @override
  bool isMet(GlobalState state) => state.archaeology.donationCount >= count;

  @override
  List<Object?> get props => [count];
}

/// Requires completing a certain number of Slayer tasks in a category.
@immutable
class SlayerTaskRequirement extends ShopRequirement {
  const SlayerTaskRequirement({required this.category, required this.count});

  factory SlayerTaskRequirement.fromJson(Map<String, dynamic> json) {
    return SlayerTaskRequirement(
      category: MelvorId.fromJson(json['category'] as String),
      count: json['count'] as int,
    );
  }

  final MelvorId category;
  final int count;

  @override
  bool isMet(GlobalState state) =>
      state.completedSlayerTaskCount(category) >= count;

  @override
  List<Object?> get props => [category, count];
}

/// Requires building a certain number of a Township building.
@immutable
class TownshipBuildingRequirement extends ShopRequirement {
  const TownshipBuildingRequirement({
    required this.buildingId,
    required this.count,
  });

  factory TownshipBuildingRequirement.fromJson(Map<String, dynamic> json) {
    return TownshipBuildingRequirement(
      buildingId: MelvorId.fromJson(json['buildingID'] as String),
      count: json['count'] as int,
    );
  }

  final MelvorId buildingId;
  final int count;

  @override
  bool isMet(GlobalState state) =>
      state.township.totalBuildingCount(buildingId) >= count;

  @override
  List<Object?> get props => [buildingId, count];
}

/// Requires all skills to be at or above a certain level.
@immutable
class AllSkillLevelsRequirement extends ShopRequirement {
  const AllSkillLevelsRequirement({required this.level});

  factory AllSkillLevelsRequirement.fromJson(Map<String, dynamic> json) {
    return AllSkillLevelsRequirement(level: json['level'] as int);
  }

  final int level;

  @override
  bool isMet(GlobalState state) => state.registries.leveledSkills.every(
    (skill) => state.skillState(skill).skillLevel >= level,
  );

  @override
  List<Object?> get props => [level];
}

/// A shop category.
@immutable
class ShopCategory extends Equatable {
  const ShopCategory({
    required this.id,
    required this.name,
    this.media,
    this.isGolbinRaid = false,
  });

  factory ShopCategory.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return ShopCategory(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      media: json['media'] as String?,
      isGolbinRaid: json['isGolbinRaid'] as bool? ?? false,
    );
  }

  final MelvorId id;
  final String name;

  /// The asset path for the category icon (e.g., "assets/media/main/...").
  final String? media;

  /// Whether this category is exclusive to Golbin Raid.
  final bool isGolbinRaid;

  @override
  List<Object?> get props => [id, name, media, isGolbinRaid];
}

/// A shop purchase definition.
@immutable
class ShopPurchase extends Equatable {
  const ShopPurchase({
    required this.id,
    required this.name,
    required this.category,
    required this.cost,
    required this.unlockRequirements,
    required this.purchaseRequirements,
    required this.contains,
    required this.defaultBuyLimit,
    this.buyLimitOverrides = const {},
    this.gameModeCosts = const {},
    this.gameModePurchaseRequirements = const {},
    this.description,
    this.media,
  });

  factory ShopPurchase.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final id = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );

    // Use customName if available, otherwise fall back to ID name.
    final name = json['customName'] as String? ?? id.name;

    final unlockReqsJson = json['unlockRequirements'] as List<dynamic>? ?? [];
    final purchaseReqsJson =
        json['purchaseRequirements'] as List<dynamic>? ?? [];

    return ShopPurchase(
      id: id,
      name: name,
      description: json['customDescription'] as String?,
      media: json['media'] as String?,
      category: MelvorId.fromJsonWithNamespace(
        json['category'] as String,
        defaultNamespace: namespace,
      ),
      cost: ShopCost.fromJson(
        json['cost'] as Map<String, dynamic>,
        namespace: namespace,
      ),
      unlockRequirements: ShopRequirement.parseEntryRequirements(
        unlockReqsJson,
        namespace: namespace,
      ),
      purchaseRequirements: ShopRequirement.parseEntryRequirements(
        purchaseReqsJson,
        namespace: namespace,
      ),
      contains: ShopContents.fromJson(
        json['contains'] as Map<String, dynamic>,
        namespace: namespace,
      ),
      defaultBuyLimit: json['defaultBuyLimit'] as int,
      buyLimitOverrides: {
        for (final o
            in (json['buyLimitOverrides'] as List<dynamic>? ?? [])
                .cast<Map<String, dynamic>>())
          MelvorId(o['gamemodeID'] as String): o['maximum'] as int,
      },
      // Per-gamemode overrides recorded by applyDataModifications, a later
      // entry for a mode replacing an earlier one
      // (ShopPurchase.applyDataModification).
      gameModeCosts: {
        for (final o
            in (json['gamemodeCosts'] as List<dynamic>? ?? [])
                .cast<Map<String, dynamic>>())
          MelvorId(o['gamemodeID'] as String): ShopCost.fromJson(
            o['newCosts'] as Map<String, dynamic>,
            namespace: namespace,
          ),
      },
      gameModePurchaseRequirements: {
        for (final o
            in (json['gamemodePurchaseRequirements'] as List<dynamic>? ?? [])
                .cast<Map<String, dynamic>>())
          MelvorId(
            o['gamemodeID'] as String,
          ): ShopRequirement.parseEntryRequirements(
            o['newRequirements'] as List<dynamic>,
            namespace: namespace,
          ),
      },
    );
  }

  final MelvorId id;
  final String name;
  final String? description;

  /// The asset path for the purchase icon (e.g., "assets/media/shop/...").
  final String? media;

  final MelvorId category;

  /// What a purchase costs in modes without an override. See [costIn].
  final ShopCost cost;
  final List<ShopRequirement> unlockRequirements;

  /// What must be met to buy this in modes without an override. See
  /// [purchaseRequirementsIn].
  final List<ShopRequirement> purchaseRequirements;
  final ShopContents contains;

  /// Costs that replace [cost] in a game mode, by mode id: Ancient Relics
  /// charges 5M GP for Auto Swap Food.
  final Map<MelvorId, ShopCost> gameModeCosts;

  /// Requirements that replace [purchaseRequirements] in a game mode, by
  /// mode id.
  final Map<MelvorId, List<ShopRequirement>> gameModePurchaseRequirements;

  /// What a purchase costs in [mode] (`ShopPurchase.costs`).
  ShopCost costIn(GameMode mode) => gameModeCosts[mode.id] ?? cost;

  /// What must be met to buy this in [mode]
  /// (`ShopPurchase.purchaseRequirements`).
  List<ShopRequirement> purchaseRequirementsIn(GameMode mode) =>
      gameModePurchaseRequirements[mode.id] ?? purchaseRequirements;

  /// The maximum number of times this can be purchased in modes without an
  /// override. 0 = unlimited.
  final int defaultBuyLimit;

  /// Buy limits for particular game modes, by mode id.
  final Map<MelvorId, int> buyLimitOverrides;

  /// The maximum number of times this can be bought in [mode], or null if
  /// there is no limit.
  int? buyLimitIn(GameMode mode) {
    final limit = buyLimitOverrides[mode.id] ?? defaultBuyLimit;
    return limit == 0 ? null : limit;
  }

  /// How many more times this can be bought in [mode] once [owned] have
  /// been bought, or null if there is no limit.
  int? remainingIn(GameMode mode, {required int owned}) {
    final limit = buyLimitIn(mode);
    return limit == null ? null : max(0, limit - owned);
  }

  /// Whether this purchase has skill interval modifiers for the given skill.
  bool hasSkillIntervalFor(MelvorId skillId) =>
      contains.modifiers.hasSkillIntervalFor(skillId);

  /// Returns a description string suitable for displaying in the shop.
  ///
  /// Resolves the description from (in priority order):
  /// 1. Custom description (with template variables substituted)
  /// 2. Item charges description
  /// 3. Purchase modifier descriptions (skill interval, bank space)
  /// 4. Contained item's custom description
  /// 5. Contained item's modifier descriptions
  ///
  /// Returns null if no description can be generated.
  ///
  /// [numberMultiplier] is the save's (`GlobalState.numberMultiplier`).
  String? shopDescription(
    ItemRegistry items,
    ModifierMetadataRegistry modifierMetadata, {
    required int numberMultiplier,
  }) {
    // Prefer custom description if available
    if (description != null) {
      return _substituteTemplateVars(description!);
    }

    // Handle itemCharges purchases
    final itemCharges = contains.itemCharges;
    if (itemCharges != null) {
      final item = items.byId(itemCharges.itemId);
      final chargeCount = itemCharges.quantity;
      final itemDescription = item.description ?? item.name;
      return '+$chargeCount charges: $itemDescription';
    }

    // Build description from purchase modifiers
    final parts = <String>[];
    final modifiers = contains.modifiers;
    for (final skillId in modifiers.skillIntervalSkillIds) {
      final skill = Skill.fromId(skillId);
      final value = modifiers.skillIntervalForSkill(skillId);
      final percent = value < 0 ? '$value%' : '+$value%';
      parts.add('$percent ${skill.name} time');
    }
    final bankSpace = contains.bankSpace;
    if (bankSpace != null) {
      parts.add('+$bankSpace bank space');
    }
    if (parts.isNotEmpty) return parts.join(', ');

    // Fall back to contained item's description or modifiers
    if (contains.items.length == 1) {
      final item = items.byId(contains.items.first.itemId);
      if (item.description != null) return item.description;
      if (item.modifiers.modifiers.isNotEmpty) {
        final modifierTexts = modifierMetadata.describeModifiers(
          item.modifiers,
          numberMultiplier: numberMultiplier,
        );
        if (modifierTexts.isNotEmpty) return modifierTexts.join(', ');
      }
    }

    return null;
  }

  /// Substitutes template variables like ${qty}, ${qty1}, etc.
  String _substituteTemplateVars(String text) {
    var result = text.replaceAll(r'${qty}', '1');
    for (var i = 0; i < contains.items.length; i++) {
      final quantity = contains.items[i].quantity;
      result = result.replaceAll('\${qty${i + 1}}', quantity.toString());
    }
    return result;
  }

  @override
  List<Object?> get props => [
    id,
    name,
    description,
    media,
    category,
    cost,
    unlockRequirements,
    purchaseRequirements,
    contains,
    defaultBuyLimit,
    buyLimitOverrides,
    gameModeCosts,
    gameModePurchaseRequirements,
  ];
}

/// Registry of all shop purchases and categories.
@immutable
class ShopRegistry {
  ShopRegistry(
    this._purchases,
    this._categories, {
    List<CookingCategory>? cookingCategories,
  }) : _cookingCategories = cookingCategories {
    _byId = {for (final p in _purchases) p.id: p};
    for (final purchase in _purchases) {
      for (final granted in purchase.contains.items) {
        final forItem = _byGrantedItem.putIfAbsent(granted.itemId, () => []);
        if (forItem.isEmpty || forItem.last != purchase) forItem.add(purchase);
      }
    }
    _buildUpgradeChains();
  }

  final List<ShopPurchase> _purchases;
  final List<ShopCategory> _categories;
  final List<CookingCategory>? _cookingCategories;
  late final Map<MelvorId, ShopPurchase> _byId;

  /// Purchases keyed by each item their `contains.items` grants.
  final Map<MelvorId, List<ShopPurchase>> _byGrantedItem = {};

  /// Ordered upgrade chains keyed by skill (for skillInterval upgrades).
  late final Map<Skill, List<MelvorId>> _skillUpgradeChains;

  /// Ordered upgrade chains keyed by cooking category ID.
  late final Map<MelvorId, List<MelvorId>> _cookingUpgradeChains;

  static const _skillUpgradesCategory = MelvorId('melvorD:SkillUpgrades');

  /// Builds ordered upgrade chains from the requirement graph.
  void _buildUpgradeChains() {
    // Find all single-purchase upgrades in SkillUpgrades category
    final upgrades = _purchases.where(
      (p) => p.category == _skillUpgradesCategory && p.defaultBuyLimit == 1,
    );

    // Build graph: prerequisite ID -> list of purchases that require it
    final dependents = <MelvorId, List<ShopPurchase>>{};
    final hasPrerequisite = <MelvorId>{};

    for (final purchase in upgrades) {
      for (final req in purchase.unlockRequirements) {
        if (req is ShopPurchaseRequirement) {
          dependents.putIfAbsent(req.purchaseId, () => []).add(purchase);
          hasPrerequisite.add(purchase.id);
        }
      }
    }

    // Find chain roots (purchases with no ShopPurchaseRequirement)
    final roots = upgrades
        .where((p) => !hasPrerequisite.contains(p.id))
        .toList();

    // Build skill chains by walking from roots
    final skillChains = <Skill, List<MelvorId>>{};

    for (final root in roots) {
      final chain = <MelvorId>[root.id];
      var current = root;

      // Walk the chain forward
      while (true) {
        final nextList = dependents[current.id];
        if (nextList == null || nextList.isEmpty) break;
        // Assume single successor per chain
        current = nextList.first;
        chain.add(current.id);
      }

      // Only consider actual chains (length > 1) to avoid standalone purchases
      // like Master_of_Nature overwriting tool chains like Iron_Pickaxe.
      if (chain.length == 1) continue;

      // Identify skill chain type by root's modifiers
      _categorizeSkillChain(root, chain, skillChains);
    }

    _skillUpgradeChains = skillChains;

    // Build cooking chains from category data if available
    _cookingUpgradeChains = _buildCookingChainsFromCategories();
  }

  /// Builds cooking upgrade chains from the cooking categories.
  /// The category data contains shopUpgradeIDs in order from highest to lowest,
  /// so we reverse them to get lowest to highest tier order.
  Map<MelvorId, List<MelvorId>> _buildCookingChainsFromCategories() {
    final cookingChains = <MelvorId, List<MelvorId>>{};
    final categories = _cookingCategories;
    if (categories == null) return cookingChains;

    for (final category in categories) {
      if (category.shopUpgradeIds.isNotEmpty) {
        // Reverse: data is highest-to-lowest, we want lowest-to-highest
        cookingChains[category.id] = category.shopUpgradeIds.reversed.toList();
      }
    }
    return cookingChains;
  }

  /// Categorizes a skill chain by its root purchase's modifiers.
  void _categorizeSkillChain(
    ShopPurchase root,
    List<MelvorId> chain,
    Map<Skill, List<MelvorId>> skillChains,
  ) {
    // Check for skillInterval modifier (axes, pickaxes, fishing rods)
    final skillIds = root.contains.modifiers.skillIntervalSkillIds;
    if (skillIds.isEmpty) return;
    // Expansion skills (e.g. Archaeology tools) are not implemented yet.
    final skill = Skill.maybeFromId(skillIds.first);
    if (skill != null) skillChains[skill] = chain;
  }

  /// All registered purchases.
  List<ShopPurchase> get all => _purchases;

  /// All registered categories.
  List<ShopCategory> get categories => _categories;

  /// Returns the category for a purchase, or null if not found.
  ShopCategory? categoryFor(ShopPurchase purchase) {
    for (final c in _categories) {
      if (c.id == purchase.category) return c;
    }
    return null;
  }

  /// Whether [purchase] belongs to the Golbin Raid shop, whose upgrades
  /// apply only to the raid player (Shop.computeProvidedStats keeps them in
  /// `raidStats`, apart from the main player's `providedStats`).
  bool isGolbinRaidPurchase(ShopPurchase purchase) =>
      categoryFor(purchase)?.isGolbinRaid ?? false;

  /// Returns the purchase by ID, or null if not found.
  ShopPurchase? byId(MelvorId id) => _byId[id];

  /// Returns all purchases that contain the given item.
  ///
  /// This finds shop purchases where `contains.items` includes the specified
  /// item ID, visible or not; see [GlobalState.shopPurchasesGranting] for the
  /// ones the player can see now.
  List<ShopPurchase> purchasesContainingItem(MelvorId itemId) =>
      List.unmodifiable(_byGrantedItem[itemId] ?? const <ShopPurchase>[]);

  /// Returns purchases that affect the given skill via interval modifiers.
  List<ShopPurchase> purchasesAffectingSkill(Skill skill) {
    return _purchases.where((p) => p.hasSkillIntervalFor(skill.id)).toList();
  }

  /// Calculates total skill interval modifier from owned purchases.
  /// The purchaseCounts map should contain purchase ID -> count owned.
  int totalSkillIntervalModifier(
    Skill skill,
    Map<MelvorId, int> purchaseCounts,
  ) {
    var total = 0;
    for (final purchase in purchasesAffectingSkill(skill)) {
      final owned = purchaseCounts[purchase.id] ?? 0;
      if (owned > 0) {
        total += purchase.contains.modifiers.skillIntervalForSkill(skill.id);
      }
    }
    return total;
  }

  /// Returns all purchases that are visible in the shop.
  ///
  /// A purchase is visible if:
  /// - Its category is not Golbin Raid exclusive (unless [isGolbinRaid])
  /// - Its unlock requirements are met (owns prerequisite purchases)
  /// - It hasn't reached its buy limit
  ///
  /// Note: Skill level requirements do NOT hide purchases - they should be
  /// shown as disabled with requirements listed.
  List<ShopPurchase> visiblePurchases(
    Map<MelvorId, int> purchaseCounts, {
    required GameMode gameMode,
    bool isGolbinRaid = false,
  }) {
    return [
      for (final purchase in _purchases)
        if (isVisible(
          purchase,
          purchaseCounts,
          gameMode: gameMode,
          isGolbinRaid: isGolbinRaid,
        ))
          purchase,
    ];
  }

  /// Whether [purchase] shows in the shop; see [visiblePurchases].
  bool isVisible(
    ShopPurchase purchase,
    Map<MelvorId, int> purchaseCounts, {
    required GameMode gameMode,
    bool isGolbinRaid = false,
  }) {
    // Hide Golbin Raid purchases unless in a Golbin Raid.
    final category = categoryFor(purchase);
    if (category != null && category.isGolbinRaid && !isGolbinRaid) {
      return false;
    }

    // Check buy limit
    final owned = purchaseCounts[purchase.id] ?? 0;
    if (purchase.remainingIn(gameMode, owned: owned) == 0) return false;

    // Check unlock requirements (must own prerequisite purchases)
    // Only ShopPurchaseRequirement hides purchases, not SkillLevelRequirement
    for (final req in purchase.unlockRequirements) {
      if (req is ShopPurchaseRequirement &&
          (purchaseCounts[req.purchaseId] ?? 0) < req.count) {
        return false;
      }
    }
    return true;
  }

  /// Returns skill upgrade purchases that are available for purchase.
  ///
  /// A purchase is available if:
  /// - It has skill interval modifiers (is a skill upgrade)
  /// - Its unlock requirements are met (owns prerequisite purchases)
  /// - It hasn't reached its buy limit
  ///
  /// Returns purchases paired with the first skill they affect.
  /// Only includes purchases that affect skills we support.
  List<(ShopPurchase, Skill)> availableSkillUpgrades(
    Map<MelvorId, int> purchaseCounts, {
    required GameMode gameMode,
  }) {
    final result = <(ShopPurchase, Skill)>[];
    for (final purchase in visiblePurchases(
      purchaseCounts,
      gameMode: gameMode,
    )) {
      final skillIds = purchase.contains.modifiers.skillIntervalSkillIds;
      if (skillIds.isEmpty) continue;

      // Skip upgrades for skills this game does not implement.
      final skill = Skill.maybeFromId(skillIds.first);
      if (skill != null) result.add((purchase, skill));
    }
    return result;
  }

  /// Returns all skill level requirements for a purchase.
  /// Checks both unlockRequirements and purchaseRequirements.
  List<SkillLevelRequirement> skillLevelRequirements(ShopPurchase purchase) {
    final requirements = <SkillLevelRequirement>[];
    for (final req in purchase.unlockRequirements) {
      if (req is SkillLevelRequirement) {
        requirements.add(req);
      }
    }
    for (final req in purchase.purchaseRequirements) {
      if (req is SkillLevelRequirement) {
        requirements.add(req);
      }
    }
    return requirements;
  }

  /// Returns the duration modifier for a purchase as a multiplier.
  /// For example, 0.95 means 5% reduction (faster).
  /// Returns 1.0 if the purchase has no skill interval modifiers.
  double durationMultiplier(ShopPurchase purchase) {
    final totalPercent = purchase.contains.modifiers.totalSkillInterval;
    // Value of -5 means -5%, so multiplier is 1.0 + (-5/100) = 0.95
    return 1.0 + (totalPercent / 100.0);
  }

  // ---------------------------------------------------------------------------
  // Skill upgrade chain methods
  // ---------------------------------------------------------------------------

  /// Returns the ordered list of purchase IDs for a skill's upgrade chain.
  List<MelvorId> skillUpgradeChain(Skill skill) =>
      _skillUpgradeChains[skill] ?? const [];

  /// Counts how many skill upgrade purchases are owned for a skill.
  int skillUpgradeLevel(Skill skill, Map<MelvorId, int> purchaseCounts) {
    return skillUpgradeChain(
      skill,
    ).where((id) => (purchaseCounts[id] ?? 0) > 0).length;
  }

  /// Returns the number of axe upgrades owned (woodcutting).
  int axeLevel(Map<MelvorId, int> purchaseCounts) =>
      skillUpgradeLevel(Skill.woodcutting, purchaseCounts);

  /// Returns the number of fishing rod upgrades owned.
  int fishingRodLevel(Map<MelvorId, int> purchaseCounts) =>
      skillUpgradeLevel(Skill.fishing, purchaseCounts);

  /// Returns the number of pickaxe upgrades owned (mining).
  int pickaxeLevel(Map<MelvorId, int> purchaseCounts) =>
      skillUpgradeLevel(Skill.mining, purchaseCounts);

  // ---------------------------------------------------------------------------
  // Cooking equipment chain methods
  // ---------------------------------------------------------------------------

  static const _cookingFireCategory = MelvorId('melvorD:Fire');
  static const _cookingFurnaceCategory = MelvorId('melvorD:Furnace');
  static const _cookingPotCategory = MelvorId('melvorD:Pot');

  /// Returns the ordered list of cooking fire purchase IDs.
  List<MelvorId> get cookingFireChain =>
      _cookingUpgradeChains[_cookingFireCategory] ?? const [];

  /// Returns the ordered list of cooking furnace purchase IDs.
  List<MelvorId> get cookingFurnaceChain =>
      _cookingUpgradeChains[_cookingFurnaceCategory] ?? const [];

  /// Returns the ordered list of cooking pot purchase IDs.
  List<MelvorId> get cookingPotChain =>
      _cookingUpgradeChains[_cookingPotCategory] ?? const [];

  /// Returns the number of cooking fire upgrades owned.
  int cookingFireLevel(Map<MelvorId, int> purchaseCounts) =>
      cookingFireChain.where((id) => (purchaseCounts[id] ?? 0) > 0).length;

  /// Returns the number of cooking furnace upgrades owned.
  int cookingFurnaceLevel(Map<MelvorId, int> purchaseCounts) =>
      cookingFurnaceChain.where((id) => (purchaseCounts[id] ?? 0) > 0).length;

  /// Returns the number of cooking pot upgrades owned.
  int cookingPotLevel(Map<MelvorId, int> purchaseCounts) =>
      cookingPotChain.where((id) => (purchaseCounts[id] ?? 0) > 0).length;

  /// Returns the ID of the highest owned cooking fire, or null if none owned.
  MelvorId? highestCookingFireId(Map<MelvorId, int> purchaseCounts) {
    final level = cookingFireLevel(purchaseCounts);
    return level > 0 ? cookingFireChain[level - 1] : null;
  }

  /// Returns the ID of the highest owned cooking furnace, or null if none.
  MelvorId? highestCookingFurnaceId(Map<MelvorId, int> purchaseCounts) {
    final level = cookingFurnaceLevel(purchaseCounts);
    return level > 0 ? cookingFurnaceChain[level - 1] : null;
  }

  /// Returns the ID of the highest owned cooking pot, or null if none owned.
  MelvorId? highestCookingPotId(Map<MelvorId, int> purchaseCounts) {
    final level = cookingPotLevel(purchaseCounts);
    return level > 0 ? cookingPotChain[level - 1] : null;
  }
}

/// The bank slot pricing formula from Melvor.
/// https://wiki.melvoridle.com/w/Bank
int calculateBankSlotCost(int slotsPurchased) {
  final n = slotsPurchased;
  final cost = (132728500 * (n + 2) / pow(142015, 163 / (122 + n))).floor();
  return cost.clamp(0, 5000000);
}
