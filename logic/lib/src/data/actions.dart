import 'dart:math';

import 'package:logic/src/action_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/expansion.dart';
import 'package:logic/src/data/fishing.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/mining.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

export 'package:logic/src/action_state.dart'
    show NoSelectedRecipe, RecipeSelection, SelectedRecipe;

export 'agility.dart';
export 'alt_magic.dart';
export 'astrology.dart';
export 'combat.dart';
export 'cooking.dart';
export 'crafting.dart';
export 'farming.dart';
export 'firemaking.dart';
export 'fishing.dart';
export 'fletching.dart';
export 'herblore.dart';
export 'items.dart';
export 'mining.dart';
export 'runecrafting.dart';
export 'smithing.dart';
export 'summoning.dart';
export 'thieving.dart';
export 'woodcutting.dart';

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

  /// Skills that apply to all combat (Defence, Hitpoints, Prayer, Slayer).
  /// These are used regardless of CombatType.
  static const Set<Skill> universalCombatSkills = {
    Skill.defence,
    Skill.hitpoints,
    Skill.prayer,
    Skill.slayer,
  };

  /// Returns true if this is a combat-related skill.
  bool get isCombatSkill => combatSkills.contains(this);

  /// Whether this is a skill with its own level in Melvor.
  ///
  /// False for [combat] (groups monster actions) and [altMagic] (whose
  /// actions train [magic]).
  bool get hasLevel => this != combat && this != altMagic;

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
}

/// Artisan skills charge a flat mastery action time regardless of how long
/// the recipe actually takes.
mixin ArtisanMasteryTime on SkillAction {
  @override
  double get masteryActionTime => 1.7;
}

/// Represents an alternative recipe for a SkillAction.
/// Used when Melvor data has `alternativeCosts` instead of `itemCosts`.
/// Each alternative has different input costs and may produce different
/// output quantities via the quantityMultiplier.
@immutable
class AlternativeRecipe {
  const AlternativeRecipe({
    required this.inputs,
    required this.quantityMultiplier,
  });

  /// The item costs for this recipe variant.
  final Map<MelvorId, int> inputs;

  /// Multiplier applied to base output quantity.
  final int quantityMultiplier;
}

/// Parses alternativeCosts from Melvor JSON.
/// Returns null if not present.
List<AlternativeRecipe>? parseAlternativeCosts(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final alternatives = json['alternativeCosts'] as List<dynamic>?;
  if (alternatives == null || alternatives.isEmpty) return null;

  return alternatives.map((alt) {
    final altMap = alt as Map<String, dynamic>;
    final itemCosts = altMap['itemCosts'] as List<dynamic>? ?? [];
    final inputs = <MelvorId, int>{};
    for (final cost in itemCosts) {
      final costMap = cost as Map<String, dynamic>;
      final itemId = MelvorId.fromJsonWithNamespace(
        costMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = costMap['quantity'] as int;
      inputs[itemId] = quantity;
    }
    return AlternativeRecipe(
      inputs: inputs,
      quantityMultiplier: altMap['quantityMultiplier'] as int? ?? 1,
    );
  }).toList();
}

List<Droppable> defaultRewards(SkillAction action, RecipeSelection selection) {
  // masteryLevel is only used by HerbloreAction (which overrides
  // rewardsAtLevel with TieredDrop), so the value here doesn't matter.
  final outputs = action.outputsForRecipe(selection, masteryLevel: 1);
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
    this.outputs = const {},
    this.inputs = const {},
    this.alternativeRecipes,
    this.rewardsAtLevel = defaultRewards,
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
    this.outputs = const {},
    this.inputs = const {},
    this.alternativeRecipes,
    this.rewardsAtLevel = defaultRewards,
  });

  @override
  final int xp;
  @override
  final int unlockLevel;
  final Duration minDuration;
  final Duration maxDuration;
  final Map<MelvorId, int> inputs;
  final Map<MelvorId, int> outputs;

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
  double get masteryActionTime => maxDuration.inSeconds.toDouble();

  double expectedOutputPerTick(MelvorId itemId) {
    return (outputs[itemId] ?? 0) / ticksFromDuration(meanDuration).toDouble();
  }

  /// Returns how many times this action must run to produce [quantity] of
  /// [itemId].
  int actionsNeededForOutput(MelvorId itemId, int quantity) {
    final outputsPerAction = outputs[itemId] ?? 1;
    return (quantity / outputsPerAction).ceil();
  }

  /// Alternative recipes (from alternativeCosts in Melvor JSON).
  /// When non-null, this replaces the `inputs` field - the user selects
  /// which recipe to use, and each recipe may have a quantity multiplier.
  final List<AlternativeRecipe>? alternativeRecipes;

  /// Function that returns drops for this action based on recipe selection.
  final List<Droppable> Function(SkillAction action, RecipeSelection selection)
  rewardsAtLevel;

  /// Whether this action has alternative recipes to choose from.
  bool get hasAlternativeRecipes =>
      alternativeRecipes != null && alternativeRecipes!.isNotEmpty;

  /// Returns the base (unmodified) inputs for the given recipe selection.
  ///
  /// This does NOT apply cost reduction modifiers. Gameplay code that needs
  /// modifier-adjusted costs should use `GlobalState.effectiveInputs` instead.
  Map<MelvorId, int> inputsForRecipe(RecipeSelection selection) {
    return switch (selection) {
      NoSelectedRecipe() => inputs,
      SelectedRecipe(:final index) =>
        alternativeRecipes![index.clamp(0, alternativeRecipes!.length - 1)]
            .inputs,
    };
  }

  /// Returns the outputs for the given recipe selection.
  /// For NoSelectedRecipe, returns the base outputs.
  /// For SelectedRecipe, applies quantityMultiplier from the selected recipe.
  /// [masteryLevel] is used by herblore to select the correct potion tier;
  /// other skills ignore it.
  Map<MelvorId, int> outputsForRecipe(
    RecipeSelection selection, {
    required int masteryLevel,
  }) {
    return switch (selection) {
      NoSelectedRecipe() => outputs,
      SelectedRecipe(:final index) => () {
        final recipe =
            alternativeRecipes![index.clamp(0, alternativeRecipes!.length - 1)];
        return outputs.map(
          (key, value) => MapEntry(key, value * recipe.quantityMultiplier),
        );
      }(),
    };
  }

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

  /// Returns the item doubling probability (0.0-1.0) for this action.
  ///
  /// Combines skillItemDoublingChance (skill-scoped), globalItemDoublingChance
  /// (unscoped), and doubleItemsSkill (skill/action/category-scoped).
  /// All three are percentage points that stack additively.
  double doublingChance(ModifierAccessors modifiers) {
    final skillChance = modifiers.skillItemDoublingChance(
      skillId: skill.id,
      actionId: id.localId,
      categoryId: categoryId,
    );
    final globalChance = modifiers.globalItemDoublingChance;
    final doubleItems = modifiers.doubleItemsSkill(
      skillId: skill.id,
      actionId: id.localId,
      categoryId: categoryId,
    );
    return ((skillChance + globalChance + doubleItems) / 100.0).clamp(0.0, 1.0);
  }
}

