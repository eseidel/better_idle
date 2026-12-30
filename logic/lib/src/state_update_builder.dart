import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/batching/sampler.dart';
import 'package:logic/src/modifier_rewards.dart';

/// Percent chance that a stack of loot from [monster] doubles: the
/// `globalItemDoublingChance` that skills also get, plus
/// `combatLootDoublingChance`, plus `doubleItemsChanceAgainstDamageType` for
/// the monster's damage type (Melvor: `CombatManager.getLootDoublingChance`).
num combatLootDoublingPercent(
  ModifierAccessors modifiers,
  CombatAction monster,
) =>
    modifiers.globalItemDoublingChance +
    modifiers.combatLootDoublingChance +
    modifiers.damageTypeModifier(
      'doubleItemsChanceAgainstDamageType',
      monster.damageType,
    );

/// The percentage XP modifier for [skill]: `skillXP` scoped to it, plus
/// `nonCombatSkillXP` outside combat skills (Melvor: `Skill.getXPModifier`).
/// A spell is scoped to Magic and adds `altMagicSkillXP` and
/// `nonCombatSkillXP`, since it is never cast in combat
/// (`AltMagic.getXPModifier`).
num skillXpModifierPercent(ModifierAccessors modifiers, Skill skill) {
  var percent = modifiers.skillXP(skillId: skill.leveledSkill.id);
  if (!skill.isCombatSkill) percent += modifiers.nonCombatSkillXP;
  if (skill == Skill.altMagic) percent += modifiers.altMagicSkillXP;
  return percent;
}

/// [baseXp] of [skill] after its XP modifiers ([skillXpModifierPercent]),
/// kept fractional (Melvor: `Skill.modifyXP`).
double modifiedSkillXp(
  Skill skill,
  double baseXp,
  ModifierAccessors modifiers,
) => baseXp * (1 + skillXpModifierPercent(modifiers, skill) / 100);

/// The percentage abyssal XP modifier for [skill]: `abyssalSkillXP` scoped
/// to it, plus `abyssalCombatSkillXP` for combat skills, Magic's spells
/// included (Melvor: `Skill.getAbyssalXPModifier`; `AltMagic.isCombat` is
/// true).
num abyssalXpModifierPercent(ModifierAccessors modifiers, Skill skill) {
  var percent = modifiers.abyssalSkillXP(skillId: skill.leveledSkill.id);
  if (skill.leveledSkill.isCombatSkill) {
    percent += modifiers.abyssalCombatSkillXP;
  }
  return percent;
}

/// [baseAbyssalXp] of [skill] after its abyssal XP modifiers
/// ([abyssalXpModifierPercent]), kept fractional (Melvor:
/// `Skill.addAbyssalXP`, `Skill.modifyAbyssalXP`).
double modifiedAbyssalXp(
  Skill skill,
  double baseAbyssalXp,
  ModifierAccessors modifiers,
) {
  if (baseAbyssalXp <= 0) return 0;
  final percent = abyssalXpModifierPercent(modifiers, skill);
  return baseAbyssalXp * (1 + percent / 100);
}

class StateUpdateBuilder {
  StateUpdateBuilder(this._state, {this.batchCompletions = false});

  /// Whether the tick loop may resolve a stretch of identical completions in
  /// one step (logic/doc/batching.md). Stepping is the reference behavior.
  final bool batchCompletions;

  /// The rock whose HP regen a batch of mining completions already applied
  /// for the ticks it used, so the tick loop must not heal it again (see
  /// [takeRockRegenApplied]).
  ActionId? rockRegenApplied;

  /// Whether a batch already applied [rock]'s HP regen this iteration;
  /// clears the record.
  bool takeRockRegenApplied(ActionId rock) {
    final applied = rockRegenApplied == rock;
    rockRegenApplied = null;
    return applied;
  }

  GlobalState _state;
  final ChangesTally _changes = ChangesTally();
  ActionStopReason _stopReason = ActionStopReason.stillRunning;
  Tick _ticksElapsed = 0;
  Tick? _stoppedAtTick;
  DeathPenaltyResult? _lastDeathPenalty;

  /// Statistics recorded during this batch, folded into the state once in
  /// [build] so the tick loop never copies the statistics maps.
  final StatisticsTally _stats = StatisticsTally();

  /// Cached total mastery levels per skill and realm, lazily populated and
  /// incrementally updated when mastery XP changes.
  final Map<(Skill, Realm), int> _totalMasteryLevelCache = {};

  /// Cached unlocked action counts per skill and realm, lazily populated and
  /// invalidated when a skill or abyssal level changes.
  final Map<(Skill, Realm), int> _unlockedActionsCache = {};

  // Collections this builder copied out of the state during the current run.
  // The state holds them, and nothing outside the builder has seen them, so
  // the builder updates them in place instead of copying a whole map (and
  // the GlobalState) on every completion. build() hands them over; anything
  // that replaces one in the state (startAction, a GlobalState method) just
  // means the next update copies again.
  Map<ActionId, ActionState>? _ownedActionStates;
  Map<Skill, SkillState>? _ownedSkillStates;
  Map<Currency, int>? _ownedCurrencies;
  InventoryEditor? _inventoryEditor;

  Map<ActionId, ActionState> get _actionStates {
    final current = _state.actionStates;
    if (identical(current, _ownedActionStates)) return current;
    final owned = _ownedActionStates = Map.of(current);
    _state = _state.copyWith(actionStates: owned);
    return owned;
  }

  Map<Skill, SkillState> get _skillStates {
    final current = _state.skillStates;
    if (identical(current, _ownedSkillStates)) return current;
    final owned = _ownedSkillStates = Map.of(current);
    _state = _state.copyWith(skillStates: owned);
    return owned;
  }

  InventoryEditor get _inventory {
    final editor = _inventoryEditor;
    if (editor != null && identical(_state.inventory, editor.inventory)) {
      return editor;
    }
    final owned = _inventoryEditor = InventoryEditor(_state.inventory);
    _state = _state.copyWith(inventory: owned.inventory);
    return owned;
  }

  Map<Currency, int> get _currencies {
    final current = _state.currencies;
    if (identical(current, _ownedCurrencies)) return current;
    final owned = _ownedCurrencies = Map.of(current);
    _state = _state.copyWith(currencies: owned);
    return owned;
  }

  /// Pre-computed index: skill ID → tasks with skillXP goals for that skill.
  /// Lazily built on first use from the township registry.
  Map<MelvorId, List<TownshipTask>>? _tasksBySkillXpGoal;

  /// Returns the cached total mastery level for a skill.
  /// Delegates to [GlobalState.totalMasteryLevelForSkill] on first access,
  /// then caches and incrementally updates via [addActionMasteryXp].
  int totalMasteryLevelForSkill(Skill skill, {Realm realm = Realm.melvor}) {
    final cached = _totalMasteryLevelCache.putIfAbsent((skill, realm), () {
      return _state.totalMasteryLevelForSkill(skill, realm: realm);
    });
    assert(() {
      final actual = _state.totalMasteryLevelForSkill(skill, realm: realm);
      if (cached != actual) {
        throw StateError(
          'Stale totalMasteryLevel cache for $skill: '
          'cached=$cached, actual=$actual',
        );
      }
      return true;
    }());
    return cached;
  }

  /// The total mastery [drop]'s chance scales with: every skill's, in every
  /// realm (Skill.getRareDropChance reads completion.masteryProgress). 0 for
  /// drops that don't scale with it, to skip the sum.
  int totalMasteryFor(RareDrop drop) {
    if (drop.chance is! MasteryScalingChance) return 0;
    var total = 0;
    for (final skill in Skill.values) {
      for (final realm in Realm.values) {
        total += totalMasteryLevelForSkill(skill, realm: realm);
      }
    }
    return total;
  }

  /// Returns the cached unlocked action count for a skill.
  /// Delegates to [GlobalState.unlockedActionsCount] on first access,
  /// then caches and invalidates via [addSkillXp] on level-ups.
  int unlockedActionsCount(Skill skill, {Realm realm = Realm.melvor}) {
    final cached = _unlockedActionsCache.putIfAbsent((skill, realm), () {
      return _state.unlockedActionsCount(skill, realm: realm);
    });
    assert(() {
      final actual = _state.unlockedActionsCount(skill, realm: realm);
      if (cached != actual) {
        throw StateError(
          'Stale unlockedActionsCount cache for $skill: '
          'cached=$cached, actual=$actual',
        );
      }
      return true;
    }());
    return cached;
  }

  Registries get registries => _state.registries;

  /// Lifetime statistics recorded during this batch. [state]'s
  /// `statistics` does not include them until [build].
  StatisticsTally get stats => _stats;

  /// The state so far. During a run this is a live view: the builder keeps
  /// updating some of its collections in place, so read from it but keep
  /// [build]'s result, not this, when a snapshot is needed.
  GlobalState get state => _state;

  /// Returns the active activity as a [CombatActivity].
  /// Throws [StateError] if the active activity is not a [CombatActivity].
  CombatActivity get combatActivity {
    final activity = _state.activeActivity;
    if (activity is! CombatActivity) {
      throw StateError(
        'Expected CombatActivity but got ${activity.runtimeType}',
      );
    }
    return activity;
  }

  ActionStopReason get stopReason => _stopReason;
  Tick? get stoppedAtTick => _stoppedAtTick;
  Tick get ticksElapsed => _ticksElapsed;
  DeathPenaltyResult? get lastDeathPenalty => _lastDeathPenalty;

