import 'dart:math';

import 'package:logic/src/data/actions.dart' show HerbloreAction, Skill;
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:meta/meta.dart';

/// Base class for anything that can be dropped.
abstract class Droppable {
  const Droppable();

  /// Rolls this drop and returns the ItemStack if successful, null otherwise.
  ItemStack? roll(ItemRegistry items, Random random);

  /// Returns the expected items per action for prediction purposes.
  /// Maps MelvorId string to expected count (rate * count for simple drops).
  Map<MelvorId, double> get expectedItems;
}

/// Computes expected items per action from a list of drops.
/// If [doublingChance] is provided (0.0-1.0), applies it as a multiplier.
Map<MelvorId, double> expectedItemsForDrops(
  List<Droppable> drops, {
  double doublingChance = 0.0,
}) {
  final result = <MelvorId, double>{};
  final multiplier = 1.0 + doublingChance;
  for (final drop in drops) {
    final expectedItems = drop.expectedItems;
    for (final entry in expectedItems.entries) {
      result[entry.key] = (result[entry.key] ?? 0) + entry.value * multiplier;
    }
  }
  return result;
}

/// A single item drop with an optional activation rate.
///
/// This is separate from [RareDrop] because they correspond to different JSON
/// structures in the Melvor data: simple drops have a numeric `chance` field,
/// while rare drops have a complex `chance` object with scaling parameters.
@immutable
class Drop extends Droppable {
  /// Creates a drop from a MelvorId.
  const Drop(this.itemId, {this.count = 1, this.rate = 1.0})
    : assert(count > 0, 'Count must be greater than 0');

  final MelvorId itemId;

  /// The chance this drop is triggered (0.0 to 1.0).
  final double rate;

  final int count;

  @override
  Map<MelvorId, double> get expectedItems => {itemId: count * rate};

  /// Creates an ItemStack with a fixed count (for fixed drops).
  ItemStack toItemStack(ItemRegistry items) {
    final item = items.byId(itemId);
    return ItemStack(item, count: count);
  }

  @override
  ItemStack? roll(ItemRegistry items, Random random) {
    if (rate < 1.0 && random.nextDouble() >= rate) {
      return null;
    }
    return toItemStack(items);
  }
}

/// A drop whose item depends on the action's mastery level.
///
/// Used for herblore potions where mastery thresholds determine the potion
/// tier produced (I at 1+, II at 20+, III at 50+, IV at 90+).
/// Follows the same context-dependent pattern as [ThievingUniqueDrop] and
/// [RareDrop].
@immutable
class TieredDrop extends Droppable {
  const TieredDrop(this.itemIds, {this.count = 1});

  /// Item IDs ordered by tier (index 0 = lowest tier).
  final List<MelvorId> itemIds;

  final int count;

  @override
  Map<MelvorId, double> get expectedItems {
    // TODO(eseidel): This should use the mastery-based tier, not always tier I.
    // The welcome-back dialog will show the wrong potion when mastery is high.
    return {itemIds.first: count.toDouble()};
  }

  @override
  ItemStack? roll(ItemRegistry items, Random random) {
    throw UnimplementedError(
      'TieredDrop.roll() requires context. Use rollWithContext() instead.',
    );
  }

  /// Rolls the drop, selecting the correct item for the given mastery level.
  ItemStack rollWithContext(ItemRegistry items, {required int masteryLevel}) {
    final tierIndex = HerbloreAction.tierIndexForMasteryLevel(masteryLevel);
    final id = itemIds[tierIndex.clamp(0, itemIds.length - 1)];
    return ItemStack(items.byId(id), count: count);
  }
}

/// A conditional drop that wraps any Droppable with a probability gate.
@immutable
class DropChance extends Droppable {
  const DropChance(this.child, {required this.rate});

  final Droppable child;

  /// The chance this drop is triggered (0.0 to 1.0).
  final double rate;

  @override
  ItemStack? roll(ItemRegistry items, Random random) {
    if (random.nextDouble() >= rate) {
      return null;
    }
    return child.roll(items, random);
  }

  @override
  Map<MelvorId, double> get expectedItems {
    final childItems = child.expectedItems;
    return childItems.map((key, value) => MapEntry(key, value * rate));
  }
}

/// The random gem roll of a mining swing, tagged for modifier handling.
///
/// Wraps the global random gem table with the base chance (1%). The
/// miningGemChance and offItemChance modifiers raise the effective rate
/// (Melvor: `Mining.getRockGemChance`).
@immutable
class MiningGemDrop extends DropChance {
  const MiningGemDrop(
    super.child, {
    super.rate = baseRate,
    this.usesGemChanceModifier = true,
  });