class DropsRegistry {
  DropsRegistry(
    this._skillDrops, {
    required this.randomGems,
    this.randomSuperiorGems,
    this.randomJewelry,
    this.fishingJunk,
    this.fishingSpecial,
  });

  final Map<Skill, List<Droppable>> _skillDrops;

  /// The global random gem table, rolled by mining swings and by the
  /// additionalRandomGemChance modifier.
  final Droppable randomGems;

  /// The jewelry a bird nest can turn into (woodcuttingJewelryChance), picked
  /// uniformly. Null when the game data has none.
  final DropTable? randomJewelry;

  /// The superior gem table Throne of the Herald's gem rocks roll, or null
  /// without that expansion.
  final DropTable? randomSuperiorGems;

  /// The gem roll of a rock that the miningGemChance modifier boosts.
  late final MiningGemDrop miningGems = MiningGemDrop(randomGems);

  /// The gem roll of a rock the modifier doesn't raise (essence).
  late final MiningGemDrop _essenceMiningGems = MiningGemDrop(
    randomGems,
    usesGemChanceModifier: false,
  );

  /// The junk drop table for fishing (shared across all areas).
  final DropTable? fishingJunk;

  /// The special drop table for fishing (shared across all areas).
  final DropTable? fishingSpecial;

  /// Returns all skill-level drops for a given skill.
  List<Droppable> forSkill(Skill skill) {
    return _skillDrops[skill] ?? [];
  }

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
  List<Droppable> allDropsForAction(
    SkillAction action,
    RecipeSelection selection,
  ) {
    return [
      ...action.rewardsForSelection(selection),
      ...forSkill(action.skill), // Skill-level drops (may include DropTables)
      if (action is MiningAction) ..._miningGemDrops(action),
      // Fishing junk/special drops based on area's chances.
      if (action is FishingAction) ..._fishingDrops(action),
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

  /// Returns fishing junk/special drops for the given action's area.
  List<Droppable> _fishingDrops(FishingAction action) {
    final area = action.area;
    return [
      if (fishingJunk != null && area.junkChance > 0)
        FishingJunkDrop(fishingJunk!, rate: area.junkChance),
      if (fishingSpecial != null && area.specialChance > 0)
        FishingSpecialDrop(fishingSpecial!, rate: area.specialChance),
    ];
  }
}