  void addElapsedTicks(Tick ticks) {
    _ticksElapsed += ticks;
  }

  /// Moves [GlobalState.updatedAt] forward by [ticks] of simulated time.
  ///
  /// The tick loop calls this once per run with the time it covered, so the
  /// state's clock is simulation time rather than the wall clock.
  void advanceClock(Tick ticks) {
    _elapsedAtClock = _ticksElapsed;
    if (ticks <= 0) return;
    _state = _state.copyWith(
      updatedAt: _state.updatedAt.add(durationFromTicks(ticks)),
    );
  }

  /// [_ticksElapsed] when [advanceClock] last ran: the clock already
  /// covers those ticks.
  Tick _elapsedAtClock = 0;

  /// Stops the action for [reason], logging why in the activity log.
  void stopAction(ActionStopReason reason) {
    _stopReason = reason;
    _stoppedAtTick = _ticksElapsed;
    // Banked here rather than by clearAction, to record what was gained.
    if (reason != ActionStopReason.playerDied &&
        _state.activeActivity is CombatActivity) {
      collectAllLoot();
    }
    final label = _state.activityLabel;
    // Dying is not running away (CombatManager.stop(false)).
    _state = _state.clearAction(fled: reason != ActionStopReason.playerDied);
    if (label != null) {
      _log('Stopped $label: ${stopReasonLabel(reason)}');
    }
  }

  /// Logs [message] at the simulated time the run has reached, which is not
  /// yet on the clock.
  void _log(String message) => _state = _state.logActivity(
    message,
    at: _state.updatedAt.add(
      durationFromTicks(_ticksElapsed - _elapsedAtClock),
    ),
  );

  void setActionProgress(Action action, {required int remainingTicks}) {
    _state = _state.updateActiveActivity(
      action.id,
      remainingTicks: remainingTicks,
    );
  }

  /// Moves a dungeon or stronghold run on to the monster [context] points at.
  ///
  /// Replaces the sequence context (which carries the run's monster list,
  /// re-rolled when a new run starts) and resets the attack progress ticks.
  void advanceSequence(
    SequenceCombatContext context, {
    required int remainingTicks,
  }) {
    final currentActivity = _state.activeActivity;
    assert(
      currentActivity is CombatActivity &&
          currentActivity.context is SequenceCombatContext,
      'advanceSequence should only be called during dungeon/stronghold combat',
    );

    final combatActivity = currentActivity! as CombatActivity;
    _state = _state.copyWith(
      activeActivity: combatActivity.copyWith(
        context: context,
        progressTicks: 0,
        totalTicks: remainingTicks,
      ),
    );
  }

  int currentMasteryLevel(Action action) {
    return _state.actionState(action.id).masteryLevel;
  }

  void restartCurrentAction(Action action, {required Random random}) {
    final activity = _state.activeActivity;
    if (activity != null && action is SkillAction) {
      // For multi-tree woodcutting, roll both durations and use max
      if (activity is SkillActivity && activity.secondaryActionId != null) {
        final secondaryActionId = ActionId(
          activity.skill.id,
          activity.secondaryActionId!,
        );
        final secondaryAction = registries.actionById(secondaryActionId);
        if (secondaryAction is SkillAction) {
          final primaryTicks = _state.rollDurationWithModifiers(
            action,
            random,
            registries.shop,
          );
          final secondaryTicks = _state.rollDurationWithModifiers(
            secondaryAction,
            random,
            registries.shop,
          );
          final newTotalTicks = max(primaryTicks, secondaryTicks);
          _state = _state.copyWith(
            activeActivity: activity.restarted(newTotalTicks: newTotalTicks),
          );
          return;
        }
      }

      // Use the activity's restarted method to preserve internal state
      // (e.g., CookingActivity preserves passive area progress)
      final newTotalTicks = _state.rollDurationWithModifiers(
        action,
        random,
        registries.shop,
      );
      _state = _state.copyWith(
        activeActivity: activity.restarted(newTotalTicks: newTotalTicks),
      );
      return;
    }

    // For combat or when there's no activity, restart via startAction.
    _state = _state.startAction(action, random: random);
  }

  /// Adds inventory if there's space. Returns true if successful.
  /// If inventory is full and the item is new, the item is dropped and
  /// tracked in dropped items.
  bool addInventory(ItemStack stack) {
    // Check if inventory is full and this is a new item type
    final isNewItemType = _state.inventory.countOfItem(stack.item) == 0;
    if (_state.isInventoryFull && isNewItemType) {
      // Can't add new item type when inventory is full - drop it
      _changes.dropping(stack);
      return false;
    }

    // Add the item to inventory (either new slot available or stacking)
    _inventory.add(stack);
    _changes.adding(stack);
    return true;
  }

  /// [addInventory] for an item [skill] produced: when it fits, it also
  /// counts towards [skill]'s items gained. Returns whether it fit.
  bool addSkillProduct(Skill skill, ItemStack stack) {
    final added = addInventory(stack);
    if (added) stats.addSkill(skill, SkillStat.itemsGained, stack.count);
    return added;
  }

  /// Equips freshly made food straight into a food slot, so it never takes a
  /// bank slot (`Player.autoEquipFood`). The slot is the one already holding
  /// that food, else the first empty one. Returns false, changing nothing,
  /// when there is none.
  bool autoEquipFood(ItemStack stack) {
    final equipment = _state.equipment;
    if (!equipment.canEquipFood(stack.item)) return false;
    // Passing through the inventory counts the food as found.
    _inventory
      ..add(stack)
      ..remove(stack);
    _state = _state.copyWith(equipment: equipment.equipFood(stack));
    _changes.adding(stack);
    return true;
  }

  /// Adds [stack] even when the bank is full, as Melvor does for rewards
  /// that ignore bank space (`Bank.addItem` with ignoreSpace).
  void addInventoryIgnoringSpace(ItemStack stack) {
    _inventory.add(stack);
    _changes.adding(stack);
  }

  void removeInventory(ItemStack stack) {
    _inventory.remove(stack);
    _changes.removing(stack);
  }

  /// Tries to add an item directly to inventory (for auto-looting).
  /// Returns true if successful, false if inventory can't hold it.
  /// Unlike [addInventory], does NOT track the item as dropped on failure.
  bool tryAddToInventory(ItemStack stack) {
    final canAdd = _state.inventory.canAdd(
      stack.item,
      capacity: _state.inventoryCapacity,
    );
    if (!canAdd) return false;
    _inventory.add(stack);
    _changes.adding(stack);
    return true;
  }

  /// Adds an item to the loot container.
  /// Items lost due to overflow are tracked in Changes.
  void addToLoot(ItemStack stack, {required bool merge}) {
    final (newLoot, lostItems) = _state.loot.addItem(stack, merge: merge);
    _state = _state.copyWith(loot: newLoot);

    // Track any lost items due to overflow
    lostItems.forEach(_changes.losingFromLoot);
  }

  /// Collects all loot to inventory.
  /// Items that don't fit stay in loot (don't disturb stacks).
  void collectAllLoot() {
    final stacks = _state.loot.allStacks;
    final remainingStacks = <ItemStack>[];

    for (final stack in stacks) {
      final canAdd = _state.inventory.canAdd(
        stack.item,
        capacity: _state.inventoryCapacity,
      );

      if (canAdd) {
        // Add to inventory
        _inventory.add(stack);
        _changes.adding(stack);
      } else {
        // Can't fit - keep in loot
        remainingStacks.add(stack);
      }
    }

    // Update loot with remaining items
    _state = _state.copyWith(loot: LootState(stacks: remainingStacks));
  }

  void addSkillXp(Skill skill, num amount) {
    final old = _state.skillState(skill);
    final updated = _state.skillStateAddingXp(skill, amount);
    if (updated == null) return;
    _skillStates[skill.leveledSkill] = updated;
    // Record what was actually earned: locked or capped skills earn less.
    // XP is fractional; the change log and task progress count whole XP, as
    // the floors' difference so the fractions carry into the next grant.
    final earned = updated.xp.floor() - old.xp.floor();
    if (earned != 0) _changes.addingSkillXp(skill, earned);

    final oldLevel = old.skillLevel;
    final newLevel = updated.skillLevel;

    // Track level changes
    if (newLevel > oldLevel) {
      _changes.addingSkillLevel(skill, oldLevel, newLevel);
      // Invalidate unlocked actions cache since new level may unlock actions.
      _forgetUnlockedActions(skill);
      _state
          .relicsUnlockedByLevelUp(
            skill,
            oldLevel: oldLevel,
            newLevel: newLevel,
          )
          .forEach(_findRelic);
    }

    // Track task progress for skillXP goals
    if (earned != 0) _updateTaskProgressForSkillXP(skill, earned);
  }

  /// Adds [baseXp] to [skill] after its XP modifiers
  /// ([skillXpModifierPercent]), kept fractional (Melvor: `Skill.addXP`,
  /// `Skill.modifyXP`). For XP that comes as a fractional amount, like
  /// combat XP per damage.
  void addModifiedSkillXp(
    Skill skill,
    double baseXp,
    ModifierAccessors modifiers,
  ) {
    if (baseXp <= 0) return;
    final xp = modifiedSkillXp(skill, baseXp, modifiers);
    if (xp > 0) addSkillXp(skill, xp);
  }

