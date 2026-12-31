import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/action_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/astrology.dart';
import 'package:logic/src/data/expansion.dart';
import 'package:logic/src/data/fishing.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/mining.dart';
import 'package:logic/src/data/modifier_items.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/recipe.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/fishing_catch.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

export 'package:logic/src/action_state.dart'
    show NoSelectedRecipe, RecipeSelection, SelectedRecipe;

export 'agility.dart';
export 'alt_magic.dart';
export 'archaeology.dart';
export 'astrology.dart';
export 'cartography.dart';
export 'combat.dart';
export 'cooking.dart';
export 'crafting.dart';
export 'farming.dart';
export 'firemaking.dart';
export 'fishing.dart';
export 'fletching.dart';
export 'harvesting.dart';
export 'herblore.dart';
export 'items.dart';
export 'mining.dart';
export 'recipe.dart';
export 'runecrafting.dart';
export 'smithing.dart';
export 'summoning.dart';
export 'thieving.dart';
export 'woodcutting.dart';
export 'world_map.dart';

/// Hard-coded list of skills.  We sometimes wish to refer to a skill in code
/// this allows us to do that at compile time rather than at runtime.
/// These are essentially "Action Types" in the sense that they are the types
/// of actions that can be performed by the player.
enum Skill {
  // Combat skills
  combat('Combat', MelvorId('melvorD:Combat')),
  hitpoints('Hitpoints', MelvorId('melvorD:Hitpoints')),
  attack('Attack', MelvorId('melvorD:Attack')),
  strength('Strength', MelvorId('melvorD:Strength')),
  defence('Defence', MelvorId('melvorD:Defence')),
  ranged('Ranged', MelvorId('melvorD:Ranged')),
  magic('Magic', MelvorId('melvorD:Magic')),
  prayer('Prayer', MelvorId('melvorD:Prayer')),
  slayer('Slayer', MelvorId('melvorD:Slayer')),
  // Passive skills
  town('Township', MelvorId('melvorD:Township')),
  farming('Farming', MelvorId('melvorD:Farming')),

  // Other skills
  woodcutting('Woodcutting', MelvorId('melvorD:Woodcutting')),
  firemaking('Firemaking', MelvorId('melvorD:Firemaking')),
  fishing('Fishing', MelvorId('melvorD:Fishing')),
  cooking('Cooking', MelvorId('melvorD:Cooking')),
  mining('Mining', MelvorId('melvorD:Mining')),
  smithing('Smithing', MelvorId('melvorD:Smithing')),
  thieving('Thieving', MelvorId('melvorD:Thieving')),
  fletching('Fletching', MelvorId('melvorD:Fletching')),
  crafting('Crafting', MelvorId('melvorD:Crafting')),
  herblore('Herblore', MelvorId('melvorD:Herblore')),
  runecrafting('Runecrafting', MelvorId('melvorD:Runecrafting')),
  agility('Agility', MelvorId('melvorD:Agility')),
  summoning('Summoning', MelvorId('melvorD:Summoning')),
  astrology('Astrology', MelvorId('melvorD:Astrology')),
  altMagic('Alt. Magic', MelvorId('melvorD:AltMagic')),

  // Expansion skills
  archaeology(
    'Archaeology',
    MelvorId('melvorAoD:Archaeology'),
    expansion: Expansion.atlasOfDiscovery,
  ),
  cartography(
    'Cartography',
    MelvorId('melvorAoD:Cartography'),
    expansion: Expansion.atlasOfDiscovery,
  ),
  // Harvesting has only abyssal levels: every vein grants abyssal XP and no
  // normal XP, so its level stays 1 (`Harvesting.maxLevelCap`).
  harvesting(
    'Harvesting',
    MelvorId('melvorItA:Harvesting'),
    expansion: Expansion.intoTheAbyss,
  ),

  /// Into the Abyss's Corruption: abyssal levels only, trained by killing
  /// corrupted monsters (corruption.js).
  corruption(
    'Corruption',
    MelvorId('melvorItA:Corruption'),
    expansion: Expansion.intoTheAbyss,
  );

  const Skill(this.name, this.id, {this.expansion});

  /// Returns the skill for the given name (e.g., "Woodcutting").
  /// Used for deserializing saved game state. Throws if not recognized.
  factory Skill.fromName(String name) {
    return Skill.values.firstWhere((e) => e.name == name);
  }