  /// Base chance of a gem per swing, before modifiers.
  static const double baseRate = 0.01;

  /// Whether miningGemChance raises this rock's chance: only rocks marked
  /// `giveGems`, and never Pure Essence. offItemChance applies regardless.
  final bool usesGemChanceModifier;
}

/// The superior gem roll of a Throne of the Herald gem rock, tagged for the
/// qualitySuperiorGemChance modifier (`Mining.getRockSuperiorGemChance`).
@immutable
class MiningSuperiorGemDrop extends DropChance {
  const MiningSuperiorGemDrop(super.child, {required super.rate});
}

/// A unique drop shared by every NPC of a thieving area, tagged for the
/// thieving modifiers `thievingAreaUniqueChance` and
/// `thievingAreaUniqueChancePercent` (Melvor: `Thieving.areaUniqueChance`).
@immutable
class ThievingAreaDrop extends Drop {
  const ThievingAreaDrop(super.itemId, {super.count, super.rate});
}

/// An NPC's common loot, tagged for the thieving modifiers that act on a
/// common drop: `thievingAutoSellPrice`, `thievingMinerRandomBarChance` and
/// `thievingFarmerHerbSackChance`.
@immutable
class ThievingLootDrop extends DropChance {
  const ThievingLootDrop(super.child, {required super.rate});
}

/// Calculates drop chance based on player progress.
///
/// Different implementations handle fixed chances vs scaling with level/mastery.
@immutable
sealed class DropChanceCalculator {
  const DropChanceCalculator();

  /// Parses a rare drop's `chance` object (`Skill.getRareDropChance`).
  /// Melvor stores these chances as percentages (0.001 = 0.1%), so each is
  /// divided by 100 into a probability.
  factory DropChanceCalculator.fromJson(Map<String, dynamic> json) {
    double chance(String key) => (json[key] as num).toDouble() / 100;
    return switch (json['type'] as String) {
      'Fixed' => FixedChance(chance('chance')),
      'LevelScaling' => LevelScalingChance(
        baseChance: chance('baseChance'),
        maxChance: chance('maxChance'),
        scalingFactor: chance('scalingFactor'),
      ),
      'TotalMasteryScaling' => MasteryScalingChance(
        baseChance: chance('baseChance'),
        maxChance: chance('maxChance'),
        scalingFactor: chance('scalingFactor'),
      ),
      final type => throw ArgumentError('Unknown chance type: $type'),
    };
  }

  /// Calculates the effective drop chance given player context.
  double calculate({int skillLevel = 1, int totalMastery = 0});

  /// Returns a representative chance for estimation purposes.
  /// Uses mid-game defaults (level 50, 5000 mastery).
  double get estimatedChance => calculate(skillLevel: 50, totalMastery: 5000);
}

/// Fixed drop chance that doesn't scale with player progress.
@immutable
class FixedChance extends DropChanceCalculator {
  const FixedChance(this.chance);

  final double chance;

  @override
  double calculate({int skillLevel = 1, int totalMastery = 0}) => chance;

  @override
  double get estimatedChance => chance;
}

/// Drop chance that scales with skill level.
@immutable
class LevelScalingChance extends DropChanceCalculator {
  const LevelScalingChance({
    required this.baseChance,
    required this.maxChance,
    required this.scalingFactor,
  });

  final double baseChance;
  final double maxChance;
  final double scalingFactor;

  @override
  double calculate({int skillLevel = 1, int totalMastery = 0}) {
    final scaled = baseChance + (skillLevel * scalingFactor);
    return scaled.clamp(0.0, maxChance);
  }
}

/// Drop chance that scales with total mastery in the skill.
@immutable
class MasteryScalingChance extends DropChanceCalculator {
  const MasteryScalingChance({
    required this.baseChance,
    required this.maxChance,
    required this.scalingFactor,
  });

  final double baseChance;
  final double maxChance;
  final double scalingFactor;

  @override
  double calculate({int skillLevel = 1, int totalMastery = 0}) {
    final scaled = baseChance + (totalMastery * scalingFactor);
    return scaled.clamp(0.0, maxChance);
  }
}

/// A rare drop with dynamic chance based on skill level or mastery.
///
/// Rare drops have complex chance calculations that depend on the player's
/// progress. The chance is calculated at roll time based on the provided
/// skill level and total mastery.
///
/// This is separate from [Drop] because they correspond to different JSON
/// structures in the Melvor data: rare drops have a complex `chance` object
/// with type and scaling parameters, while simple drops have a numeric chance.
@immutable
class RareDrop extends Droppable {
  const RareDrop({
    required this.itemId,
    required this.chance,
    this.count = 1,
    this.requiredItemId,
    this.altItemId,
    this.realms = const {},
    this.gameModeIds = const {},
  });