  /// Adds [baseAbyssalXp] to [skill]'s abyssal XP after its abyssal XP
  /// modifiers ([abyssalXpModifierPercent]), kept fractional (Melvor:
  /// `Skill.addAbyssalXP`, `Skill.modifyAbyssalXP`).
  void addModifiedSkillAbyssalXp(
    Skill skill,
    double baseAbyssalXp,
    ModifierAccessors modifiers,
  ) {
    final xp = modifiedAbyssalXp(skill, baseAbyssalXp, modifiers);
    if (xp > 0) addSkillAbyssalXp(skill, xp);
  }

  /// Updates task progress for all uncompleted tasks with skillXP goals.
  void _updateTaskProgressForSkillXP(Skill skill, int amount) {
    // Build task index lazily on first use.
    final index = _tasksBySkillXpGoal ??= _buildTasksBySkillXpGoal();
    final tasks = index[skill.id];
    if (tasks == null) return;

    final completedTasks = _state.township.completedMainTasks;

    for (final task in tasks) {
      if (completedTasks.contains(task.id)) continue;
      _state = _state.copyWith(
        township: _state.township.updateTaskProgress(
          task.id,
          TaskGoalType.skillXP,
          skill.id,
          amount,
        ),
      );
    }
  }

  Map<MelvorId, List<TownshipTask>> _buildTasksBySkillXpGoal() {
    final map = <MelvorId, List<TownshipTask>>{};
    for (final task in _state.township.registry.tasks) {
      for (final goal in task.goals) {
        if (goal.type == TaskGoalType.skillXP) {
          (map[goal.id] ??= []).add(task);
        }
      }
    }
    return map;
  }

  /// Records a player kill of [monsterId]: lifetime statistics, Township task
  /// progress and the welcome back dialog.
  void trackMonsterKill(MelvorId monsterId) {
    // Lifetime kill count (monster log, statistics).
    _stats.recordMonsterKill(monsterId);

    // Track for welcome back dialog
    _changes.recordingMonsterKill(monsterId);

    // Track for township task progress: unclaimed main tasks and assigned
    // casual tasks.
    final township = _state.township;
    final killing = township.registry.tasksKilling(monsterId);
    final tasks = [
      for (final task in killing.main)
        if (!township.completedMainTasks.contains(task.id)) task,
      for (final id in township.activeCasualTasks) ?killing.casual[id],
    ];
    for (final task in tasks) {
      for (final goal in task.goals) {
        if (goal.id != monsterId) continue;
        final counts = switch (goal.type) {
          TaskGoalType.monsters => true,
          TaskGoalType.monsterWithItems => goal.itemIds.every(
            _state.equipment.hasItemEquipped,
          ),
          TaskGoalType.items ||
          TaskGoalType.skillXP ||
          TaskGoalType.pointsDiscovered ||
          TaskGoalType.mapRefinements => false,
        };
        if (!counts) continue;
        _state = _state.copyWith(
          township: _state.township.updateTaskProgress(
            task.id,
            goal.type,
            monsterId,
            1,
          ),
        );
        break;
      }
    }
  }

  void _forgetUnlockedActions(Skill skill) {
    // Alt. Magic's spells unlock with Magic's level.
    _unlockedActionsCache.removeWhere(
      (key, _) => key.$1.leveledSkill == skill.leveledSkill,
    );
  }

  /// Unlocks the locked corruptions among [effects], those of a monster
  /// that died carrying them (`CorruptionEffectTable.onEffectRemoval`).
  void unlockCorruptions(Iterable<ActiveEffect> effects) {
    final corruption = registries.corruption;
    final unlocked = _state.unlockedCorruptions;
    final added = {
      for (final effect in effects)
        if (corruption.rowFor(effect.effectId) case final row?
            when !corruption.isUnlocked(row, unlocked))
          row.effectId,
    };
    if (added.isEmpty) return;
    _state = _state.copyWith(unlockedCorruptions: {...unlocked, ...added});
  }

  /// Adds [amount] abyssal XP to [skill].
  void addSkillAbyssalXp(Skill skill, num amount) {
    final old = _state.skillState(skill);
    final updated = _state.skillStateAddingAbyssalXp(skill, amount);
    if (updated == null) return;
    _skillStates[skill.leveledSkill] = updated;
    if (updated.abyssalLevel == old.abyssalLevel) return;
    // A new abyssal level may unlock abyssal actions.
    _forgetUnlockedActions(skill);
    _state
        .relicsUnlockedByLevelUp(
          skill,
          oldLevel: old.abyssalLevel,
          newLevel: updated.abyssalLevel,
          abyssal: true,
        )
        .forEach(_findRelic);
  }

  void addSkillMasteryXp(
    Skill skill,
    num amount, {
    Realm realm = Realm.melvor,
  }) {
    _skillStates[skill.leveledSkill] = _state.skillStateAddingMasteryPoolXp(
      skill,
      amount,
      realm: realm,
    );
    // Skill Mastery XP is not tracked in the changes object.
  }

  /// Grants one completion of [action] (or [times] completions): skill XP
  /// and abyssal XP to the skill it levels ([Skill.leveledSkill]: a spell
  /// trains Magic), the action's mastery XP and its realm's mastery pool
  /// XP. Skills without mastery (Alt. Magic) earn none.
  void addActionXp(Masterable action, XpPerAction perAction, {int times = 1}) {
    final leveled = action.skill.leveledSkill;
    addSkillXp(leveled, perAction.xp * times);
    addSkillAbyssalXp(leveled, perAction.abyssalXp * times);
    if (!action.skill.hasMastery) return;
    addActionMasteryXp(action.id, perAction.masteryXp * times);
    addSkillMasteryXp(
      action.skill,
      perAction.masteryPoolXp * times,
      realm: action.placement.realm,
    );
  }

  void addActionMasteryXp(ActionId actionId, num amount) {
    final oldState = _state.actionState(actionId);
    final oldLevel = oldState.masteryLevel;
    final newState = oldState.copyWith(masteryXp: oldState.masteryXp + amount);
    _actionStates[actionId] = newState;
    // Saki: any action's mastery XP past level 120's (Skill.addMasteryXP).
    if (newState.masteryXp > sakiMasteryXp &&
        !_state.unlockedPets.contains(sakiPetId)) {
      _unlockPet(sakiPetId);
    }
    final newLevel = newState.masteryLevel;
    // Incrementally update the cached total mastery level if it changed.
    if (newLevel != oldLevel) {
      final key = _masteryCacheKey(actionId);
      final cached = _totalMasteryLevelCache[key];
      if (cached != null) {
        _totalMasteryLevelCache[key] = cached + (newLevel - oldLevel);
      }
    }
  }

  (Skill, Realm) _masteryCacheKey(ActionId actionId) {
    final action = _state.registries.actionById(actionId);
    final realm = action is Masterable ? action.placement.realm : Realm.melvor;
    return (action.skill, realm);
  }

  void addActionTicks(ActionId actionId, Tick ticks) {
    final skill = Skill.maybeFromId(actionId.skillId);
    if (skill != null) _stats.addSkill(skill, SkillStat.ticksSpent, ticks);
    final oldState = _state.actionState(actionId);
    final newState = oldState.copyWith(
      cumulativeTicks: oldState.cumulativeTicks + ticks,
    );
    _updateActionState(actionId, newState);
  }

  void _updateActionState(ActionId actionId, ActionState newState) {
    final oldLevel = _state.actionState(actionId).masteryLevel;
    _actionStates[actionId] = newState;
    // Invalidate mastery cache if level changed (defensive).
    if (newState.masteryLevel != oldLevel) {
      _totalMasteryLevelCache.remove(_masteryCacheKey(actionId));
    }
  }

  void updatePlotState(MelvorId plotId, PlotState newState) {
    final newPlotStates = Map<MelvorId, PlotState>.from(_state.plotStates);
    newPlotStates[plotId] = newState;
    _state = _state.copyWith(plotStates: newPlotStates);
  }

  /// Updates progress for a specific cooking area in the active
  /// [CookingActivity].
  void updateCookingActivityProgress(
    CookingArea area,
    CookingAreaProgress newProgress,
  ) {
    final activity = _state.activeActivity;
    if (activity is! CookingActivity) return;
    final newActivity = activity.withAreaProgress(area, newProgress);
    _state = _state.copyWith(activeActivity: newActivity);
  }

  void addCurrency(Currency currency, int amount) {
    if (amount > 0) {
      if (currency == Currency.gp) {
        _stats.addGeneral(GeneralStat.gpEarned, amount);
      } else if (currency == Currency.slayerCoins) {
        _stats.addGeneral(GeneralStat.slayerCoinsEarned, amount);
      }
    } else if (currency == Currency.gp) {
      _stats.addGeneral(GeneralStat.gpSpent, -amount);
    }
    _currencies[currency] = (_state.currencies[currency] ?? 0) + amount;
    _changes.addingCurrency(currency, amount);
  }

  void setHealth(HealthState health) {
    _state = _state.copyWith(health: health);
  }

  void setStunned(StunnedState stunned) {
    _state = _state.copyWith(stunned: stunned);
  }

  void setTownship(TownshipState township) {
    _state = _state.copyWith(township: township);
  }

  void setBonfire(BonfireState bonfire) {
    _state = _state.copyWith(bonfire: bonfire);
  }

  void setHarvesting(HarvestingState harvesting) {
    _state = _state.copyWith(harvesting: harvesting);
  }

  void setArchaeology(ArchaeologyState archaeology) {
    _state = _state.copyWith(archaeology: archaeology);
  }

  void setCartography(CartographyState cartography) {
    _state = _state.copyWith(cartography: cartography);
  }

