import 'package:logic/src/action_state.dart';
import 'package:logic/src/agility_state.dart';
import 'package:logic/src/astrology_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/item_synergies.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/slayer.dart';
import 'package:logic/src/data/summoning_synergy.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/summoning_state.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/equipment.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';

/// Context for scope matching within a single getModifier call.
///
/// Holds the query parameters and provides scope matching methods.
class _ScopeContext {
  _ScopeContext({this.skillId, this.actionId, this.itemId, this.categoryId});

  final MelvorId? skillId;
  final MelvorId? actionId;
  final MelvorId? itemId;
  final MelvorId? categoryId;

  /// Check if a modifier scope matches the query context.
  bool matches(ModifierScope? scope) {
    if (scope == null) return true; // Global modifier

    // Each scope field acts as a filter - if specified, it must match
    if (scope.skillId != null && scope.skillId != skillId) return false;
    if (scope.actionId != null && scope.actionId != actionId) return false;
    if (scope.itemId != null && scope.itemId != itemId) return false;
    if (scope.categoryId != null && scope.categoryId != categoryId) {
      return false;
    }

    return true;
  }

  /// Check scope matches for mastery bonuses, which have special template
  /// behavior.
  bool matchesMastery(ModifierScope? scope, {required bool autoScopeToAction}) {
    if (scope == null) return true;
    if (!autoScopeToAction) return true; // Global modifier, no filtering

    // For autoScopeToAction = true, the actionId in scope is a template
    // placeholder. We only check skillId and categoryId.
    if (scope.skillId != null && scope.skillId != skillId) return false;
    if (scope.categoryId != null && scope.categoryId != categoryId) {
      return false;
    }

    // itemId scope still applies (e.g., for item-specific bonuses)
    if (scope.itemId != null && scope.itemId != itemId) return false;

    return true;
  }
}

/// Context for evaluating conditional modifier conditions.
///
/// This holds the combat/game state needed to evaluate whether a conditional
/// modifier's condition is met. Fields are optional - if a condition requires
/// state that isn't provided, the condition evaluates to false.
class ConditionContext {
  const ConditionContext({
    this.playerAttackType,
    this.enemyAttackType,
    this.playerDamageType,
    this.playerHpPercent,
    this.enemyHpPercent,
    this.itemCharges = const {},
    this.bankItemCounts = const {},
    this.activePotionRecipes = const {},
    this.activeEffectGroups = const {},
    this.isFightingSlayerTask = false,
  });

  /// Empty context - all conditions will fail except those that don't need
  /// any state.
  static const empty = ConditionContext();

  /// The player's current attack type.
  final CombatType? playerAttackType;

  /// The enemy's current attack type.
  final CombatType? enemyAttackType;

  /// The player's current damage type (e.g., "melvorD:Normal").
  final MelvorId? playerDamageType;

  /// The player's current HP as a percentage (0-100).
  final int? playerHpPercent;

  /// The enemy's current HP as a percentage (0-100).
  final int? enemyHpPercent;

  /// Map of item ID to current charge count for equipped items.
  final Map<MelvorId, int> itemCharges;

  /// Map of item ID to count in the bank.
  final Map<MelvorId, int> bankItemCounts;

  /// Set of active potion recipe IDs.
  final Set<MelvorId> activePotionRecipes;

  /// Set of active combat effect group IDs on player/enemy.
  /// Keys are like "Player:melvorD:PoisonDOT" or "Enemy:melvorD:BurnDOT".
  final Set<String> activeEffectGroups;

  /// Whether the player is currently fighting their slayer task monster.
  final bool isFightingSlayerTask;

  /// A copy with the given fields replaced.
  ConditionContext copyWith({
    Map<MelvorId, int>? itemCharges,
    Set<MelvorId>? activePotionRecipes,
  }) => ConditionContext(
    playerAttackType: playerAttackType,
    enemyAttackType: enemyAttackType,
    playerDamageType: playerDamageType,
    playerHpPercent: playerHpPercent,
    enemyHpPercent: enemyHpPercent,
    itemCharges: itemCharges ?? this.itemCharges,
    bankItemCounts: bankItemCounts,
    activePotionRecipes: activePotionRecipes ?? this.activePotionRecipes,
    activeEffectGroups: activeEffectGroups,
    isFightingSlayerTask: isFightingSlayerTask,
  );