  /// Returns the skill for the given ID.
  /// Throws if the skill is not recognized.
  factory Skill.fromId(MelvorId id) {
    return _byFullId[id.fullId] ??
        (throw ArgumentError('Unknown skill ID: $id'));
  }

  /// Returns the skill for the given ID, or null for a skill this game does
  /// not implement (such as an expansion's Cartography).
  static Skill? maybeFromId(MelvorId id) => _byFullId[id.fullId];

  final String name;

  /// The level a new character has in this skill: 10 Hitpoints, 1 elsewhere.
  int get startingLevel => this == hitpoints ? 10 : 1;

  /// The Melvor ID for this skill (e.g., melvorD:Woodcutting).
  final MelvorId id;

  /// The expansion that adds this skill, or null for a base-game skill.
  ///
  /// An expansion skill exists only in games whose registries include its
  /// expansion: see `Registries.skills`.
  final Expansion? expansion;

  static final Map<String, Skill> _byFullId = {
    for (final skill in values) skill.id.fullId: skill,
  };

  /// Skills that have actions requiring inputs (consuming skills).
  /// For solver: these skills need inventory tracking to properly plan
  /// input gathering before training the skill.
  static const Set<Skill> consumingSkills = {
    Skill.firemaking,
    Skill.cooking,
    Skill.smithing,
    Skill.fletching,
    Skill.crafting,
    Skill.herblore,
    Skill.runecrafting,
    Skill.agility,
    Skill.summoning,
    Skill.altMagic,
  };

  /// Returns true if this skill requires inputs to train.
  bool get isConsuming => consumingSkills.contains(this);

  /// Combat-related skills that familiars can provide bonuses for.
  static const Set<Skill> combatSkills = {
    Skill.attack,
    Skill.strength,
    Skill.defence,
    Skill.hitpoints,
    Skill.ranged,
    Skill.magic,
    Skill.prayer,
    Skill.slayer,
  };

  /// Returns true if this is a combat-related skill.
  bool get isCombatSkill => combatSkills.contains(this);

  /// Whether this is a skill with its own level in Melvor.
  ///
  /// False for [combat] (groups monster actions), [altMagic] (whose
  /// actions train [magic]) and [corruption] (which has only abyssal
  /// levels: `Corruption.maxLevelCap` is 1).
  bool get hasLevel => this != combat && this != altMagic && this != corruption;

  /// Whether this skill trains only abyssal levels, its normal level staying
  /// 1 (`Harvesting.maxLevelCap`, `Corruption.maxLevelCap`).
  bool get onlyAbyssalLevels => this == harvesting || this == corruption;

  /// The skill whose XP and level this skill's actions train: [magic] for
  /// [altMagic] (Melvor's Magic skill is the `AltMagic` class, so spells
  /// and combat Magic share one XP total), itself otherwise.
  Skill get leveledSkill => this == altMagic ? magic : this;

  /// Whether this skill's actions earn mastery. Alt. Magic actions don't
  /// (altMagic.js `hasMastery`), and combat and Township have none.
  bool get hasMastery => _masterySkills.contains(this);

  static const Set<Skill> _masterySkills = {
    Skill.farming,
    Skill.woodcutting,
    Skill.firemaking,
    Skill.fishing,
    Skill.cooking,
    Skill.mining,
    Skill.smithing,
    Skill.thieving,
    Skill.fletching,
    Skill.crafting,
    Skill.herblore,
    Skill.runecrafting,
    Skill.agility,
    Skill.summoning,
    Skill.astrology,
    Skill.archaeology,
    Skill.harvesting,
  };

  /// Returns the asset path for this skill's icon.
  String get assetPath {
    final lower = name.toLowerCase();
    if (this == Skill.altMagic) {
      return 'assets/media/skills/magic/magic.png';
    }
    return 'assets/media/skills/$lower/$lower.png';
  }
}

/// Base class for all actions that can occupy the "active" slot.
/// Subclasses: SkillAction (duration-based with xp/outputs) and CombatAction.
@immutable
abstract class Action {
  const Action({required this.id, required this.name, required this.skill});

  final ActionId id;

  final String name;
  final Skill skill;
}

/// An action whose completions earn skill XP and mastery.
///
/// Mastery (the per-action level, the skill's pool, mastery tokens) is
/// defined over these, not over [SkillAction]: a farming crop earns mastery
/// without being an action the player performs.
abstract interface class Masterable implements Action {
  /// Skill XP granted per completion.
  int get xp;