  /// Moves the exploration along once its hex is surveyed, recording what
  /// the journeys spent and found.
  void advanceExploration(Random random) {
    final before = _state;
    final progress = before.worldMapProgress(before.activeWorldMap!);
    if (before.explorationTarget(progress) != null) return;
    final (:state, :journeys, :ended) = before.advancingExploration(
      random: random,
    );
    _state = state;
    for (final currency in Currency.values) {
      final change = state.currency(currency) - before.currency(currency);
      if (change != 0) _changes.addingCurrency(currency, change);
    }
    final items = {
      for (final stack in before.inventory.items) stack.item,
      for (final stack in state.inventory.items) stack.item,
    };
    for (final item in items) {
      final change =
          state.inventory.countOfItem(item) -
          before.inventory.countOfItem(item);
      if (change != 0) _changes.adding(ItemStack(item, count: change));
    }
    for (final journey in journeys) {
      if (journey.discovered case final poi?) {
        _changes.recordingPlaceFound(poi.id);
        _log('Discovered ${poi.name}');
      }
    }
    if (ended != null) _log(ended);
  }

  /// Relights the bonfire of [bonfireAction]'s logs once it burns out.
  /// Returns false, changing nothing, when it can't be lit.
  bool restartBonfire(FiremakingAction bonfireAction, Random random) {
    if (!_state.canLightBonfire(bonfireAction)) return false;
    final (state, usedUp) = _state.lightBonfire(bonfireAction, random);
    _state = state;
    if (usedUp != null) _changes.recordingPotionUsed(usedUp);
    return true;
  }

  /// Burns [ticks] of the logs' oil coating. Whenever it runs out the logs
  /// are oiled again with the chosen oil if the bank holds enough
  /// (Firemaking.endOilingOfMyLog), and the rest of [ticks] burn the new
  /// coating; otherwise the coating stops.
  void burnFiremakingOil(Tick ticks) {
    var remaining = ticks;
    while (remaining > 0 && _state.firemakingOil.isOiling) {
      final oil = _state.firemakingOil;
      final burnt = min(remaining, oil.ticksRemaining);
      remaining -= burnt;
      _state = _state.copyWith(firemakingOil: oil.consumeTicks(burnt));
      if (_state.firemakingOil.isOiling || !_state.canOilLogs) continue;
      final item = _state.selectedFiremakingOil!;
      _state = _state.oilLogs();
      _changes.removing(ItemStack(item, count: FiremakingOilState.oilCost));
    }
  }

  void addPrayerPoints(int amount) {
    if (amount == 0) return;
    if (amount > 0) _stats.addGeneral(GeneralStat.prayerPointsEarned, amount);
    _state = _state.copyWith(prayer: _state.prayer.addPoints(amount));
  }

  void addSoulPoints(int amount) {
    if (amount == 0) return;
    _state = _state.copyWith(prayer: _state.prayer.addSoulPoints(amount));
  }

  /// Pays the active prayers' costs for one [trigger] event, turning them
  /// off if the points run out, and returns which paid prayer points.
  ///
  /// With [unholyOnly], only unholy prayers pay, as they do for every hit
  /// of a multi-hit attack (`Player.attack`).
  PrayerPayments drainPrayer(
    PrayerTrigger trigger,
    Random random, {
    bool unholyOnly = false,
  }) {
    final prayer = _state.prayer;
    final prayers = registries.prayers;
    // Skip building the cost modifiers when nothing costs anything.
    final anyCost = prayer.active.any((id) {
      final active = prayers.maybeById(id);
      if (active == null) return false;
      if (unholyOnly && active.book != PrayerBook.unholy) return false;
      return active.costFor(trigger) > 0;
    });
    if (!anyCost) return (standard: 0, unholy: 0);
    var standard = 0;
    var unholy = 0;
    final drained = prayer.drain(
      trigger,
      prayers: prayers,
      costs: _state.prayerCosts,
      random: random,
      unholyOnly: unholyOnly,
      onPaid: (paid) {
        switch (paid.book) {
          case PrayerBook.standard:
            standard++;
          case PrayerBook.unholy:
            unholy++;
          case PrayerBook.abyssal:
            break;
        }
      },
    );
    if (!identical(drained, prayer)) {
      _stats.addGeneral(
        GeneralStat.prayerPointsSpent,
        prayer.points - drained.points,
      );
      _state = _state.copyWith(prayer: drained);
    }
    // Player.consumePrayerPoints fires PrayerPointConsumption when it pays.
    if (drained.points < prayer.points) {
      consumeCombatPotionCharge(ConsumesOnType.prayerPointConsumption, random);
    }
    return (standard: standard, unholy: unholy);
  }

  void damagePlayer(int damage) {
    _state = _state.copyWith(health: _state.health.takeDamage(damage));
  }

  /// Handles the player's hit points reaching zero.
  ///
  /// In a permadeath mode the character is gone: a [Gravestone] naming
  /// [killedBy] ends the game. Otherwise the normal death penalty applies.
  /// Dying ends a running combat event, and during one even a permadeath
  /// character survives with the normal penalty
  /// (`CombatManager.onPlayerDeath`).
  ///
  /// Either way the player comes back with a fifth of their max HP (at least
  /// 1) and every prayer off, except Protect Item while `freeProtectItem`
  /// makes it free (Melvor: `Player.processDeath`, `disableActivePrayers`).
  /// The fifth is of the max HP before the penalty, capped at the max HP
  /// after it: losing an Abyssal weapon can cut max HP below it (Melvor's
  /// `computeMaxHP` clamps the hitpoints `processDeath` set).
  void killPlayer(Random random, {required String killedBy}) {
    _stats.addGeneral(GeneralStat.deaths, 1);
    // Max HP is read before the death penalty can take a piece of gear.
    final maxHp = _state.maxPlayerHp;
    final keepsProtectItem =
        _state
            .createCombatModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .freeProtectItem >
        0;
    final inCombatEvent = _state.combatEvent != null;
    if (inCombatEvent) _state = _state.copyWith(clearCombatEvent: true);
    if (_state.gameMode.isPermadeath && !inCombatEvent) {
      _state = _state.copyWith(gravestone: Gravestone(killedBy: killedBy));
      _changes.recordingDeath();
    } else {
      applyDeathPenalty(random);
    }
    final maxHpAfter = _state.maxPlayerHp;
    final revivedHp = min(max(1, maxHp ~/ 5), maxHpAfter);
    _state = _state.copyWith(
      health: const HealthState.full().takeDamage(
        max(0, maxHpAfter - revivedHp),
      ),
      prayer: _state.prayer.deactivateAll(
        keep: {if (keepsProtectItem) Prayer.protectItemId},
      ),
    );
  }

  /// Applies the death penalty: randomly selects an equipment slot and
  /// removes any item in it. Tracks the lost item and death in changes.
  /// Returns the result indicating what was lost (if anything).
  ///
  /// An `itemProtection` modifier (the Protect Item prayer) keeps every
  /// item (`Player.applyDeathPenalty`).
  DeathPenaltyResult applyDeathPenalty(Random random) {
    final isProtected =
        _state
            .createCombatModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .itemProtection >
        0;
    final result = isProtected
        ? DeathPenaltyResult.protected(_state.equipment)
        : _state.equipment.applyDeathPenalty(random);
    _state = _state.copyWith(equipment: result.equipment);
    _lastDeathPenalty = result;

    // Record the death occurrence
    _changes.recordingDeath();

    // Track the lost item in changes
    final lost = result.itemLost;
    if (lost != null) {
      _changes.losingOnDeath(lost);
      _stats.addItem(lost.item.id, ItemStat.lostToDeath, lost.count);
      // Charges go with the item (player.js: removeAllCharges).
      if (_state.itemCharges.containsKey(lost.item.id)) {
        _state = _state.copyWith(
          itemCharges: Map.of(_state.itemCharges)..remove(lost.item.id),
        );
      }
    }

    return result;
  }

  /// Writes [progress] into the active `CombatActivity`, the only place
  /// in-flight combat state is stored. Does nothing outside combat.
  void updateCombatProgress(CombatProgressState progress) {
    final activity = _state.activeActivity;
    if (activity is CombatActivity) {
      _state = _state.copyWith(
        activeActivity: activity.copyWith(progress: progress),
      );
    }
  }

  /// Depletes a mining node and starts its respawn timer.
  void depleteResourceNode(
    ActionId actionId,
    MiningAction action,
    int totalHpLost, {
    int respawnIntervalPercent = 0,
  }) {
    final newMining = MiningState(
      totalHpLost: totalHpLost,
      respawnTicksRemaining: action.respawnTicksWith(
        intervalPercent: respawnIntervalPercent,
      ),
    );
    updateMiningState(actionId, newMining);
  }

  /// Damages a mining node and starts HP regeneration if needed.
  void damageResourceNode(ActionId actionId, int totalHpLost) {
    final currentMining = _state.miningState.rockState(actionId.localId);
    final newMining = currentMining.copyWith(
      totalHpLost: totalHpLost,
      hpRegenTicksRemaining: currentMining.hpRegenTicksRemaining == 0
          ? ticksPer1Hp
          : currentMining.hpRegenTicksRemaining,
    );
    updateMiningState(actionId, newMining);
  }

  /// Adds [hp] to the vein [rock] (see [MiningAction.isVein]) that [skill]
  /// located [count] times (a gem vein while mining, a meteorite or starfall
  /// while studying the stars): counted in [skill]'s statistics and in the
  /// changes, which notify the player (Melvor: `Mining.rollForRandomGemVein`
  /// and `addMeteoriteVein`).
  void findVein(
    MiningAction rock,
    int hp, {
    required Skill skill,
    int count = 1,
  }) {
    addVeinHp(rock, hp);
    _changes.recordingVeinFound(rock.id.localId, hp);
    _stats
      ..addSkill(skill, SkillStat.veinsFound, count)
      ..addSkill(skill, SkillStat.veinHpFound, hp);
  }