  /// Evaluates whether a condition is met given this context.
  bool evaluate(ModifierCondition condition) {
    return switch (condition) {
      final DamageTypeCondition c => _evaluateDamageType(c),
      final CombatTypeCondition c => _evaluateCombatType(c),
      final ItemChargeCondition c => _evaluateItemCharge(c),
      final BankItemCondition c => _evaluateBankItem(c),
      final HitpointsCondition c => _evaluateHitpoints(c),
      final CombatEffectGroupCondition c => _evaluateEffectGroup(c),
      FightingSlayerTaskCondition() => isFightingSlayerTask,
      final PotionUsedCondition c => activePotionRecipes.contains(c.recipeId),
      final EveryCondition c => c.conditions.every(evaluate),
      final SomeCondition c => c.conditions.any(evaluate),
      UnsupportedCondition() => false,
    };
  }

  bool _evaluateDamageType(DamageTypeCondition c) {
    if (c.character == ConditionCharacter.player) {
      return playerDamageType == c.damageType;
    }
    // Enemy damage type not yet tracked
    return false;
  }

  bool _evaluateCombatType(CombatTypeCondition c) {
    final thisType = c.character == ConditionCharacter.player
        ? playerAttackType
        : enemyAttackType;
    final targetType = c.character == ConditionCharacter.player
        ? enemyAttackType
        : playerAttackType;

    if (thisType == null || targetType == null) return false;

    // null in condition means 'any' - matches all types
    final thisMatches =
        c.thisAttackType == null || c.thisAttackType == thisType;
    final targetMatches =
        c.targetAttackType == null || c.targetAttackType == targetType;

    return thisMatches && targetMatches;
  }

  bool _evaluateItemCharge(ItemChargeCondition c) {
    final charges = itemCharges[c.itemId] ?? 0;
    return c.operator.evaluate(charges, c.value);
  }

  bool _evaluateBankItem(BankItemCondition c) {
    final count = bankItemCounts[c.itemId] ?? 0;
    return c.operator.evaluate(count, c.value);
  }

  bool _evaluateHitpoints(HitpointsCondition c) {
    final hp = c.character == ConditionCharacter.player
        ? playerHpPercent
        : enemyHpPercent;
    if (hp == null) return false;
    return c.operator.evaluate(hp, c.value);
  }

  bool _evaluateEffectGroup(CombatEffectGroupCondition c) {
    final key = '${c.character.name}:${c.groupId.toJson()}';
    return activeEffectGroups.contains(key);
  }
}

/// Resolves modifier values on-demand with full context.
///
/// Created fresh for each query context - holds references to sources but
/// resolves values lazily when accessed via typed methods.
///
/// Usage:
/// ```dart
/// final provider = state.createActionModifierProvider(action);
/// final bonus = provider.randomProductChance(
///   skillId: woodcuttingId,
///   itemId: birdNestId,
/// );
/// ```
class ModifierProvider with ModifierAccessors {
  ModifierProvider({
    required this.registries,
    required this.equipment,
    required this.selectedPotions,
    required this.potionChargesUsed,
    required this.inventory,
    required this.summoning,
    required this.shopPurchases,
    required this.actionStateGetter,
    required this.activeSynergy,
    required this.skillStateGetter,
    required this.agility,
    required this.astrology,
    this.unlockedPetIds = const {},
    this.combatTypeSkills,
    this.currentActionId,
    this.conditionContext = ConditionContext.empty,
    this.slayerAreaEffect,
    this.activePrayers = const [],
    this.aura,
  });

  final Registries registries;
  final Equipment equipment;
  final Map<MelvorId, MelvorId> selectedPotions;
  final Map<MelvorId, int> potionChargesUsed;
  final Inventory inventory;
  final SummoningState summoning;
  final ShopState shopPurchases;
  final ActionState Function(ActionId) actionStateGetter;
  final SummoningSynergy? activeSynergy;