  /// Skill level at which this action unlocks.
  int get unlockLevel;

  /// Seconds of "action time" the mastery XP formula charges for one
  /// completion. See https://wiki.melvoridle.com/w/Mastery.
  double get masteryActionTime;

  /// The category this action belongs to, for category-scoped modifiers.
  MelvorId? get categoryId;

  /// The realm the action belongs to and the abyssal level and XP it asks
  /// for and grants.
  RealmPlacement get placement;

  /// Whether this action has mastery. One Melvor marks `noMastery` (Cooking's
  /// Lemon Cake) earns no mastery XP and is left out of the skill's mastery
  /// totals (`Cooking.computeTotalMasteryActions`).
  bool get hasMastery;
}

/// Orders actions by what unlocks them: abyssal level, then level.
int compareByUnlockLevel(Masterable a, Masterable b) {
  final abyssal = a.placement.abyssalLevel.compareTo(b.placement.abyssalLevel);
  return abyssal != 0 ? abyssal : a.unlockLevel.compareTo(b.unlockLevel);
}

/// Lists of actions for the player to choose from.
///
/// The data lists each expansion's actions after the base game's, whatever
/// their level, so a list shown as it comes puts them out of place.
extension InUnlockOrder<T extends Masterable> on Iterable<T> {
  /// These by [compareByUnlockLevel]; those unlocked together keep the
  /// data's order.
  List<T> inUnlockOrder() {
    final sorted = toList();
    mergeSort(sorted, compare: compareByUnlockLevel);
    return sorted;
  }

  /// These grouped by category, in the order the categories first appear,
  /// each [inUnlockOrder] (Melvor: `sortRecipesByCategoryAndLevel`).
  List<T> byCategoryInUnlockOrder() => [
    for (final group in groupListsBy((action) => action.categoryId).values)
      ...group.inUnlockOrder(),
  ];
}

/// Artisan skills charge a flat mastery action time regardless of how long
/// the recipe actually takes: 1.7s (Smithing, Runecrafting, Herblore)
/// unless the skill overrides it.
mixin ArtisanMasteryTime on SkillAction {
  @override
  double get masteryActionTime => 1.7;

  @override
  bool get masteryChargesModifiedInterval => false;
}

List<Droppable> defaultRewards(SkillAction action, RecipeSelection selection) {
  // masteryLevel is only used by HerbloreAction (which overrides
  // rewardsAtLevel with TieredDrop), so the value here doesn't matter.
  final outputs = action.recipe.outputsFor(selection, masteryLevel: 1);
  return [...outputs.entries.map((e) => Drop(e.key, count: e.value))];
}

/// A skill-based action that completes after a duration, granting xp and drops.
/// This covers woodcutting, firemaking, fishing, smithing, and mining actions.
@immutable
class SkillAction extends Action implements Masterable {
  const SkillAction({
    required super.id,
    required super.skill,
    required super.name,
    required Duration duration,
    required this.xp,
    required this.unlockLevel,
    this.recipe = Recipe.none,
    this.rewardsAtLevel = defaultRewards,
    this.placement = RealmPlacement.melvor,
    this.subcategoryIds = const {},
  }) : minDuration = duration,
       maxDuration = duration;

  const SkillAction.ranged({
    required super.id,
    required super.skill,
    required super.name,
    required this.minDuration,
    required this.maxDuration,
    required this.xp,
    required this.unlockLevel,
    this.recipe = Recipe.none,
    this.rewardsAtLevel = defaultRewards,
    this.placement = RealmPlacement.melvor,
    this.subcategoryIds = const {},
  });

  @override
  final int xp;
  @override
  final RealmPlacement placement;
  @override
  final int unlockLevel;
  final Duration minDuration;
  final Duration maxDuration;

  /// The subcategories the data puts this action in, for modifiers scoped to
  /// one. `Registries.subcategoriesOf` adds those Melvor derives from the
  /// product.
  final Set<MelvorId> subcategoryIds;

  /// What one completion consumes and produces.
  final Recipe recipe;

  /// The category ID for this action, if applicable.
  /// Used for category-scoped modifiers (e.g., cooking Fire/Furnace/Pot).
  /// Override in subclasses that have categories.
  @override
  MelvorId? get categoryId => null;