  void addVeinHp(MiningAction rock, int hp) {
    final current = _state.miningState.rockState(rock.id.localId);
    updateMiningState(rock.id, current.copyWith(veinHp: current.veinHp + hp));
  }

  /// Updates the mining state for an action.
  void updateMiningState(ActionId actionId, MiningState newMining) {
    _state = _state.copyWith(
      miningState: _state.miningState.withRockState(
        actionId.localId,
        newMining,
      ),
    );
  }

  /// Auto-eats when HP is at or below the threshold ([autoEatTriggers]),
  /// eating up to [autoEatTargetHp] or until the food runs out.
  ///
  /// Returns number of food items consumed.
  int tryAutoEat(ModifierAccessors modifiers, {Random? random}) {
    final maxHp = _state.maxPlayerHp;
    if (!autoEatTriggers(modifiers, hp: _state.playerHp, maxHp: maxHp)) {
      return 0;
    }
    final targetHp = autoEatTargetHp(modifiers, maxHp);

    // Calculate efficiency
    final efficiency = modifiers.autoEatEfficiency;

    var foodConsumed = 0;
    // Player.autoEat: each eat takes as many bites of the selected food as
    // reach the target, and swaps to the next slot when it runs out.
    while (_state.playerHp < targetHp) {
      if (!selectFoodToEat(modifiers)) break;
      final food = _state.equipment.selectedFood!;

      final heal = foodHealAmount(
        food.item,
        modifiers,
        _state.registries.cooking,
        numberMultiplier: _state.numberMultiplier,
        efficiency: efficiency,
      );
      if (heal <= 0) break;
      final bites = autoEatBites(
        hp: _state.playerHp,
        targetHp: targetHp,
        heal: heal,
        available: food.count,
      );
      if (!eatSelectedFood(
        modifiers,
        random: random,
        efficiency: efficiency,
        quantity: bites,
      )) {
        break;
      }
      foodConsumed += bites;
    }

    return foodConsumed;
  }

  /// Makes sure a food is selected before eating: when the selected slot
  /// is empty and [GlobalState.canAutoSwapFood], selects the next slot
  /// holding food (Melvor `Player.eatFood` and `Player.autoEat`).
  ///
  /// Returns whether a food is selected afterwards.
  bool selectFoodToEat(ModifierAccessors modifiers) {
    final equipment = _state.equipment;
    if (equipment.selectedFood != null) return true;
    if (!_state.canAutoSwapFood(modifiers)) return false;
    final nextSlot = equipment.nextNonEmptyFoodSlot;
    if (nextSlot == null) return false;
    _state = _state.copyWith(
      equipment: equipment.copyWith(selectedFoodSlot: nextSlot),
    );
    return true;
  }

  /// Eats [quantity] of the selected food at once, as the eat button (one)
  /// and auto-eat do (Melvor: `Player.eatFood`): heals [quantity] times
  /// [foodHealAmount] at [efficiency], keeps all of the food on one
  /// `foodPreservationChance` roll, and fires FoodEaten once for the Combat
  /// potion. Without a [random] nothing is preserved and no potion charge
  /// is spent.
  ///
  /// Returns false, changing nothing, if no food is selected.
  bool eatSelectedFood(
    ModifierAccessors modifiers, {
    Random? random,
    int efficiency = 100,
    int quantity = 1,
  }) {
    final food = _state.equipment.selectedFood;
    if (food == null) return false;
    final heal =
        quantity *
        foodHealAmount(
          food.item,
          modifiers,
          _state.registries.cooking,
          numberMultiplier: _state.numberMultiplier,
          efficiency: efficiency,
        );
    if (heal <= 0) return false;

    final preserved = random != null && rollFoodPreservation(modifiers, random);
    if (!preserved) {
      final newEquipment = _state.equipment.consumeSelectedFood(quantity);
      if (newEquipment == null) return false;
      _changes
        ..removing(ItemStack(food.item, count: quantity))
        ..recordingFoodEaten(food.item.id, quantity);
      _state = _state.copyWith(equipment: newEquipment);
    }

    _stats
      ..addGeneral(GeneralStat.foodEaten, quantity)
      ..addGeneral(GeneralStat.hpFromFood, heal)
      ..addItem(food.item.id, ItemStat.timesEaten, quantity)
      ..addItem(food.item.id, ItemStat.healedFor, heal);
    // Player.eatFood fires FoodEaten, preserved or not.
    if (random != null) {
      consumeCombatPotionCharge(ConsumesOnType.foodEaten, random);
    }
    _state = _state.copyWith(health: _state.health.heal(heal));
    return true;
  }

  /// Adds a summoning mark for a familiar.
  void addSummoningMark(MelvorId familiarId) {
    final levelBefore = _state.summoning.markLevel(familiarId);
    _state = _state.copyWith(
      summoning: _state.summoning.withMarks(familiarId, 1),
    );
    // Track for welcome back dialog
    _changes.recordingMarkFound(familiarId);
    if (_state.summoning.markLevel(familiarId) > levelBefore &&
        !_state.unlockedPets.contains(markPetId) &&
        _state.qualifiesForMarkPet) {
      _unlockPet(markPetId);
    }
  }

  /// Increments the completion count for a dungeon or stronghold.
  void incrementSequenceCompletion(SequenceType type, MelvorId sequenceId) {
    switch (type) {
      case SequenceType.dungeon:
        final current = _state.dungeonCompletions[sequenceId] ?? 0;
        final updated = Map<MelvorId, int>.from(_state.dungeonCompletions)
          ..[sequenceId] = current + 1;
        // A completion can meet a level cap increase's requirements
        // (`Game.increaseSkillLevelCaps` listens on dungeon completions).
        _state = _state
            .copyWith(dungeonCompletions: updated)
            .grantingLevelCapIncreases();
        _changes.recordingDungeonCompletion(sequenceId);
      case SequenceType.stronghold:
        final current = _state.strongholdCompletions[sequenceId] ?? 0;
        final updated = Map<MelvorId, int>.from(_state.strongholdCompletions)
          ..[sequenceId] = current + 1;
        _state = _state
            .copyWith(strongholdCompletions: updated)
            .grantingLevelCapIncreases();
        _changes.recordingStrongholdCompletion(sequenceId);
      case SequenceType.event:
        throw ArgumentError.value(
          type,
          'type',
          'A combat event area has no completion count',
        );
    }
  }

  /// Records a finished [run] and grants what the completion gives.
  ///
  /// A combat event area isn't counted: it is cleared from its stage
  /// instead ([_completeCombatEventArea]).
  void completeSequence(SequenceCombatContext run, Random random) {
    if (run.sequenceType != SequenceType.event) {
      incrementSequenceCompletion(run.sequenceType, run.sequenceId);
    }
    switch (run.sequenceType) {
      case SequenceType.event:
        _completeCombatEventArea(run.sequenceId, random);
      case SequenceType.dungeon:
        _grantDungeonRewards(run, random);
      case SequenceType.stronghold:
        _grantStrongholdRewards(run, random);
    }
  }

  /// A dungeon completion: the reward items (doubled by combat loot
  /// doubling), the one-time reward if never found, the pet, and the
  /// coal bonus. The last monster's currency drop is paid by the kill.
  ///
  /// Melvor: `CombatManager.increaseDungeonProgress`.
  void _grantDungeonRewards(SequenceCombatContext run, Random random) {
    final dungeon = registries.combat.dungeons.byId(run.sequenceId);
    final modifiers = _state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final lootMultiplier =
        _rollPercent(
          combatLootDoublingPercent(modifiers, _lastMonster(run)),
          random,
        )
        ? 2
        : 1;
    if (!rollNoCombatDrops(modifiers, random)) {
      for (final rewardId in dungeon.rewardItemIdsIn(_state.gameMode.id)) {
        addInventory(
          ItemStack(registries.items.byId(rewardId), count: lootMultiplier),
        );
      }
    }
    final oneTimeRewardId = dungeon.oneTimeRewardId;
    if (oneTimeRewardId != null && !_state.hasFoundItem(oneTimeRewardId)) {
      addInventory(ItemStack(registries.items.byId(oneTimeRewardId), count: 1));
    }
    final pet = dungeon.pet;
    if (dungeon.fixedPetClears && pet != null) {
      final completions = _state.dungeonCompletions[dungeon.id] ?? 0;
      if (completions >= pet.weight &&
          !_state.unlockedPets.contains(pet.petId)) {
        _unlockPet(pet.petId);
      }
    } else {
      _rollAreaPet(pet, random);
    }
    rollDungeonCoal(this, modifiers, random);
  }