  /// Agility course state - obstacles built provide passive modifiers.
  final AgilityState agility;

  /// Astrology state - purchased constellation modifiers.
  final AstrologyState astrology;

  /// Returns the SkillState for a given skill.
  /// Used to look up mastery pool XP for mastery pool checkpoint bonuses.
  final SkillState Function(Skill) skillStateGetter;

  /// IDs of unlocked pets whose modifiers should be included.
  final Set<MelvorId> unlockedPetIds;

  /// For combat: the set of combat skills being used (attack, strength, etc.)
  /// Used to filter summoning familiar relevance.
  final Set<Skill>? combatTypeSkills;

  /// Slayer area effect applied during combat in a slayer area.
  /// The effect magnitude is already reduced by flatSlayerAreaEffectNegation.
  final SlayerAreaEffect? slayerAreaEffect;

  /// Prayers the player has on. Their modifiers apply to the player in and
  /// out of combat but not to skilling: Melvor adds them to the combat
  /// player's own modifier table.
  final List<Prayer> activePrayers;

  /// The aura spell in effect during combat, whose modifiers apply while it
  /// is selected.
  final AuraSpell? aura;

  /// The current action being performed, used for mastery bonus lookups.
  /// This is separate from the actionId scope parameter because mastery
  /// lookups need the full ActionId, not just the local MelvorId.
  final ActionId? currentActionId;

  /// Context for evaluating conditional modifiers (combat state, HP, etc.).
  /// Defaults to empty context where all conditions evaluate to false.
  final ConditionContext conditionContext;

  /// Item synergies completed by the equipped gear.
  ///
  /// Resolved once per provider; a provider is built per query context, so it
  /// always reflects the equipment at that moment.
  late final List<ItemSynergy> activeItemSynergies = registries.itemSynergies
      .activeFor(equipment);