  /// Seconds of "action time" the mastery XP formula charges for one
  /// completion of this action. See https://wiki.melvoridle.com/w/Mastery.
  ///
  /// This is deliberately not the same thing as [maxDuration]. Duration
  /// answers "how long does this take" - which for mining and thieving means
  /// the interval between attempts, not the time to completion. Mastery
  /// charges its own rate, so each action states it rather than having the
  /// formula infer it from the skill.
  ///
  /// Defaults to the action's own duration, which is what the gathering
  /// skills use. Artisan skills mix in [ArtisanMasteryTime]; firemaking and
  /// cooking scale their interval.
  @override
  double get masteryActionTime => maxDuration.inMilliseconds / 1000;

  /// Whether a completion charges mastery (and mark chances) for the
  /// action's interval after interval modifiers, as Melvor's gathering
  /// skills do (`masteryModifiedInterval` is their `actionInterval`), rather
  /// than the fixed [masteryActionTime] the artisan skills charge.
  bool get masteryChargesModifiedInterval => true;

  @override
  bool get hasMastery => true;

  /// Function that returns drops for this action based on recipe selection.
  final List<Droppable> Function(SkillAction action, RecipeSelection selection)
  rewardsAtLevel;

  bool get isFixedDuration => minDuration == maxDuration;

  Duration get meanDuration {
    final totalMicroseconds =
        (minDuration.inMicroseconds + maxDuration.inMicroseconds) ~/ 2;
    return Duration(microseconds: totalMicroseconds);
  }

  Tick rollDuration(Random random) {
    if (isFixedDuration) {
      return ticksFromDuration(minDuration);
    }
    final minTicks = ticksFromDuration(minDuration);
    final maxTicks = ticksFromDuration(maxDuration);
    // random.nextInt(n) creates [0, n-1] so use +1 to produce a uniform random
    // value between minTicks and maxTicks (inclusive).
    return minTicks + random.nextInt((maxTicks - minTicks) + 1);
  }

  /// Returns the drops for this action given the recipe selection.
  List<Droppable> rewardsForSelection(RecipeSelection selection) =>
      rewardsAtLevel(this, selection);

  /// The chance (0 to 1) this action's doubled items are doubled:
  /// globalItemDoublingChance plus the scoped skillItemDoublingChance
  /// (Melvor: `Skill.getDoublingChance`).
  double doublingChance(ModifierAccessors modifiers) {
    final skillChance = modifiers.skillItemDoublingChance(
      skillId: skill.id,
      actionId: id.localId,
      categoryId: categoryId,
    );
    final globalChance = modifiers.globalItemDoublingChance;
    return ((skillChance + globalChance) / 100.0).clamp(0.0, 1.0);
  }

  /// What the primary product is multiplied by after the doubling roll:
  /// 2 to the power of doubleItemsSkill plus bypassDoubleItemsSkill
  /// (Melvor: `Skill.applyPrimaryProductMultipliers`).
  int itemMultiplier(ModifierAccessors modifiers) {
    final doublings =
        modifiers.doubleItemsSkill(
          skillId: skill.id,
          actionId: id.localId,
          categoryId: categoryId,
        ) +
        modifiers.bypassDoubleItemsSkill(skillId: skill.id);
    return doublings > 0 ? 1 << doublings : 1;
  }

  /// The mean factor the doubling chance and [itemMultiplier] scale the
  /// primary product by, for estimates.
  double expectedPrimaryMultiplier(ModifierAccessors modifiers) =>
      (1 + doublingChance(modifiers)) * itemMultiplier(modifiers);

  /// How item doubling treats [drop], one of this action's drops (see
  /// [ItemDoubling]).
  ItemDoubling doublingOf(Droppable drop) => switch (drop) {
    // Rare drops come from Skill.addCommonRewards, which never doubles.
    RareDrop() || MiningSuperiorGemDrop() => ItemDoubling.none,
    TieredDrop() || FishingCatchDrop() => ItemDoubling.primary,
    Drop(:final itemId) when recipe.outputs.containsKey(itemId) =>
      ItemDoubling.primary,
    _ => ItemDoubling.none,
  };
}

/// How item doubling applies to one of an action's drops. Melvor doubles
/// only the primary product (`Skill.applyPrimaryProductMultipliers`, from
/// `modifyPrimaryProductQuantity`), plus a few skills' own items on the
/// doubling roll alone.
enum ItemDoubling {
  /// Never doubled: random products such as Bird Nests, rare drops and
  /// superior gems.
  none,