  /// Clears the running combat event's area [areaId], collecting the loot
  /// container into the bank. Clearing a stage's last area grants the
  /// stage's reward item, then starts the next stage, or after the last
  /// stage unlocks the event's pet, adds a completion to its dungeon and
  /// ends the event.
  ///
  /// Melvor: `CombatManager.onEnemyDeath` (`loot.lootAll()`) and
  /// `increaseEventProgress`.
  void _completeCombatEventArea(MelvorId areaId, Random random) {
    final eventState = _state.combatEvent;
    if (eventState == null) return;
    collectAllLoot();
    final event = registries.combat.eventById(eventState.eventId);
    final cleared = eventState.clearArea(areaId);
    if (cleared.areaLengths.isNotEmpty) {
      _state = _state.copyWith(combatEvent: cleared);
      return;
    }
    final rewardId = event.itemRewardIds[eventState.stage];
    addInventory(ItemStack(registries.items.byId(rewardId), count: 1));
    if (!eventState.isLastStage(event)) {
      _state = _state.copyWith(combatEvent: cleared.nextStage(event, random));
      return;
    }
    if (!_state.unlockedPets.contains(event.petId)) _unlockPet(event.petId);
    if (registries.combat.dungeonForEvent(event) case final dungeon?) {
      incrementSequenceCompletion(SequenceType.dungeon, dungeon.id);
    }
    _state = _state.copyWith(clearCombatEvent: true);
  }

  /// The monster that ends [run], whose damage type its rewards double
  /// against (Melvor passes the last monster to `getLootDoublingChance`).
  CombatAction _lastMonster(SequenceCombatContext run) =>
      registries.actionById(ActionId(Skill.combat.id, run.monsterIds.last))
          as CombatAction;

  /// A stronghold completion: the tier's reward items (doubled by combat
  /// loot doubling) if its reward chance hits, and on the Superior tier a
  /// roll for the stronghold's pet.
  ///
  /// Melvor: `CombatManager.increaseStrongholdProgress`.
  void _grantStrongholdRewards(SequenceCombatContext run, Random random) {
    final stronghold = registries.combat.strongholds.byId(run.sequenceId);
    final tier = stronghold.tier(run.strongholdTier);
    final modifiers = _state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final lootMultiplier =
        _rollPercent(
          combatLootDoublingPercent(modifiers, _lastMonster(run)),
          random,
        )
        ? 2
        : 1;
    final noItems = rollNoCombatDrops(modifiers, random);
    if (_rollPercent(tier.rewardChance, random) && !noItems) {
      for (final reward in tier.rewardItems) {
        addInventory(
          ItemStack(
            registries.items.byId(reward.itemId),
            count: reward.quantity * lootMultiplier,
          ),
        );
      }
    }
    if (run.strongholdTier == StrongholdTier.superior) {
      _rollAreaPet(stronghold.pet, random);
    }
  }

  /// True with [percent]% chance. Draws nothing at 0% or 100%.
  static bool _rollPercent(num percent, Random random) {
    if (percent <= 0) return false;
    if (percent >= 100) return true;
    return random.nextDouble() * 100 < percent;
  }

  /// Grants the pets a kill of [monster] can give (Melvor:
  /// `CombatManager.rewardForEnemyDeath`, `BaseManager.onEnemyDeath`): a
  /// roll at [slayerArea]'s pet, and the monster's own pet once its kill
  /// count, this kill included, reaches the pet's.
  void rewardKillPets(
    CombatAction monster,
    Random random, {
    SlayerArea? slayerArea,
  }) {
    _rollAreaPet(slayerArea?.pet, random);
    final killPet = monster.killPet;
    if (killPet == null || _state.unlockedPets.contains(killPet.petId)) {
      return;
    }
    // The tally holds kills not yet folded into the statistics.
    final kills =
        _state.statistics.killPetCount(monster.id.localId) +
        _stats.monsterKillCount(monster.id.localId);
    if (kills >= killPet.kills) _unlockPet(killPet.petId);
  }

  /// Rolls a 1-in-weight chance at an area's [pet]
  /// (Melvor: `PetManager.rollForPet`).
  void _rollAreaPet(DungeonPetDrop? pet, Random random) {
    if (pet == null) return;
    if (_state.unlockedPets.contains(pet.petId)) return;
    if (random.nextInt(pet.weight) != 0) return;
    _unlockPet(pet.petId);
  }

  /// Unlocks [petId] unless the player already has it.
  void unlockPet(MelvorId petId) {
    if (_state.unlockedPets.contains(petId)) return;
    _unlockPet(petId);
  }

  /// Rolls once for [skill]'s relics in [realm] for one completed action
  /// ([AncientRelicFinding.rollAncientRelic]).
  void rollAncientRelic(
    Skill skill,
    Realm realm, {
    required int level,
    required ModifierAccessors modifiers,
    required Random random,
  }) {
    final relic = _state.rollAncientRelic(
      skill,
      realm,
      level: level,
      modifiers: modifiers,
      random: random,
    );
    if (relic != null) _findRelic(relic);
  }

  void _findRelic(MelvorId relicId) {
    _state = _state.copyWith(foundRelics: {..._state.foundRelics, relicId});
    _changes.recordingRelicFound(relicId);
  }

  void _unlockPet(MelvorId petId) {
    final updated = {..._state.unlockedPets, petId};
    _state = _state.copyWith(unlockedPets: updated);
    _changes.recordingPetUnlocked(petId);
  }

  /// Rolls for the undiscovered pets of [skill] after one completed action
  /// with the given [intervalSeconds], in [realm] when it has one.
  void rollSkillPets(
    Skill skill, {
    required double intervalSeconds,
    required Random random,
    Realm? realm,
  }) {
    _state
        .rollSkillPets(
          skill,
          intervalSeconds: intervalSeconds,
          random: random,
          realm: realm,
        )
        .forEach(_unlockPet);
  }

  /// Rolls for the town's pets once, for one hourly Township update.
  void rollTownshipPets(Random random) =>
      _state.rollTownshipPets(random).forEach(_unlockPet);

  /// Updates the active slayer task (e.g., recording a kill).
  void updateSlayerTask(SlayerTask task) {
    _state = _state.copyWith(slayerTask: task);
  }

  /// Automatically rolls a new slayer task from the same category (free)
  /// and switches combat to the new task's monster.
  void autoRollSlayerTask({
    required SlayerTaskCategory category,
    required Random random,
  }) {
    final task = rollNextSlayerTask(category: category, random: random);
    if (task == null) return;

    // Switch combat to the new task's monster.
    final newMonster = registries.combat.monsterById(task.monsterId);
    _state = _state.startAction(newMonster, random: random);
  }

  /// Replaces a finished slayer task with a new one from [category], free
  /// (SlayerTask.addKill: `selectTask(category, false, ...)`), or clears it
  /// when no monster qualifies. Returns the new task.
  SlayerTask? rollNextSlayerTask({
    required SlayerTaskCategory category,
    required Random random,
  }) {
    final task = _state.rollSlayerTask(category: category, random: random);
    _state = task == null
        ? _state.clearSlayerTask()
        : _state.copyWith(slayerTask: task);
    return task;
  }

  /// Increments the completion count for a slayer task category.
  void incrementSlayerTaskCompletion(MelvorId categoryId) {
    final currentCount = _state.slayerTaskCompletions[categoryId] ?? 0;
    final newCompletions = Map<MelvorId, int>.from(_state.slayerTaskCompletions)
      ..[categoryId] = currentCount + 1;
    _state = _state.copyWith(slayerTaskCompletions: newCompletions);
  }

  /// Updates the active agility activity to the next obstacle.
  void advanceAgilityObstacle(AgilityActivity newActivity) {
    _state = _state.copyWith(activeActivity: newActivity);
  }

  /// Updates the active activity (e.g., for updating slayer task context).
  void updateActivity(ActiveActivity newActivity) {
    _state = _state.copyWith(activeActivity: newActivity);
  }

  /// Records that a tablet was crafted for a familiar.
  /// This unblocks further mark discovery for that familiar.
  void markTabletCrafted(MelvorId familiarId) {
    _state = _state.copyWith(
      summoning: _state.summoning.withTabletCrafted(familiarId),
    );
  }

  /// Spends tablet charges for a completed [action] of a skill
  /// (Player.consumeItemQuantities, consumeSynergyTablets): a charge of each
  /// equipped tablet whose `consumesOn` fires on the action, and a charge of
  /// both when the active synergy's does. [successful] is whether the action
  /// succeeded: the Leprechaun is spent by a successful pickpocket, the Yak
  /// by a failed one.
  ///
  /// [completions] spends the charges of that many completions at once, as
  /// many single calls would (batched completions, logic/doc/batching.md).
  void consumeSummonChargesForSkill(
    SkillAction action,
    Random random, {
    bool successful = true,
    int completions = 1,
  }) {
    final event = consumesOnTypeForAction(action);
    if (event == null) return;
    _consumeSummonCharges(
      (consumesOn) => consumesOn.any(
        (entry) => entry.firesFor(
          event,
          wasSuccessful: successful,
          actionId: action.id.localId,
          categoryId: action.categoryId,
          realm: action.placement.realm.id,
        ),
      ),
      // The action's interval, modifiers applied (Skill.currentActionInterval).
      () => _state.displayDurationSeconds(action),
      random,
      completions: completions,
    );
  }

  /// Spends a charge of each tablet used by a familiar attack: tablets that
  /// consume on PlayerSummonAttack, plus both tablets of a synergy that does
  /// (Player.consumeItemQuantities, consumeSynergyTablets).
  ///
  /// [intervalSeconds] is the familiar's attack interval, which scales the
  /// Summoning XP (Summoning.addXPForTabletConsumption).
  void consumeSummonChargesForFamiliarAttack({
    required double intervalSeconds,
    required Random random,
  }) {
    _consumeSummonCharges(
      (consumesOn) => consumesOn.any(
        (entry) => entry.type == ConsumesOnType.playerSummonAttack,
      ),
      () => intervalSeconds,
      random,
    );
  }