  /// Internal method to get a modifier value by name and scope.
  /// Walks all modifier sources and sums matching entries.
  /// Implements the abstract method from [ModifierAccessors].
  @override
  num getModifier(
    String name, {
    MelvorId? skillId,
    MelvorId? actionId,
    MelvorId? itemId,
    MelvorId? categoryId,
  }) {
    final scope = _ScopeContext(
      skillId: skillId,
      actionId: actionId,
      itemId: itemId,
      categoryId: categoryId,
    );
    num total = 0;

    // --- Shop modifiers ---
    for (final entry in shopPurchases.purchaseCounts.entries) {
      if (entry.value <= 0) continue;
      final purchase = registries.shop.byId(entry.key);
      if (purchase == null) continue;

      for (final mod in purchase.contains.modifiers.modifiers) {
        if (mod.name != name) continue;
        for (final modEntry in mod.entries) {
          if (scope.matches(modEntry.scope)) {
            total += modEntry.value;
          }
        }
      }
    }

    // --- Mastery modifiers ---
    // A query scoped to a specific action of a skill uses that action's own
    // mastery (a built agility obstacle keeps its mastery bonuses while some
    // other action runs). Otherwise fall back to the action being performed.
    final masteryActionId = skillId != null && actionId != null
        ? ActionId(skillId, actionId)
        : currentActionId;
    // Accessors scoped only by action (flatMiningNodeHP, thievingStealth, ...)
    // pass no skill; the mastery action's skill owns the bonuses then.
    final masterySkillId = skillId ?? masteryActionId?.skillId;
    if (masterySkillId != null && masteryActionId != null) {
      final masteryLevel = actionStateGetter(masteryActionId).masteryLevel;
      final skillBonuses = registries.masteryBonuses.forSkill(masterySkillId);
      if (skillBonuses != null) {
        for (final bonus in skillBonuses.bonuses) {
          final count = bonus.countAtLevel(masteryLevel);
          if (count == 0) continue;
          if (!bonus.matchesCategory(categoryId)) continue;

          for (final mod in bonus.modifiers.modifiers) {
            if (mod.name != name) continue;
            for (final entry in mod.entries) {
              if (scope.matchesMastery(
                entry.scope,
                autoScopeToAction: bonus.autoScopeToAction,
              )) {
                total += entry.value * count;
              }
            }
          }
        }
      }
    }

    // --- Mastery pool checkpoint bonuses ---
    // These are skill-wide bonuses that activate when the mastery pool
    // reaches certain percentage thresholds (10%, 25%, 50%, 95%).
    if (masterySkillId != null) {
      final skill = Skill.fromId(masterySkillId);
      final poolBonuses = registries.masteryPoolBonuses.forSkill(
        masterySkillId,
      );
      if (poolBonuses != null) {
        final skillState = skillStateGetter(skill);
        final poolPercent = skillState.masteryPoolPercent(registries, skill);

        for (final bonus in poolBonuses.bonuses) {
          if (!bonus.isActiveAt(poolPercent)) continue;

          for (final mod in bonus.modifiers.modifiers) {
            if (mod.name != name) continue;
            for (final entry in mod.entries) {
              if (scope.matches(entry.scope)) {
                total += entry.value;
              }
            }
          }
        }
      }
    }

    // --- Equipment modifiers ---
    final skill = skillId != null ? Skill.fromId(skillId) : null;
    for (final entry in equipment.gearSlots.entries) {
      final slot = entry.key;
      final item = entry.value;

      // Summoning tablets: when a synergy is active it replaces individual
      // tablet modifiers. Otherwise only include relevant familiars.
      if (slot.isSummonSlot && item.isSummonTablet) {
        if (activeSynergy != null) continue;
        final isRelevant = combatTypeSkills != null
            ? registries.summoning.isFamiliarRelevantToCombat(
                item.id,
                combatTypeSkills!,
              )
            : skill != null &&
                  registries.summoning.isFamiliarRelevantToSkill(
                    item.id,
                    skill,
                  );
        if (!isRelevant) continue;
      }

      for (final mod in item.modifiers.modifiers) {
        if (mod.name != name) continue;
        for (final modEntry in mod.entries) {
          if (scope.matches(modEntry.scope)) {
            total += modEntry.value;
          }
        }
      }

      // Equipment stats (attackSpeed, meleeStrengthBonus, etc.)
      // These are converted to modifier names for uniform access.
      // Skip for slots that don't provide equipment stats (e.g., Passive slot).
      final slotDef = registries.equipmentSlots[slot];
      final providesStats = slotDef?.providesEquipStats ?? true;
      if (providesStats) {
        final statModifier = EquipmentStatModifier.tryFromName(name);
        if (statModifier != null) {
          final statValue = item.equipmentStats.getAsModifier(statModifier);
          if (statValue != null) {
            total += statValue;
          }
        }
      }

      // Conditional modifiers - only apply if condition is met
      for (final condMod in item.conditionalModifiers) {
        if (!conditionContext.evaluate(condMod.condition)) continue;

        for (final mod in condMod.modifiers.modifiers) {
          if (mod.name != name) continue;
          for (final modEntry in mod.entries) {
            if (scope.matches(modEntry.scope)) {
              total += modEntry.value;
            }
          }
        }
      }
    }

    // --- Item synergy modifiers ---
    // Gear sets that grant a bonus when worn together.
    for (final synergy in activeItemSynergies) {
      total += _sumModifiers(synergy.modifiers, name, scope);
      for (final condMod in synergy.conditionalModifiers) {
        if (conditionContext.evaluate(condMod.condition)) {
          total += _sumModifiers(condMod.modifiers, name, scope);
        }
      }
      final statModifier = EquipmentStatModifier.tryFromName(name);
      if (statModifier != null) {
        total += synergy.equipmentStats.getAsModifier(statModifier) ?? 0;
      }
    }

    // --- Summoning synergy modifiers ---
    if (activeSynergy != null) {
      for (final mod in activeSynergy!.modifiers.modifiers) {
        if (mod.name != name) continue;
        for (final modEntry in mod.entries) {
          if (scope.matches(modEntry.scope)) {
            total += modEntry.value;
          }
        }
      }

      // Synergy conditional modifiers
      for (final condMod in activeSynergy!.conditionalModifiers) {
        if (!conditionContext.evaluate(condMod.condition)) continue;

        for (final mod in condMod.modifiers.modifiers) {
          if (mod.name != name) continue;
          for (final modEntry in mod.entries) {
            if (scope.matches(modEntry.scope)) {
              total += modEntry.value;
            }
          }
        }
      }
    }

    // --- Potion modifiers ---
    if (skillId != null) {
      final potionId = selectedPotions[skillId];
      if (potionId != null) {
        final inventoryCount = inventory.countById(potionId);
        final chargesUsed = potionChargesUsed[skillId] ?? 0;
        if (inventoryCount > 0 || chargesUsed > 0) {
          final potion = registries.items.byId(potionId);
          for (final mod in potion.modifiers.modifiers) {
            if (mod.name != name) continue;
            for (final modEntry in mod.entries) {
              if (scope.matches(modEntry.scope)) {
                total += modEntry.value;
              }
            }
          }
        }
      }
    }

    // --- Agility obstacle modifiers ---
    // Built obstacles provide passive modifiers while in the course.
    // Negative values are halved if halveAgilityObstacleNegatives applies.
    for (final slotState in agility.slots.values) {
      final obstacleId = slotState.obstacleId;
      if (obstacleId == null) continue;

      final obstacle = registries.agility.byId(obstacleId.localId);
      if (obstacle == null) continue;

      for (final mod in obstacle.modifiers.modifiers) {
        if (mod.name != name) continue;
        for (final modEntry in mod.entries) {
          if (scope.matches(modEntry.scope)) {
            var value = modEntry.value;
            if (value < 0) {
              value = _halveIfNegated(value, obstacleId.localId);
            }
            total += value;
          }
        }
      }
    }

    // --- Astrology modifiers ---
    // Purchased constellation modifiers provide skill-specific bonuses.
    for (final entry in astrology.constellationStates.entries) {
      final constellationId = entry.key;
      final modState = entry.value;

      final constellation = registries.astrology.byId(constellationId);
      if (constellation == null) continue;

      for (final mod in modState.activeModifiers(constellation)) {
        if (mod.name != name) continue;
        for (final entry in mod.entries) {
          if (scope.matches(entry.scope)) {
            total += entry.value;
          }
        }
      }
    }

    // --- Pet modifiers ---
    // Unlocked pets provide passive modifiers.
    for (final petId in unlockedPetIds) {
      final pet = registries.pets.byId(petId);
      for (final mod in pet.modifiers.modifiers) {
        if (mod.name != name) continue;
        for (final modEntry in mod.entries) {
          if (scope.matches(modEntry.scope)) {
            total += modEntry.value;
          }
        }
      }
    }

    // --- Prayer modifiers ---
    for (final prayer in activePrayers) {
      total += _sumModifiers(prayer.modifiers, name, scope);
    }

    // --- Aura modifiers ---
    final auraSpell = aura;
    if (auraSpell != null) {
      total += _sumModifiers(auraSpell.modifiers, name, scope);
    }

    // --- Slayer area effect modifiers ---
    // Applied when fighting in a slayer area with a player-targeting effect.
    if (slayerAreaEffect != null) {
      final sign = slayerAreaEffect!.modifiers[name];
      if (sign != null) {
        total += sign * slayerAreaEffect!.magnitude;
      }
    }

    return total;
  }

  /// Sums the entries of [name] in [modifiers] that match [scope].
  num _sumModifiers(
    ModifierDataSet modifiers,
    String name,
    _ScopeContext scope,
  ) {
    num total = 0;
    for (final mod in modifiers.modifiers) {
      if (mod.name != name) continue;
      for (final entry in mod.entries) {
        if (scope.matches(entry.scope)) total += entry.value;
      }
    }
    return total;
  }

  /// Halves a negative modifier value if halveAgilityObstacleNegatives is
  /// active for the given obstacle. Uses a separate getModifier call; since
  /// halveAgilityObstacleNegatives is never negative, the recursive call
  /// cannot re-enter this path.
  num _halveIfNegated(num value, MelvorId obstacleLocalId) {
    final halve = getModifier(
      'halveAgilityObstacleNegatives',
      skillId: Skill.agility.id,
      actionId: obstacleLocalId,
    );
    if (halve > 0) return value / 2;
    return value;
  }
}