  /// Doubled on the doubling chance, without the item multiplier:
  /// Thieving's loot, mining gems and Astrology's random items.
  chance,

  /// The doubling chance and then the item multiplier: the primary
  /// product, fishing's catch and Firemaking's products.
  primary,
}

class DropsRegistry {
  DropsRegistry(
    this._skillDrops, {
    required this.randomGems,
    this.randomSuperiorGems,
    this.randomJewelry,
    this.randomAbyssalGems,
    this.randomFragments,
    this.randomFiremakingOils,
    this.fishingJunk,
    this.fishingSpecialByRealm = const {},
    this.modifierItems = const ModifierItemScopes.empty(),
    this.astrologyRandomItemChances = const {},
  });

  final Map<Skill, List<Droppable>> _skillDrops;

  /// The items the item-granting modifiers name, by skill.
  final ModifierItemScopes modifierItems;

  /// The global random gem table, rolled by mining swings and by the
  /// additionalRandomGemChance modifier.
  final Droppable randomGems;

  /// The jewelry a bird nest can turn into (woodcuttingJewelryChance), picked
  /// uniformly. Null when the game data has none.
  final DropTable? randomJewelry;

  /// The superior gem table Throne of the Herald's gem rocks roll, or null
  /// without that expansion.
  final DropTable? randomSuperiorGems;

  /// Into the Abyss's random abyssal gem table, rolled by abyssal rocks and
  /// the additionalRandomAbyssalGemChance modifiers, or null without that
  /// expansion (Melvor: `game.randomAbyssalGemTable`).
  final DropTable? randomAbyssalGems;

  /// Into the Abyss's random fragment table, rolled by the
  /// additionalRandomFragmentChance modifier (`game.randomFragmentTable`).
  final DropTable? randomFragments;

  /// Into the Abyss's random firemaking oil table, rolled by the
  /// additionalRandomFiremakingOilChance modifier
  /// (`game.randomFiremakingOilTable`).
  final DropTable? randomFiremakingOils;

  /// The gem roll of a rock that the miningGemChance modifier boosts.
  late final MiningGemDrop miningGems = MiningGemDrop(randomGems);

  /// The gem roll of a rock the modifier doesn't raise (essence).
  late final MiningGemDrop _essenceMiningGems = MiningGemDrop(
    randomGems,
    usesGemChanceModifier: false,
  );

  /// The junk drop table for fishing (shared across all areas).
  final DropTable? fishingJunk;

  /// Fishing's special catch per realm (`Fishing.specialItems`): every area
  /// of a realm shares its realm's table.
  final Map<Realm, DropTable> fishingSpecialByRealm;

  /// The Melvor realm's special catch table.
  DropTable? get fishingSpecial => fishingSpecialByRealm[Realm.melvor];

  /// Each stardust's base chance, in percent, to be found by a constellation
  /// that lists it in its `randomItems` (`Astrology.baseRandomItemChances`).
  final Map<MelvorId, double> astrologyRandomItemChances;

  /// The stardust studying [constellation] can find: only its own
  /// `randomItems`, so Melvor's constellations never find Abyssal Stardust
  /// (`Astrology.actionRewards`).
  List<Drop> astrologyDrops(AstrologyAction constellation) =>
      _astrologyDrops.putIfAbsent(
        constellation.id.localId,
        () => [
          for (final itemId in constellation.randomItems)
            Drop(itemId, rate: (astrologyRandomItemChances[itemId] ?? 0) / 100),
        ],
      );

  final _astrologyDrops = <MelvorId, List<Drop>>{};

  /// The skill-level drops [skill]'s actions in [realm] roll in game mode
  /// [gameModeId]: rare drops scoped to another realm or mode are left out
  /// (Skill.rollForRareDrops).
  List<Droppable> forSkill(
    Skill skill, {
    Realm realm = Realm.melvor,
    MelvorId gameModeId = GameModeRegistry.standardId,
  }) => _skillDropsByScope.putIfAbsent((skill, realm, gameModeId), () {
    return [
      for (final drop in _skillDrops[skill] ?? const <Droppable>[])
        if (drop is! RareDrop ||
            (drop.dropsIn(realm) && drop.happensIn(gameModeId)))
          drop,
    ];
  });

  final _skillDropsByScope = <(Skill, Realm, MelvorId), List<Droppable>>{};