  /// Spends a charge of each equipped tablet whose `consumesOn` [fires], and
  /// one of both when the active synergy's does. Each charge grants Summoning
  /// XP for the [intervalSeconds] it covered, an abyssal tablet's charge
  /// grants abyssal Summoning XP, and each is kept on a preservation roll
  /// (Player.removeSummonCharge, Summoning.addXPForTabletConsumption). A
  /// player who deals Eternal damage gets no XP for them. [completions] events at once draw the charges kept as a binomial.
  void _consumeSummonCharges(
    bool Function(List<ConsumesOn> consumesOn) fires,
    double Function() intervalSeconds,
    Random random, {
    int completions = 1,
  }) {
    var equipment = _state.equipment;
    const slots = [EquipmentSlot.summon1, EquipmentSlot.summon2];
    if (slots.every((slot) => equipment.gearInSlot(slot) == null)) return;

    final synergy = _state.getActiveSynergy();
    final synergyFires = synergy != null && fires(synergy.consumesOn);
    ModifierProvider? modifiers;
    double? interval;
    var xp = 0.0;
    var abyssalXp = 0.0;
    var tabletUses = 0;
    for (final slot in slots) {
      final tablet = equipment.gearInSlot(slot);
      if (tablet == null) continue;
      final charges =
          (fires(tablet.consumesOn) ? 1 : 0) + (synergyFires ? 1 : 0);
      if (charges == 0) continue;

      modifiers ??= _state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      interval ??= intervalSeconds();
      final recipe = registries.summoning.actionForTablet(tablet.id);
      if (recipe != null && recipe.xp > 0) {
        xp += charges * summoningTabletXp(recipe.unlockLevel, interval);
      }
      if (recipe != null && recipe.placement.abyssalXp > 0) {
        abyssalXp +=
            charges * summoningTabletAbyssalXp(recipe.placement.abyssalLevel);
      }
      final preserveChance = summoningTabletPreservationChance(
        tablet.id,
        modifiers,
      );
      tabletUses += charges * completions;
      var spent = 0;
      if (completions == 1) {
        for (var i = 0; i < charges; i++) {
          if (preserveChance <= 0 ||
              random.nextDouble() * 100 >= preserveChance) {
            spent++;
          }
        }
      } else {
        final keep = (preserveChance / 100).clamp(0.0, 1.0);
        spent = Sampler(random).binomial(charges * completions, 1 - keep);
      }
      if (spent == 0) continue;
      _changes.recordingTabletUsed(tablet.id, spent);
      equipment = equipment.consumeSummonCharges(slot, spent);
      _stats.addGeneral(GeneralStat.summoningTabletsUsed, spent);
    }
    _state = _state.withChargesSpent(equipment);
    // Each charge used fires SummonTabletUsed, which spends the Dark Summon
    // Consumables (Player.removeSummonCharge).
    if (modifiers != null) {
      for (var i = 0; i < tabletUses; i++) {
        if (!consumableFires(ConsumesOnType.summonTabletUsed)) break;
        consumeConsumable(
          ConsumesOnType.summonTabletUsed,
          modifiers: modifiers,
          random: random,
        );
      }
      if (_state.playerDamageType == DamageType.eternal) return;
      // Summoning's XP and abyssal XP modifiers apply to each event
      // (Skill.addXP, Skill.addAbyssalXP).
      final percent = skillXpModifierPercent(modifiers, Skill.summoning);
      final perEvent = xp * (1 + percent / 100);
      if (perEvent > 0) addSkillXp(Skill.summoning, perEvent * completions);
      final abyssalPercent = abyssalXpModifierPercent(
        modifiers,
        Skill.summoning,
      );
      final abyssalPerEvent = abyssalXp * (1 + abyssalPercent / 100);
      if (abyssalPerEvent > 0) {
        addSkillAbyssalXp(Skill.summoning, abyssalPerEvent * completions);
      }
    }
  }

  /// Maps an action to its corresponding [ConsumesOnType].
  ConsumesOnType? _consumesOnTypeForAction(Action action) {
    if (action is SkillAction) return consumesOnTypeForAction(action);
    if (action is CombatAction) return ConsumesOnType.playerSummonAttack;
    return null;
  }

  /// Consumes one item from the consumable slot if it has a matching
  /// [ConsumesOnType].
  ///
  /// Consumables are equipped in the [EquipmentSlot.consumable] slot and
  /// are consumed when their trigger event occurs (e.g., PlayerAttack).
  ///
  /// [attackType] is only used for PlayerAttack/EnemyAttack to filter by
  /// melee/ranged/magic.
  void consumeConsumable(
    ConsumesOnType triggerType, {
    required ModifierAccessors modifiers,
    required Random random,
    CombatType? attackType,
  }) {
    if (!consumableFires(triggerType, attackType: attackType)) return;
    _spendConsumable(modifiers, random);
  }

  /// Spends the equipped consumable when completing [action] fires it: its
  /// `consumesOn` matches the event the action raises
  /// (`consumesOnTypeForAction`) and admits the action, its realm and
  /// outcome (Player.consumeItemQuantities on a SkillActionEvent).
  ///
  /// [successful] is whether the action succeeded, [foundArtefact] whether
  /// an excavation found an artefact. [modifiers], a provider the caller
  /// already has, saves building one. [completions] spends for that many
  /// completions at once, as many single calls would (batched completions,
  /// logic/doc/batching.md).
  void consumeConsumableForAction(
    SkillAction action,
    Random random, {
    bool successful = true,
    bool foundArtefact = false,
    ModifierAccessors? modifiers,
    int completions = 1,
  }) {
    if (!consumableFiresForAction(
      action,
      successful: successful,
      foundArtefact: foundArtefact,
    )) {
      return;
    }
    _spendConsumable(
      modifiers ?? _state.skillModifiers(action),
      random,
      events: completions,
    );
  }

  /// Whether completing [action] spends the equipped consumable (see
  /// [consumeConsumableForAction]).
  bool consumableFiresForAction(
    SkillAction action, {
    bool successful = true,
    bool foundArtefact = false,
  }) {
    final event = consumesOnTypeForAction(action);
    if (event == null) return false;
    return _consumableFiresFor(
      event,
      action,
      successful: successful,
      foundArtefact: foundArtefact,
    );
  }

  /// Whether the equipped consumable's `consumesOn` admits [event] raised
  /// for [action], with its category, realm and outcome.
  bool _consumableFiresFor(
    ConsumesOnType event,
    Masterable action, {
    bool successful = true,
    bool foundArtefact = false,
  }) {
    final consumable = _state.equipment.gearInSlot(EquipmentSlot.consumable);
    if (consumable == null || consumable.consumesOn.isEmpty) return false;
    return consumable.consumesOn.any(
      (entry) => entry.firesFor(
        event,
        wasSuccessful: successful,
        actionId: action.id.localId,
        categoryId: action.categoryId,
        realm: action.placement.realm.id,
        foundArtefact: foundArtefact,
      ),
    );
  }

  /// Raises Farming's plant event for [crop] (Farming.plantPlot emits a
  /// FarmingPlantActionEvent once the seeds are paid): the equipped
  /// consumable (Seed Pouch, Candelabra) and the selected Farming potion
  /// (Gloomgrowth) are spent when their `consumesOn` admit the crop. No
  /// tablet or synergy consumes on this event.
  void raiseFarmingPlantEvent(FarmingCrop crop, Random random) {
    const event = ConsumesOnType.farmingPlantAction;
    final modifiers = _state.createMasterableModifierProvider(crop);
    if (_consumableFiresFor(event, crop)) _spendConsumable(modifiers, random);
    consumePotionCharge(event, crop, random, modifiers: modifiers);
  }

  /// Spends the equipped consumable for [events] that fired it (see
  /// [GlobalState.spendConsumable]).
  void _spendConsumable(
    ModifierAccessors modifiers,
    Random random, {
    int events = 1,
  }) {
    _state = _state.spendConsumable(modifiers, random, events: events);
  }

  /// Whether the equipped consumable is spent by [triggerType].
  bool consumableFires(ConsumesOnType triggerType, {CombatType? attackType}) =>
      _state.consumableFires(triggerType, attackType: attackType);

  /// Uses up one charge of each equipped item that spends charges on
  /// [trigger] (`consumesChargesOn`, as in Melvor's player.js
  /// consumeItemCharges). An item whose last charge goes loses its entry, so
  /// its charge-conditional modifiers stop applying.
  void consumeItemCharges(
    ConsumesOnType trigger, {
    CombatType? attackType,
    bool successful = true,
  }) {
    Map<MelvorId, int>? updated;
    for (final item in _state.equipment.gearSlots.values) {
      if (item.consumesChargesOn.isEmpty) continue;
      final remaining = (updated ?? _state.itemCharges)[item.id] ?? 0;
      if (remaining <= 0) continue;
      final spends = item.consumesChargesOn.any(
        (c) => c.matches(
          trigger,
          attackType: attackType,
          wasSuccessful: successful,
        ),
      );
      if (!spends) continue;
      updated ??= Map.of(_state.itemCharges);
      if (remaining == 1) {
        updated.remove(item.id);
      } else {
        updated[item.id] = remaining - 1;
      }
    }
    if (updated != null) _state = _state.copyWith(itemCharges: updated);
  }

  /// Rolls each equipped item's `consumesItemOn` for [event]
  /// (Player.consumeBankItem, player.js): while the bank holds its item,
  /// with its chance, one leaves the bank.
  void consumeBankItemsOn(ConsumesOnType event, Random random) {
    for (final item in _state.equipment.gearSlots.values.toSet()) {
      final consumption = item.consumesItemOn;
      if (consumption == null || !consumption.firesOn(event)) continue;
      final bankItem = registries.items.byId(consumption.itemId);
      if (_state.inventory.countOfItem(bankItem) <= 0) continue;
      if (random.nextDouble() * 100 >= consumption.chance) continue;
      removeInventory(ItemStack(bankItem, count: 1));
    }
  }

