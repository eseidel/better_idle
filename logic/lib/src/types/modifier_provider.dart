import 'package:logic/src/action_state.dart';
import 'package:logic/src/agility_state.dart';
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/slayer.dart';
import 'package:logic/src/data/summoning_synergy.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/equipment.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/mastery.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_table.dart';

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
    this.enemyDamageType,
    this.playerHpPercent,
    this.enemyHpPercent,
    this.enemyMagicLevel,
    this.itemCharges = const {},
    this.bankItemCounts = const {},
    this.activePotionRecipes = const {},
    this.activeEffectGroups = const {},
    this.isFightingSlayerTask = false,
    this.isFightingBoss = false,
    this.enemyEquipment,
  });

  /// Empty context - all conditions will fail except those that don't need
  /// any state.
  static const empty = ConditionContext();

  /// The player's current attack type.
  final CombatType? playerAttackType;

  /// The enemy's current attack type.
  final CombatType? enemyAttackType;

  /// The damage the player deals: their weapon's, or null out of a fight.
  final DamageType? playerDamageType;

  /// The damage the monster being fought deals, or null out of a fight.
  /// The player's resistance is to this damage type.
  final DamageType? enemyDamageType;

  /// The player's current HP as a percentage (0-100).
  final int? playerHpPercent;

  /// The enemy's current HP as a percentage (0-100).
  final int? enemyHpPercent;

  /// The Magic level of the monster being fought, or null out of a fight
  /// (Stormsnap's accuracy scales with it).
  final int? enemyMagicLevel;

  /// Map of item ID to current charge count for equipped items.
  final Map<MelvorId, int> itemCharges;

  /// Map of item ID to count in the bank.
  final Map<MelvorId, int> bankItemCounts;

  /// Set of active potion recipe IDs.
  final Set<MelvorId> activePotionRecipes;

  /// Set of active combat effect group IDs on player/enemy.
  /// Keys are like "player:melvorD:PoisonDOT" or "enemy:melvorD:BurnDOT".
  final Set<String> activeEffectGroups;

  /// Whether the player is currently fighting their slayer task monster.
  final bool isFightingSlayerTask;

  /// Whether the monster being fought is a boss.
  final bool isFightingBoss;

  /// The gear stats of the monster being fought, or null out of a fight
  /// (`maxHitBasedOnTargetResistance` reads its resistances).
  final EquipmentStats? enemyEquipment;

  /// A copy with the given fields replaced.
  ConditionContext copyWith({
    Map<MelvorId, int>? itemCharges,
    Set<MelvorId>? activePotionRecipes,
  }) => ConditionContext(
    playerAttackType: playerAttackType,
    enemyAttackType: enemyAttackType,
    playerDamageType: playerDamageType,
    enemyDamageType: enemyDamageType,
    playerHpPercent: playerHpPercent,
    enemyHpPercent: enemyHpPercent,
    enemyMagicLevel: enemyMagicLevel,
    itemCharges: itemCharges ?? this.itemCharges,
    bankItemCounts: bankItemCounts,
    activePotionRecipes: activePotionRecipes ?? this.activePotionRecipes,
    activeEffectGroups: activeEffectGroups,
    isFightingSlayerTask: isFightingSlayerTask,
    isFightingBoss: isFightingBoss,
    enemyEquipment: enemyEquipment,
  );

  /// This context seen from the enemy's side: player and enemy swapped.
  ///
  /// Conditions on a monster's effect applicators name characters relative
  /// to the monster (`Player` is the monster itself), so they are evaluated
  /// against this. State only the player has (item charges, potions, the
  /// bank, slayer tasks) is left out.
  ConditionContext get mirrored => ConditionContext(
    playerAttackType: enemyAttackType,
    enemyAttackType: playerAttackType,
    playerDamageType: enemyDamageType,
    enemyDamageType: playerDamageType,
    playerHpPercent: enemyHpPercent,
    enemyHpPercent: playerHpPercent,
    activeEffectGroups: {
      for (final key in activeEffectGroups)
        if (key.startsWith(_playerPrefix))
          '$_enemyPrefix${key.substring(_playerPrefix.length)}'
        else if (key.startsWith(_enemyPrefix))
          '$_playerPrefix${key.substring(_enemyPrefix.length)}',
    },
  );

  static final _playerPrefix = '${ConditionCharacter.player.name}:';
  static final _enemyPrefix = '${ConditionCharacter.enemy.name}:';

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
    final damageType = c.character == ConditionCharacter.player
        ? playerDamageType
        : enemyDamageType;
    return damageType != null && damageType.id == c.damageType;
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
/// Created fresh for each query context. Sources that don't depend on the
/// query come pre-indexed in [table]; the rest (mastery, the mastery pool,
/// potions, summoning tablets and synergies, the slayer area effect and all
/// conditional modifiers) are resolved on each lookup.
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
    required this.table,
    required this.equipment,
    required this.selectedPotions,
    required this.potionChargesUsed,
    required this.inventory,
    required this.actionStateGetter,
    required this.activeSynergy,
    required this.skillStateGetter,
    required this.agility,
    this.combatTypeSkills,
    this.currentActionId,
    this.realm = Realm.melvor,
    this.damageType = DamageType.normal,
    this.conditionContext = ConditionContext.empty,
    this.slayerAreaEffect,
    this.activePrayers = const [],
    this.unholyPrayerMultiplier = 0,
    this.aura,
    this.combatEffects = EffectContributions.none,
    this.attackStyleModifiers = const ModifierDataSet([]),
    this.actionModifiers = const ModifierDataSet([]),
  });

  final Registries registries;

  /// Shop purchases, pets, astrology and gear (other than summoning tablets),
  /// indexed by modifier name.
  final ModifierTable table;

  /// Equipped gear; only its summoning tablets and conditional modifiers are
  /// read here, the rest is in [table].
  final Equipment equipment;
  final Map<MelvorId, MelvorId> selectedPotions;
  final Map<MelvorId, int> potionChargesUsed;
  final Inventory inventory;
  final ActionState Function(ActionId) actionStateGetter;
  final SummoningSynergy? activeSynergy;

  /// Returns the SkillState for a given skill.
  /// Used to look up mastery pool XP for mastery pool checkpoint bonuses.
  final SkillState Function(Skill) skillStateGetter;

  /// Agility course state - obstacles built provide passive modifiers.
  final AgilityState agility;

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

  /// How strongly unholy prayers in [activePrayers] apply
  /// ([Prayer.modifierMultiplier]).
  final num unholyPrayerMultiplier;

  /// The aura spell in effect during combat, whose modifiers apply while it
  /// is selected.
  final AuraSpell? aura;

  /// What the player's active combat effects add.
  final EffectContributions combatEffects;

  /// The selected attack style's modifiers, in combat (hidden levels,
  /// Rapid's attack interval).
  final ModifierDataSet attackStyleModifiers;

  /// What the current action itself gives while it runs, such as the
  /// refinements of the dig site map being excavated.
  final ModifierDataSet actionModifiers;

  /// The current action being performed, used for mastery bonus lookups.
  /// This is separate from the actionId scope parameter because mastery
  /// lookups need the full ActionId, not just the local MelvorId.
  final ActionId? currentActionId;

  /// The realm the modifiers are asked for, the current action's. Realm-
  /// scoped modifiers apply only in their realm.
  final Realm realm;

  /// The damage the player deals: modifiers scoped to a damage type apply
  /// only for this one, unless asked for another ([damageTypeModifier]).
  final DamageType damageType;

  /// Context for evaluating conditional modifiers (combat state, HP, etc.).
  /// Defaults to empty context where all conditions evaluate to false.
  final ConditionContext conditionContext;

  /// Internal method to get a modifier value by name and scope.
  /// Implements the abstract method from [ModifierAccessors].
  @override
  num getModifier(
    String name, {
    MelvorId? skillId,
    MelvorId? actionId,
    MelvorId? itemId,
    MelvorId? categoryId,
    MelvorId? currencyId,
    Set<MelvorId>? subcategoryIds,
  }) {
    final value = _total(
      name,
      ModifierQuery(
        skillId: skillId,
        actionId: actionId,
        itemId: itemId,
        categoryId: categoryId,
        currencyId: currencyId,
        subcategoryIds:
            subcategoryIds ??
            (skillId != null && actionId != null
                ? registries.subcategoriesOf(ActionId(skillId, actionId))
                : const {}),
        // Entries scoped to an effect group apply while the player has an
        // effect in it (Ice Prison's damage taken while stunned).
        effectGroups: combatEffects.groups,
        realm: realm,
        damageType: damageType,
      ),
    );
    debugOnLookup?.call(name, value);
    return value;
  }

  @override
  num damageTypeModifier(String name, DamageType damageType) {
    final value = _total(
      name,
      ModifierQuery(
        effectGroups: combatEffects.groups,
        realm: realm,
        damageType: damageType,
      ),
    );
    debugOnLookup?.call(name, value);
    return value;
  }

  /// Called with the name and value of every modifier looked up, for tests
  /// and tools that need to know what a piece of game logic reads. Null,
  /// and free, in play.
  static void Function(String name, num value)? debugOnLookup;

  /// Modifier [name] for [currency]: unscoped entries plus those scoped to
  /// it (Melvor's `forEachCurrency`). Entries also scoped to a damage type
  /// count for [damageType] only.
  num currencyModifier(
    String name,
    Currency currency, {
    DamageType damageType = DamageType.normal,
  }) => _total(
    name,
    ModifierQuery(
      currencyId: currency.id,
      effectGroups: combatEffects.groups,
      realm: realm,
      damageType: damageType,
    ),
  );

  /// Modifier [name] totalled over every currency: a cheap guard before
  /// per-currency work that rarely applies.
  num anyCurrencyModifier(String name) => _total(
    name,
    ModifierQuery(
      anyCurrency: true,
      effectGroups: combatEffects.groups,
      realm: realm,
    ),
  );

  /// Modifier [name] as it applies to an effect in [effectGroups]: global
  /// entries plus those scoped to one of the groups (`effectImmunity`,
  /// `effectIgnoreChance`).
  num effectGroupModifier(String name, Set<MelvorId> effectGroups) => _total(
    name,
    ModifierQuery(
      effectGroups: effectGroups,
      realm: realm,
      damageType: damageType,
    ),
  );

  num _total(String name, ModifierQuery scope) {
    final skillId = scope.skillId;
    final actionId = scope.actionId;
    final categoryId = scope.categoryId;

    // Shop, pets, astrology and non-tablet gear.
    var total = table.sum(name, scope);

    num sumOf(ModifierDataSet modifiers) {
      num sum = 0;
      for (final mod in modifiers.modifiers) {
        if (mod.name != name) continue;
        for (final entry in mod.entries) {
          if (scope.matches(entry.scope)) sum += entry.value;
        }
      }
      return sum;
    }

    num sumOfConditional(Iterable<ConditionalModifier> modifiers) {
      num sum = 0;
      for (final condMod in modifiers) {
        if (!conditionContext.evaluate(condMod.condition)) continue;
        sum += sumOf(condMod.modifiers);
      }
      return sum;
    }

    // --- Mastery modifiers ---
    // A query scoped to a specific action of a skill uses that action's own
    // mastery (a built agility obstacle keeps its mastery bonuses while some
    // other action runs). Otherwise fall back to the action being performed.
    final masteryActionId = skillId != null && actionId != null
        ? (_masteryActionFor(skillId, actionId))
        : currentActionId;
    // Accessors scoped only by action (flatMiningNodeHP, thievingStealth, ...)
    // pass no skill; the mastery action's skill owns the bonuses then.
    final masterySkillId = skillId ?? masteryActionId?.skillId;
    if (masterySkillId != null && masteryActionId != null) {
      final mastery = _masteryOf(masteryActionId, masterySkillId);
      for (final bonus in mastery.bonuses) {
        final count = bonus.countAtLevel(mastery.level);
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

    // --- Mastery pool checkpoint bonuses ---
    // These are skill-wide bonuses that activate when the mastery pool
    // reaches certain percentage thresholds (10%, 25%, 50%, 95%).
    if (masterySkillId != null) {
      for (final bonus in _activePoolBonuses(masterySkillId)) {
        total += sumOf(bonus);
      }
    }

    // --- Summoning tablets ---
    // When a synergy is active it replaces individual tablet modifiers.
    // Otherwise only familiars relevant to the skill or combat style count.
    if (activeSynergy == null) {
      final statModifier = EquipmentStatModifier.tryFromName(name);
      for (final tablet in _relevantTablets(skillId)) {
        final item = tablet.item;
        total += sumOf(item.modifiers);
        if (tablet.providesStats && statModifier != null) {
          for (final entry in item.equipmentStats.modifierEntries(
            statModifier,
          )) {
            if (scope.matches(entry.scope)) total += entry.value;
          }
        }
        total += sumOfConditional(item.conditionalModifiers);
      }
    }

    // --- Gear and item synergy conditional modifiers ---
    // Evaluated live: conditions such as HP% change during combat.
    total += sumOfConditional(table.gearConditionalModifiers);

    // --- Summoning synergy modifiers ---
    if (activeSynergy != null) {
      total += sumOf(activeSynergy!.modifiers);
      total += sumOfConditional(activeSynergy!.conditionalModifiers);
    }

    // --- Potion modifiers ---
    // Every active potion applies, whatever the query's skill: Melvor's
    // PotionManager.computeProvidedStats adds them all to the player, and
    // each potion's entries carry their own scopes. So a combat potion,
    // selected for Combat, applies to the fight's unscoped queries.
    for (final potion in _activePotionModifiers) {
      total += sumOf(potion);
    }

    // --- Agility obstacle modifiers ---
    // Obstacles built from the first slot on without a gap are active
    // (Melvor: agility.js forEachActiveObstacle). They stay out of the table
    // because a harmful one is halved by halveAgilityObstacleNegatives,
    // which comes from the obstacle's mastery. Pillars are in the table.
    // Every realm's course gives its active obstacles' modifiers.
    for (final course in agility.courses.values) {
      final activeObstacles = course.activeObstacleCount;
      for (var slot = 0; slot < activeObstacles; slot++) {
        final obstacleId = course.obstacleInSlot(slot)!;
        final obstacle = registries.agility.byId(obstacleId.localId);
        if (obstacle == null) continue;
        for (final mod in obstacle.modifiers.modifiers) {
          if (mod.name != name) continue;
          // Melvor (agility.js, obstacle negative multiplier) halves the
          // entries that hurt the player (`isNegative`), whatever their
          // sign.
          final definition = registries.modifierMetadata.byId(name);
          for (final entry in mod.entries) {
            if (!scope.matches(entry.scope)) continue;
            final value = entry.value;
            final harmful = definition?.isHarmful(value) ?? value < 0;
            total += harmful
                ? _halveIfNegated(value, obstacleId.localId)
                : value;
          }
        }
      }
    }

    // --- Prayer modifiers ---
    for (final prayer in activePrayers) {
      final multiplier = prayer.modifierMultiplier(unholyPrayerMultiplier);
      if (multiplier != 0) total += sumOf(prayer.modifiers) * multiplier;
    }

    // --- Attack style modifiers ---
    total += sumOf(attackStyleModifiers);

    // --- Aura modifiers ---
    final auraSpell = aura;
    if (auraSpell != null) {
      total += sumOf(auraSpell.modifiers);
    }

    // --- Combat effect modifiers ---
    for (final modifier in combatEffects.modifiers) {
      if (modifier.name != name) continue;
      for (final entry in modifier.entries) {
        if (scope.matches(entry.scope)) total += entry.value;
      }
    }

    // --- Modifiers the action gives (dig site map refinements) ---
    total += sumOf(actionModifiers);

    // --- Slayer area effect modifiers ---
    // Applied when fighting in a slayer area with a player-targeting effect.
    if (slayerAreaEffect case final effect?) {
      total += sumOf(effect.modifiers) * effect.magnitude;
    }

    return total;
  }

  // Sources resolved once per provider for the skill or action last asked
  // about, rather than looked up on every query: a completion asks a
  // provider a dozen questions, nearly all about the same action.

  ActionId? _lastMasteryAction;
  ActionId _masteryActionFor(MelvorId skillId, MelvorId actionId) {
    final last = _lastMasteryAction;
    if (last != null && last.skillId == skillId && last.localId == actionId) {
      return last;
    }
    return _lastMasteryAction = ActionId(skillId, actionId);
  }

  ActionId? _masteryKey;
  ({int level, List<MasteryLevelBonus> bonuses})? _mastery;
  ({int level, List<MasteryLevelBonus> bonuses}) _masteryOf(
    ActionId actionId,
    MelvorId skillId,
  ) {
    final cached = _mastery;
    if (cached != null && _masteryKey == actionId) return cached;
    _masteryKey = actionId;
    return _mastery = (
      level: actionStateGetter(actionId).masteryLevel,
      bonuses: registries.masteryBonuses.forSkill(skillId)?.bonuses ?? const [],
    );
  }

  MelvorId? _poolKey;
  List<ModifierDataSet>? _poolBonuses;

  /// The modifiers of [skillId]'s mastery pool checkpoints that are reached.
  /// Each checkpoint is reached by its own realm's pool; its modifiers are
  /// realm-scoped where they should be.
  List<ModifierDataSet> _activePoolBonuses(MelvorId skillId) {
    final cached = _poolBonuses;
    if (cached != null && _poolKey == skillId) return cached;
    final active = <ModifierDataSet>[];
    final poolBonuses = registries.masteryPoolBonuses.forSkill(skillId);
    if (poolBonuses != null) {
      final skill = Skill.fromId(skillId);
      final skillState = skillStateGetter(skill);
      final percents = <Realm, double>{};
      for (final bonus in poolBonuses.bonuses) {
        final percent = percents.putIfAbsent(
          bonus.realm,
          () => skillState.masteryPoolPercent(
            registries,
            skill,
            realm: bonus.realm,
          ),
        );
        if (bonus.isActiveAt(percent)) active.add(bonus.modifiers);
      }
    }
    _poolKey = skillId;
    return _poolBonuses = active;
  }

  bool _tabletsResolved = false;
  MelvorId? _tabletsKey;
  List<({Item item, bool providesStats})> _tablets = const [];

  /// Equipped summoning tablets whose familiar is relevant to the combat
  /// style or, outside combat, to [skillId].
  List<({Item item, bool providesStats})> _relevantTablets(MelvorId? skillId) {
    if (_tabletsResolved && _tabletsKey == skillId) return _tablets;
    final skill = skillId != null ? Skill.fromId(skillId) : null;
    final tablets = <({Item item, bool providesStats})>[];
    for (final slot in const [EquipmentSlot.summon1, EquipmentSlot.summon2]) {
      final item = equipment.gearInSlot(slot);
      if (item == null || !item.isSummonTablet) continue;
      final isRelevant = combatTypeSkills != null
          ? registries.summoning.isFamiliarRelevantToCombat(
              item.id,
              combatTypeSkills!,
            )
          : skill != null &&
                registries.summoning.isFamiliarRelevantToSkill(item.id, skill);
      if (!isRelevant) continue;
      tablets.add((
        item: item,
        providesStats:
            registries.equipmentSlots[slot]?.providesEquipStats ?? true,
      ));
    }
    _tabletsResolved = true;
    _tabletsKey = skillId;
    return _tablets = tablets;
  }

  /// The modifiers of every selected potion that still has charges or
  /// bottles left, resolved once per provider.
  late final List<ModifierDataSet> _activePotionModifiers = [
    for (final MapEntry(key: skillId, value: potionId)
        in selectedPotions.entries)
      if (inventory.countById(potionId) > 0 ||
          (potionChargesUsed[skillId] ?? 0) > 0)
        registries.items.byId(potionId).modifiers,
  ];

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