  /// Returns the mastery token drop for a skill, or null if the skill
  /// doesn't have mastery tokens (combat skills, Township, Alt. Magic).
  MasteryTokenDrop? masteryTokenForSkill(Skill skill) {
    if (!MasteryTokenDrop.skillHasMasteryToken(skill)) {
      return null;
    }
    return MasteryTokenDrop(skill: skill);
  }

  /// Returns all drops that should be processed when a skill action completes.
  /// This combines action-level drops (from the action), skill-level drops,
  /// and global drops into a single list. Includes both simple Drops and
  /// DropTables, which are processed uniformly via Droppable.roll().
  /// Note: Only SkillActions have rewards - CombatActions handle drops
  /// differently.
  ///
  /// Mastery token drops are NOT included here because they require context
  /// (unlocked action count) to roll. They are handled separately in
  /// rollAndCollectDrops.
  ///
  /// Rare drops limited to other game modes than [gameModeId] (the save's)
  /// are left out.
  List<Droppable> allDropsForAction(
    SkillAction action,
    RecipeSelection selection, {
    MelvorId gameModeId = GameModeRegistry.standardId,
  }) {
    return [
      // A catch is the fish, junk or a special item, on one roll.
      if (action is FishingAction)
        _fishingCatch(action)
      else
        ...action.rewardsForSelection(selection),
      // Skill-level drops (may include DropTables).
      ...forSkill(
        action.skill,
        realm: action.placement.realm,
        gameModeId: gameModeId,
      ),
      if (action is MiningAction) ..._miningGemDrops(action),
      if (action is AstrologyAction) ...astrologyDrops(action),
    ];
  }

  /// The gem rolls of a mining swing (`Mining.actionRewards`): every rock
  /// rolls for a gem (Pure Essence for Runestone instead), and gem rocks
  /// also roll for a superior gem.
  List<Droppable> _miningGemDrops(MiningAction action) {
    final replacement = action.gemReplacementId;
    final superiorChance = action.superiorGemChancePercent;
    final superiorGems = randomSuperiorGems;
    return [
      if (replacement != null)
        MiningGemDrop(Drop(replacement), usesGemChanceModifier: false)
      else if (action.giveGems)
        miningGems
      else
        _essenceMiningGems,
      if (superiorChance != null && superiorGems != null)
        MiningSuperiorGemDrop(superiorGems, rate: superiorChance / 100),
    ];
  }

  /// The catch of a fishing completion in [action]'s area: its fish, the
  /// junk items and the realm's special items, on the area's chances.
  FishingCatchDrop _fishingCatch(FishingAction action) {
    final area = action.area;
    return FishingCatchDrop(
      fish: Drop(action.productId),
      junk: fishingJunk,
      special: fishingSpecialByRealm[area.realm],
      chances: FishingCatchChances.ofArea(area),
    );
  }
}

/// The subcategories a recipe's [json] names: `subcategoryID` for one,
/// `subcategories` for several.
Set<MelvorId> parseSubcategoryIds(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final ids = <String>[
    if (json['subcategoryID'] != null) json['subcategoryID'] as String,
    ...(json['subcategories'] as List<dynamic>? ?? const []).cast<String>(),
  ];
  return {
    for (final id in ids)
      MelvorId.fromJsonWithNamespace(id, defaultNamespace: namespace),
  };
}

/// The most [applySkillCostReduction] takes off an input, in percent.
const int maxSkillCostReduction = 80;

/// [inputs] with skillCostReduction taken off every item: [percent] (at most
/// 80), rounded up, never below 1 (Melvor: `Skill.modifyItemCost`).
Map<MelvorId, int> applySkillCostReduction(
  Map<MelvorId, int> inputs,
  num percent,
) {
  if (percent <= 0 || inputs.isEmpty) return inputs;
  return {
    for (final entry in inputs.entries)
      entry.key: reducedItemCost(entry.value, percent),
  };
}

/// [quantity] of an input after a cost reduction of [percent] (at most
/// 80), rounded up, never below 1 (Melvor: `Skill.modifyItemCost`).
///
/// Multiplies before dividing so a whole result stays whole: Melvor's
/// `100 * (1 - 0.45)` is 55.000000000000007 and rounds up to 56.
int reducedItemCost(int quantity, num percent) {
  if (percent <= 0) return quantity;
  final kept = 100 - min(percent, maxSkillCostReduction);
  return max(1, (quantity * kept / 100).ceil());
}