  /// Spends charges for the completion of skill action [action].
  void consumeItemChargesForAction(Action action, {bool successful = true}) {
    final trigger = _consumesOnTypeForAction(action);
    if (trigger == null) return;
    consumeItemCharges(trigger, successful: successful);
  }

  /// Pays the runes for one player attack (Player.attack): the attack spell
  /// (with a special attack's [extraRunes]) when attacking with magic and
  /// [paySpell], then the active aura.
  ///
  /// Returns false when the attack spell's runes are short, leaving them
  /// unspent. The aura is paid either way: `Player.attack` pays it before
  /// it checks whether the attack can go out. An aura whose runes run short
  /// is switched off, as in Melvor.
  bool payAttackRunes(
    ModifierAccessors modifiers,
    Random random, {
    bool paySpell = true,
    RuneCost extraRunes = const {},
  }) {
    var canAttack = true;
    if (paySpell && _state.attackStyle.combatType == CombatType.magic) {
      final spell = _state.attackSpell;
      if (spell == null) return false;
      final cost = _state.runeCost(spell, modifiers);
      // A special attack's extra runes are paid with the spell's
      // (Player.attack).
      for (final MapEntry(key: rune, value: count) in extraRunes.entries) {
        cost[rune] = (cost[rune] ?? 0) + count;
      }
      canAttack = _state.hasRunes(cost);
      if (canAttack) _consumeRunes(cost, modifiers, random);
    }
    final aura = _state.activeAura;
    if (aura != null) {
      final cost = _state.runeCost(aura, modifiers);
      if (_state.hasRunes(cost)) {
        _consumeRunes(cost, modifiers, random);
      } else {
        _state = _state.toggleAura(aura);
      }
    }
    return canAttack;
  }

  /// Pays the runes for casting [curse] (Player.castCurseSpell).
  ///
  /// Returns false, spending nothing, when the runes are short; the curse
  /// is then deselected so attacks carry on without it.
  bool payCurseRunes(
    CurseSpell curse,
    ModifierAccessors modifiers,
    Random random,
  ) {
    final cost = _state.runeCost(curse, modifiers);
    if (!_state.hasRunes(cost)) {
      _state = _state.selectCurse(null);
      return false;
    }
    _consumeRunes(cost, modifiers, random);
    return true;
  }

  /// A spell was cast with runes, preserved or not, which spends an equipped
  /// Wizard's Scroll (Player.consumeRunes and AltMagic.action raise runesUsed).
  void runesUsed(ModifierAccessors modifiers, Random random) =>
      consumeConsumable(
        ConsumesOnType.runeConsumption,
        modifiers: modifiers,
        random: random,
      );

  /// Removes [cost] from the inventory unless rune preservation saves it.
  void _consumeRunes(
    RuneCost cost,
    ModifierAccessors modifiers,
    Random random,
  ) {
    runesUsed(modifiers, random);
    if (rollRunePreservation(modifiers, random)) return;
    for (final MapEntry(key: rune, value: count) in cost.entries) {
      removeInventory(ItemStack(registries.items.byId(rune), count: count));
    }
  }

  /// Consumes one ammo from the quiver slot during a ranged attack.
  /// Rolls [ammoPreservationChance] first; if preserved, no ammo is consumed.
  void consumeAmmo(ModifierAccessors modifiers, Random random) {
    final ammo = _state.equipment.gearInSlot(EquipmentSlot.quiver);
    if (ammo == null) return;

    if (rollAmmoPreservation(modifiers, random)) return;

    final equipment = _state.equipment.consumeStackSlotCharges(
      EquipmentSlot.quiver,
      1,
    );
    _state = _state.withChargesSpent(equipment);
  }

  /// Spends a charge of the potion selected for [action]'s skill if its
  /// `consumesOn` matches [event] (see [GlobalState.spendPotionCharges]).
  /// [modifiers], a provider the caller already has, saves building one.
  ///
  /// [completions] spends the charges of that many matching events at once,
  /// as many single calls would (batched completions, logic/doc/batching.md).
  void consumePotionCharge(
    ConsumesOnType event,
    Masterable action,
    Random random, {
    bool successful = true,
    ModifierProvider? modifiers,
    int completions = 1,
  }) {
    final potionId = _state.selectedPotions[action.skill.id];
    final (state, bottles) = _state.spendPotionCharges(
      event,
      action,
      random,
      successful: successful,
      modifiers: modifiers,
      completions: completions,
    );
    _state = state;
    // Track potion usage for the welcome back dialog.
    for (var i = 0; i < bottles; i++) {
      _changes.recordingPotionUsed(potionId!);
    }
  }

  /// Spends a charge of the Combat potion if its `consumesOn` matches
  /// [event] (see [GlobalState.spendCombatPotionCharge]).
  void consumeCombatPotionCharge(
    ConsumesOnType event,
    Random random, {
    bool herbSeedDrop = false,
    ModifierProvider? modifiers,
  }) {
    if (!_state.selectedPotions.containsKey(Skill.combat.id)) return;
    final (state, usedUp) = _state.spendCombatPotionCharge(
      event,
      random,
      herbSeedDrop: herbSeedDrop,
      modifiers: modifiers,
    );
    _state = state;
    if (usedUp != null) _changes.recordingPotionUsed(usedUp);
  }

  /// Returns the updated state, with this batch's statistics folded in.
  /// The builder stops updating the collections it owns in place, so the
  /// returned state never changes afterwards.
  GlobalState build() {
    if (!_stats.isEmpty) {
      _state = _state.copyWith(statistics: _state.statistics.adding(_stats));
      _stats.clear();
    }
    _ownedActionStates = null;
    _ownedSkillStates = null;
    _ownedCurrencies = null;
    _inventoryEditor = null;
    return _state;
  }

  Changes get changes => _changes.toChanges();

  /// Calculates ticks until the next scheduled event from all active timers.
  /// Returns null if no events are scheduled.
  ///
  /// This is used by GameLoop to schedule the next wake time, avoiding
  /// unnecessary polling when nothing will happen for a while.
  Tick? calculateTicksUntilNextEvent() {
    Tick? minTicks;

    void updateMin(Tick? ticks) {
      if (ticks == null || ticks <= 0) return;
      if (minTicks == null || ticks < minTicks!) {
        minTicks = ticks;
      }
    }

    // 1. Foreground action completion
    final activeActivity = _state.activeActivity;
    if (activeActivity != null) {
      updateMin(activeActivity.remainingTicks);

      // Combat timers (if in combat)
      if (activeActivity is CombatActivity) {
        final progress = activeActivity.progress;
        updateMin(progress.spawnTicksRemaining);
        if (!progress.isSpawning) {
          updateMin(progress.playerAttackTicksRemaining);
          updateMin(progress.monsterAttackTicksRemaining);
        }
      }
    }

    // 2. Stun countdown
    if (_state.isStunned) {
      updateMin(_state.stunned.ticksRemaining);
    }

    updateMin(ticksUntilNextBackgroundEvent());
    return minTicks;
  }

  /// Ticks until the next timer outside the foreground action fires: HP
  /// regen, mining rocks, farming plots, Township, passive cooking. Null if
  /// none is running. A batch of completions ends here, since these can
  /// change the action's rates (logic/doc/batching.md). A batch that models
  /// a rock's timers itself leaves it out with [exceptRock], and one that
  /// runs the passive cooking areas itself sets [exceptPassiveCooking].
  Tick? ticksUntilNextBackgroundEvent({
    ActionId? exceptRock,
    bool exceptPassiveCooking = false,
  }) {
    Tick? minTicks;

    void updateMin(Tick? ticks) {
      if (ticks == null || ticks <= 0) return;
      if (minTicks == null || ticks < minTicks!) {
        minTicks = ticks;
      }
    }

    // 3. Player HP regen
    if (_state.isRegeneratingHp) {
      updateMin(_state.health.hpRegenTicksRemaining);
    }

    // 4. Mining node timers (all nodes, not just active)
    for (final MapEntry(key: localId, value: mining)
        in _state.miningState.rockStates.entries) {
      if (exceptRock != null && exceptRock.localId == localId) continue;
      // Respawn timer
      updateMin(mining.respawnTicksRemaining);

      // HP regen timer (only if damaged)
      if (mining.totalHpLost > 0) {
        updateMin(mining.hpRegenTicksRemaining);
      }
    }

    // 5. Farming plot timers
    for (final plotState in _state.plotStates.values) {
      if (plotState.isGrowing) {
        updateMin(plotState.growthTicksRemaining);
      }
    }

    // 6. Township timers (active once a deity is chosen)
    if (_state.township.worshipId != null) {
      updateMin(_state.township.ticksUntilUpdate);
      updateMin(_state.township.casualTaskTicksRemaining);
    }

    // 7. Passive cooking timers (only when actively cooking)
    final activity = _state.activeActivity;
    if (activity is CookingActivity && !exceptPassiveCooking) {
      for (final entry in activity.areaProgress.entries) {
        final area = entry.key;
        final progress = entry.value;

        // Skip active area (handled by foreground)
        if (area == activity.activeArea) continue;

        // Check for passive cooking progress
        if (progress.ticksRemaining > 0) updateMin(progress.ticksRemaining);
      }
    }

    return minTicks;
  }
}