  final MelvorId itemId;

  /// The realms whose actions roll this drop; empty for every realm
  /// (Skill.isCorrectRealmForRareDrop). The Gold Topaz Ring drops only in
  /// Melvor, Into the Abyss's Old Dusty Mitt only from abyssal fishing.
  final Set<Realm> realms;

  /// Whether an action in [realm] rolls this drop.
  bool dropsIn(Realm realm) => realms.isEmpty || realms.contains(realm);

  /// The game modes the drop happens in; empty means every mode
  /// (`RareSkillDrop.gamemodes`, such as Ancient Relics' Lesser Relics).
  final Set<MelvorId> gameModeIds;

  /// Whether the drop happens in the game mode [gameModeId]
  /// (`Skill.rollForRareDrops` skips drops for other modes).
  bool happensIn(MelvorId gameModeId) =>
      gameModeIds.isEmpty || gameModeIds.contains(gameModeId);

  /// Item dropped instead of [itemId] while the `allowSignetDrops` modifier
  /// is active (the Gold Topaz Ring becomes a Signet Ring half), or null.
  final MelvorId? altItemId;

  /// How the drop chance is calculated.
  final DropChanceCalculator chance;

  /// Number of items dropped.
  final int count;

  /// Item that must have been found for this drop to be available.
  final MelvorId? requiredItemId;

  @override
  Map<MelvorId, double> get expectedItems {
    // Use mid-game estimate for expected items calculation
    return {itemId: count * chance.estimatedChance};
  }

  @override
  ItemStack? roll(ItemRegistry items, Random random) {
    // RareDrop requires context (skill level, mastery) for correct drop rates.
    // Use rollWithContext() or handle RareDrop specially at call sites.
    throw UnimplementedError(
      'RareDrop.roll() requires context. Use rollWithContext() instead.',
    );
  }

  /// Rolls the drop with skill level and mastery context.
  ///
  /// Returns null if the roll fails or if requirements aren't met.
  ItemStack? rollWithContext(
    ItemRegistry items,
    Random random, {
    required int skillLevel,
    required int totalMastery,
    required bool hasRequiredItem,
    double chanceMultiplier = 1,
    bool useAltItem = false,
  }) {
    // Check requirements
    if (requiredItemId != null && !hasRequiredItem) {
      return null;
    }

    final rate =
        chance.calculate(skillLevel: skillLevel, totalMastery: totalMastery) *
        chanceMultiplier;
    if (random.nextDouble() >= rate) {
      return null;
    }
    // Skill.rollForRareDrops: `drop.altItem !== undefined &&
    // game.modifiers.allowSignetDrops`.
    final dropped = useAltItem ? (altItemId ?? itemId) : itemId;
    return ItemStack(items.byId(dropped), count: count);
  }
}

/// A thieving NPC unique drop with dynamic chance based on player stealth.
///
/// The drop rate formula is: (100 + stealth) / (10000 * perception)
/// (Melvor: `Thieving.getNPCPickpocket`), where stealth is the player's
/// stealth against the NPC (see `calculateStealth`).
@immutable
class ThievingUniqueDrop extends Droppable {
  const ThievingUniqueDrop({
    required this.itemId,
    required this.perception,
    this.count = 1,
  });

  final MelvorId itemId;

  /// NPC perception value used in the drop rate formula.
  final int perception;

  /// Number of items dropped.
  final int count;

  /// Calculates the drop chance for a given stealth value.
  double dropChance(int stealth) {
    if (perception <= 0) return 0;
    return (100 + stealth) / (10000 * perception);
  }

  @override
  Map<MelvorId, double> get expectedItems {
    // Mid-game estimate: level 50 plus mastery 50's stealth bonus.
    const estimatedStealth = 100;
    return {itemId: count * dropChance(estimatedStealth)};
  }

  @override
  ItemStack? roll(ItemRegistry items, Random random) {
    throw UnimplementedError(
      'ThievingUniqueDrop.roll() requires context. '
      'Use rollWithContext() instead.',
    );
  }

  /// Rolls the drop with the player's current stealth value.
  ItemStack? rollWithContext(
    ItemRegistry items,
    Random random, {
    required int stealth,
  }) {
    final rate = dropChance(stealth);
    if (rate <= 0 || random.nextDouble() >= rate) {
      return null;
    }
    final item = items.byId(itemId);
    return ItemStack(item, count: count);
  }
}

/// A mastery token drop with dynamic chance based on unlocked actions.
///
/// The drop chance formula is: 1 / (18500 / unlockedActions)
/// This means more unlocked actions = higher chance to drop.
/// For example, with 155 actions unlocked: 1/119 chance (~0.84%).
@immutable
class MasteryTokenDrop extends Droppable {
  const MasteryTokenDrop({required this.skill});

  /// The skill this mastery token is for.
  final Skill skill;

  /// Skills that have mastery tokens in the demo/base game (melvorD namespace).
  static const Set<Skill> _demoSkills = {
    Skill.woodcutting,
    Skill.fishing,
    Skill.firemaking,
    Skill.cooking,
    Skill.mining,
    Skill.smithing,
    Skill.farming,
  };

  /// Skills that do NOT have mastery tokens at all.
  static const Set<Skill> _noTokenSkills = {
    Skill.town, // Township
    Skill.altMagic, // Alt. Magic
    Skill.cartography, // Mastery is per hex, not per action.
  };

  /// Returns true if this skill has a mastery token.
  static bool skillHasMasteryToken(Skill skill) {
    return !skill.isCombatSkill &&
        skill != Skill.combat &&
        !_noTokenSkills.contains(skill);
  }

  /// The mastery token item ID for this skill.
  /// Uses melvorD namespace for demo skills, melvorF for full game skills.
  MelvorId get itemId {
    final namespace = skill.expansion != null
        ? skill.id.namespace
        : _demoSkills.contains(skill)
        ? 'melvorD'
        : 'melvorF';
    return MelvorId('$namespace:Mastery_Token_${skill.name}');
  }

  /// The base denominator used in the drop rate formula.
  /// Drop chance = 1 / (baseDenominator / unlockedActions)
  static const int baseDenominator = 18500;

  /// Calculates the drop chance based on number of unlocked actions.
  ///
  /// Formula: unlockedActions / baseDenominator
  /// With 155 actions: 155/18500 ≈ 0.84%
  double dropChance(int unlockedActions) {
    if (unlockedActions <= 0) return 0;
    return unlockedActions / baseDenominator;
  }

  @override
  Map<MelvorId, double> get expectedItems {
    // Use a mid-game estimate of ~50 unlocked actions for expected value
    const estimatedUnlockedActions = 50;
    return {itemId: dropChance(estimatedUnlockedActions)};
  }

  @override
  ItemStack? roll(ItemRegistry items, Random random) {
    // MasteryTokenDrop requires context (unlocked action count).
    // Use rollWithContext() instead.
    throw UnimplementedError(
      'MasteryTokenDrop.roll() requires context. '
      'Use rollWithContext() instead.',
    );
  }

  /// Rolls the drop with the number of unlocked actions.
  ///
  /// [chanceMultiplier] scales the drop chance (offItemChance modifier).
  ///
  /// Returns the mastery token if the roll succeeds, null otherwise.
  ItemStack? rollWithContext(
    ItemRegistry items,
    Random random, {
    required int unlockedActions,
    double chanceMultiplier = 1,
  }) {
    final rate = dropChance(unlockedActions) * chanceMultiplier;
    if (rate <= 0 || random.nextDouble() >= rate) {
      return null;
    }
    final item = items.byId(itemId);
    return ItemStack(item, count: 1);
  }
}

/// A drop table that selects exactly one item from weighted entries.
/// Always drops something (unless entries is empty).
@immutable
class DropTable extends Droppable {
  DropTable(this.entries)
    : assert(entries.isNotEmpty, 'Entries must not be empty');

  /// The weighted entries in this table.
  final List<DropTableEntry> entries;

  /// Returns the total weight of all entries.
  double get _totalWeight => entries.fold(0, (sum, e) => sum + e.weight);

  @override
  Map<MelvorId, double> get expectedItems {
    final result = <MelvorId, double>{};
    final total = _totalWeight;
    for (final entry in entries) {
      final probability = entry.weight / total;
      final value = entry.expectedCount * probability;
      final key = entry.itemID;
      result[key] = (result[key] ?? 0.0) + value;
    }
    return result;
  }

  @override
  ItemStack roll(ItemRegistry items, Random random) {
    final total = _totalWeight;
    var roll = random.nextDouble() * total;

    for (final entry in entries) {
      roll -= entry.weight;
      if (roll <= 0) {
        return entry.roll(items, random);
      }
    }

    // Fallback to last entry (shouldn't happen with valid weights)
    return entries.last.roll(items, random);
  }
}
