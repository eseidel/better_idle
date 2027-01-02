import 'dart:math';

import 'package:async_redux/async_redux.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/services/action_random.dart';
import 'package:ui/src/services/logger.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/widgets/requirements.dart';

export 'package:async_redux/async_redux.dart';

/// [state] with [message] added to its activity log now. Starting and
/// stopping activities are logged for every action by `LogActivityChanges`
/// (game_store.dart); this is for the other choices worth remembering.
GlobalState _logged(
  GlobalState state,
  String message, {
  ActivityLogKind? kind,
  Skill? skill,
  String? media,
  List<ActivityLogAmount> amounts = const [],
}) => state.logActivity(
  message,
  at: DateTime.timestamp(),
  kind: kind,
  skill: skill,
  media: media,
  amounts: amounts,
);

/// [after] with [count] of [item] equipped or unequipped logged.
GlobalState _loggedGear(
  GlobalState after,
  ActivityLogKind kind,
  Item item,
  int count,
) => _logged(
  after,
  '${kind.prefix} ${_counted(count, item.name)}',
  kind: kind,
  media: item.media,
);

/// "Oak Logs", or "1,000 Oak Logs" for more than one.
String _counted(int count, String name) =>
    count == 1 ? name : '${preciseNumberString(count)} $name';

/// What [after] holds more or less of in currencies than [before].
List<ActivityLogAmount> _currencyChange(
  GlobalState after,
  GlobalState before,
) => [
  for (final currency in Currency.values)
    if (after.currency(currency) - before.currency(currency) case final change
        when change != 0)
      ActivityLogAmount(change, media: currency.assetPath),
];

class UpdateActivityProgressAction extends ReduxAction<GlobalState> {
  UpdateActivityProgressAction({required this.now, Random? random})
    : random = random ?? actionRandom;
  final DateTime now;
  final Random random;

  /// Set by reduce() - ticks until next scheduled event.
  /// Used by GameLoop to schedule the next wake time.
  Tick? ticksUntilNextEvent;

  @override
  GlobalState reduce() {
    final ticks = ticksFromDuration(now.difference(state.updatedAt));
    final builder = StateUpdateBuilder(state);
    ticksUntilNextEvent = consumeTicks(builder, ticks, random: random);

    final changes = builder.changes;
    final newState = builder.build();
    if (changes.isEmpty) {
      return newState;
    }

    // If timeAway exists, accumulate changes into it for the dialog to display.
    // The dialog is showing these changes, so don't show toast.
    // If timeAway is null, show toast normally.
    final existingTimeAway = state.timeAway;
    if (existingTimeAway != null) {
      // timeAway should never be empty
      assert(
        !existingTimeAway.changes.isEmpty,
        'timeAway should never be empty',
      );
      // so if it exists, the dialog is showing and we should suppress toasts.
      final timeAway = existingTimeAway.mergeChanges(changes);
      // Don't show toast - dialog shows changes
      return newState.copyWith(timeAway: timeAway);
    } else {
      // No timeAway - show toast normally
      toastService.showActionGain(changes);

      // Show death dialog if player died during this tick. A permadeath
      // shows the gravestone page instead.
      if (changes.deathCount > 0 && !newState.isGameOver) {
        toastService.showDeath(changes.lostOnDeath);
      }

      // Pets found get their dialogs from AnnouncePets (game_store.dart).

      // Show level 99 milestone dialog for skills that crossed 99
      for (final entry in changes.skillLevelChanges.entries) {
        final levelChange = entry.value;
        if (levelChange.startLevel < 99 && levelChange.endLevel >= 99) {
          toastService.showSkillMilestone(entry.key);
        }
      }

      return newState;
    }
  }
}

/// Something the player did, as opposed to time passing.
///
/// The game loop sleeps until the next event, up to an hour away, so the
/// state can be behind the clock when the player acts. This runs the ticks
/// up to now first: the change then applies from now on, and the time before
/// it is played out as it was. Every action but the ones that run ticks
/// themselves should extend it.
abstract class PlayerAction extends ReduxAction<GlobalState> {
  @override
  void before() {
    // Nothing to play out; StampUserActions moves the clock.
    if (!state.shouldTick) return;
    final now = DateTime.timestamp();
    if (ticksFromDuration(now.difference(state.updatedAt)) <= 0) return;
    dispatchSync(UpdateActivityProgressAction(now: now));
  }
}

class ToggleActionAction extends PlayerAction {
  ToggleActionAction({required this.action, Random? random})
    : random = random ?? actionRandom;
  final Action action;
  final Random random;
  @override
  GlobalState? reduce() {
    // If stunned, do nothing (UI should prevent this, but be safe)
    if (state.isStunned) {
      return null;
    }
    // If the action is already running (primary or secondary), stop it
    if (state.isActionActive(action)) {
      return state.clearAction();
    }
    // Multi-tree woodcutting: if already cutting one tree and clicking a
    // different tree, check if the player has the Multi-Tree upgrade.
    if (action case final WoodcuttingTree tree) {
      final activity = state.activeActivity;
      if (activity is SkillActivity &&
          activity.skill == Skill.woodcutting &&
          activity.secondaryActionId == null) {
        final modifiers = state.createGlobalModifierProvider(
          conditionContext: ConditionContext.empty,
        );
        if (modifiers.treeCutLimit >= 1) {
          final currentTree = state.registries.woodcutting.byId(
            activity.actionId,
          );
          // Trees from different realms can't be cut together
          // (Woodcutting.selectTree), so tapping one switches to it alone.
          if (currentTree != null &&
              currentTree.placement.realm == tree.placement.realm) {
            return state.startMultiTreeWoodcutting(
              currentTree,
              tree,
              random: random,
            );
          }
        }
      }
    }
    // Otherwise, start this action (stops any other active action).
    return state.startAction(action, random: random);
  }
}

/// Sets the selected recipe index for an action with alternative costs.
class SetRecipeAction extends PlayerAction {
  SetRecipeAction({required this.actionId, required this.recipeIndex});
  final ActionId actionId;
  final int recipeIndex;

  @override
  GlobalState reduce() {
    return state.setRecipeIndex(actionId, recipeIndex);
  }
}

/// Picks the item an Alt. Magic spell works on.
class SelectAltMagicItemAction extends PlayerAction {
  SelectAltMagicItemAction(this.spell, this.itemId);
  final AltMagicAction spell;
  final MelvorId itemId;

  @override
  GlobalState reduce() => state.selectAltMagicItem(spell, itemId);
}

/// Sets the last selected action for a skill screen.
class SetSelectedSkillAction extends PlayerAction {
  SetSelectedSkillAction({required this.skill, required this.actionId});
  final Skill skill;
  final MelvorId actionId;

  @override
  GlobalState reduce() {
    return state.setSelectedSkillAction(skill, actionId);
  }
}

/// Advances the game by a specified number of ticks and returns the changes.
/// Unlike UpdateActivityProgressAction, this does not show toasts.
class DebugAdvanceTicksAction extends PlayerAction {
  DebugAdvanceTicksAction({required this.ticks, Random? random})
    : random = random ?? actionRandom;
  final Tick ticks;
  final Random random;

  /// The time away that occurred during this advancement.
  late TimeAway timeAway;

  @override
  GlobalState reduce() {
    final (timeAway, newState) = consumeManyTicks(state, ticks, random: random);
    this.timeAway = timeAway;
    // Debug time passes instantly: keep the clock where it was, or the next
    // game-loop tick would see updatedAt in the future.
    return newState.copyWith(updatedAt: state.updatedAt);
  }
}

/// Calculates time away from pause and processes it,
/// merging with existing timeAway if present.
///
/// Two modes:
/// - **Synchronous** (default constructor): computes ticks inline for short
///   absences.
/// - **Pre-computed** ([ResumeFromPauseAction.precomputed]): applies
///   externally-computed state from chunked async processing. Used for long
///   absences where ticks are processed in chunks with yields to keep the
///   UI responsive.
class ResumeFromPauseAction extends ReduxAction<GlobalState> {
  ResumeFromPauseAction({Random? random})
    : random = random ?? actionRandom,
      _precomputed = null;

  /// Apply pre-computed results from async chunked processing.
  /// The game loop must be suspended while this runs. The computed state's
  /// updatedAt covers only the ticks actually processed, so a partial resume
  /// leaves the rest for the next one.
  ResumeFromPauseAction.precomputed({
    required GlobalState computedState,
    required TimeAway? computedTimeAway,
  }) : random = actionRandom,
       _precomputed = (computedState, computedTimeAway);

  final Random random;
  final (GlobalState, TimeAway?)? _precomputed;

  @override
  GlobalState reduce() {
    final GlobalState newState;
    final TimeAway? newTimeAway;

    if (_precomputed case (final preState, final preTimeAway)?) {
      newState = preState;
      newTimeAway = preTimeAway;
    } else {
      final now = DateTime.timestamp();
      final duration = now.difference(state.updatedAt);
      final ticks = ticksFromDuration(duration);
      logger.info('ResumeFromPause: away=$duration, ticks=$ticks');
      final stopwatch = Stopwatch()..start();
      final (timeAway, computedState) = consumeManyTicks(
        state,
        ticks,
        endTime: now,
        random: random,
      );
      stopwatch.stop();
      logger.info(
        'ResumeFromPause: consumeManyTicks took '
        '${stopwatch.elapsedMilliseconds}ms',
      );
      newState = computedState;
      newTimeAway = timeAway;
    }

    final timeAway = newTimeAway?.maybeMergeInto(state.timeAway);
    // Set timeAway on state if it has changes - empty timeAway should be null
    return newState.copyWith(
      timeAway: timeAway != null && !timeAway.changes.isEmpty ? timeAway : null,
    );
  }
}

/// Clears the welcome back dialog by removing timeAway from state.
class DismissWelcomeBackDialogAction extends PlayerAction {
  @override
  GlobalState reduce() {
    return state.clearTimeAway();
  }
}

/// Sells a specified quantity of an item.
class SellItemAction extends PlayerAction {
  SellItemAction({required this.item, required this.count, this.onSold});
  final Item item;
  final int count;

  /// Called with the sale, which [UndoSaleAction] can reverse.
  final void Function(ItemSale sale)? onSold;

  @override
  GlobalState reduce() {
    final (newState, sale) = state.sellItemWithReceipt(
      ItemStack(item, count: count),
    );
    if (sale == null) return newState;
    onSold?.call(sale);
    return _logged(
      newState,
      'Sold ${_counted(sale.stack.count, item.name)}',
      kind: ActivityLogKind.sold,
      media: item.media,
      amounts: _currencyChange(newState, state),
    );
  }
}

/// Reverses a sale made by [SellItemAction], if it still can be.
class UndoSaleAction extends PlayerAction {
  UndoSaleAction(this.sale, {this.onBlocked});
  final ItemSale sale;

  /// Called with the reason when the sale can no longer be undone.
  final void Function(String reason)? onBlocked;

  @override
  GlobalState reduce() {
    final reason = state.undoSaleBlockedReason(sale);
    if (reason != null) onBlocked?.call(reason);
    return state.undoSale(sale);
  }
}

/// Sells multiple item stacks at once.
class SellMultipleItemsAction extends PlayerAction {
  SellMultipleItemsAction({required this.stacks});
  final List<ItemStack> stacks;

  @override
  GlobalState reduce() {
    final sold = state.sellItems(stacks);
    if (stacks.isEmpty) return sold;
    return _logged(
      sold,
      stacks.length == 1
          ? 'Sold ${_counted(stacks.single.count, stacks.single.item.name)}'
          : 'Sold ${stacks.length} items',
      kind: ActivityLogKind.sold,
      media: stacks.length == 1 ? stacks.single.item.media : null,
      amounts: _currencyChange(sold, state),
    );
  }
}

/// Upgrades items using an upgrade recipe.
class UpgradeItemAction extends PlayerAction {
  UpgradeItemAction({required this.upgrade, required this.count});
  final ItemUpgrade upgrade;
  final int count;

  @override
  GlobalState? reduce() {
    return state.upgradeItem(upgrade, count);
  }
}

/// Upgrades all potions maximally, cascading from lowest to highest tier.
class UpgradeAllPotionsAction extends PlayerAction {
  UpgradeAllPotionsAction({required this.onResult});
  final void Function(PotionUpgradeResult) onResult;

  @override
  GlobalState reduce() {
    final (newState, result) = state.upgradeAllPotions();
    onResult(result);
    return newState;
  }
}

/// Purchases a shop item (skill upgrade or other purchase).
/// Buys a locked skill in a mode that sells skill unlocks.
class UnlockSkillAction extends PlayerAction {
  UnlockSkillAction(this.skill);
  final Skill skill;

  @override
  GlobalState reduce() => state.unlockSkill(skill);
}

/// Buys one abyssal level cap increase for [skill], in a mode that sells
/// them.
class PurchaseAbyssalLevelCapAction extends PlayerAction {
  PurchaseAbyssalLevelCapAction(this.skill);
  final Skill skill;

  @override
  GlobalState reduce() => state.purchaseAbyssalLevelCaps(skill);
}

/// Picks [skill] for the next pick of level cap increase [increaseId].
class ChooseLevelCapIncreaseAction extends PlayerAction {
  ChooseLevelCapIncreaseAction({required this.increaseId, required this.skill});
  final MelvorId increaseId;
  final Skill skill;

  @override
  GlobalState reduce() => state.choosingLevelCapIncrease(increaseId, skill);
}

class PurchaseShopItemAction extends PlayerAction {
  PurchaseShopItemAction({required this.purchaseId, this.count = 1});
  final MelvorId purchaseId;
  final int count;

  @override
  GlobalState reduce() {
    var newState = state;
    for (var i = 0; i < count; i++) {
      newState = newState.purchaseShopItem(purchaseId);
    }
    final purchase = state.registries.shop.byId(purchaseId);
    final granted = purchase?.contains.items ?? const [];
    // One kind of item is named by how many of it were bought, which can
    // be several per purchase.
    final item = granted.length == 1
        ? state.registries.items.byId(granted.single.itemId)
        : null;
    final bought = item == null
        ? 0
        : newState.inventory.countOfItem(item) -
              state.inventory.countOfItem(item);
    return _logged(
      newState,
      item != null && bought > 0
          ? 'Bought ${_counted(bought, item.name)}'
          : 'Bought ${_counted(count, purchase?.name ?? '$purchaseId')}',
      kind: ActivityLogKind.bought,
      media: item?.media ?? purchase?.media,
      amounts: [
        for (final amount in newState.amountsSince(state))
          if (amount.count < 0) amount,
      ],
    );
  }
}

/// Starts combat with a monster using the action system.
/// The `GlobalState.selectedSkillActions` slot remembering the monster the
/// player last started a fight with, or picked from an item sheet: the
/// combat page offers it as a one-tap fight.
const Skill lastMonsterSkill = Skill.combat;

class StartCombatAction extends PlayerAction {
  StartCombatAction({required this.combatAction, Random? random})
    : random = random ?? actionRandom;
  final CombatAction combatAction;
  final Random random;

  @override
  GlobalState? reduce() => _startFight(state, combatAction, random);
}

/// [state] fighting [monster], or null (with a toast saying why) if it
/// can't be fought now.
GlobalState? _startFight(
  GlobalState state,
  CombatAction monster,
  Random random,
) {
  // If stunned, do nothing (UI should prevent this, but be safe)
  if (state.isStunned) {
    return null;
  }
  // If already in combat with this monster, do nothing
  if (state.isActionActive(monster)) {
    return null;
  }
  if (!_combatUnlocked(state)) return null;
  final area = state.registries.monsterArea(monster.id.localId);
  if (area != null && !_canEnter(state, area)) return null;
  if (_rejected(state.monsterDamageTypeError(monster))) return null;
  // Start the combat action (this stops any other active action), and
  // remember the monster so the combat page can offer it again.
  return state
      .startAction(monster, random: random)
      .setSelectedSkillAction(lastMonsterSkill, monster.id.localId);
}

/// Stops combat by clearing the active action.
class StopCombatAction extends PlayerAction {
  @override
  GlobalState? reduce() {
    // If stunned, do nothing (UI should prevent this, but be safe)
    if (state.isStunned) {
      return null;
    }
    return state.clearAction();
  }
}

/// Collects all loot from the loot container to inventory.
/// Items that don't fit stay in loot.
class CollectAllLootAction extends PlayerAction {
  @override
  GlobalState? reduce() {
    if (state.loot.isEmpty) {
      return null;
    }
    final builder = StateUpdateBuilder(state)..collectAllLoot();
    return builder.build();
  }
}

/// Resumes a dungeon paused before a boss, starting the fight.
class ResumeDungeonAction extends PlayerAction {
  ResumeDungeonAction({Random? random}) : random = random ?? Random();
  final Random random;

  @override
  GlobalState? reduce() {
    if (state.combatProgress?.paused != true) return null;
    final builder = StateUpdateBuilder(state);
    resumeDungeon(builder, random);
    return builder.build();
  }
}

/// Starts a dungeon run, fighting monsters in order.
class StartDungeonAction extends PlayerAction {
  StartDungeonAction({required this.dungeon, Random? random})
    : random = random ?? actionRandom;
  final Dungeon dungeon;
  final Random random;

  @override
  GlobalState? reduce() {
    // If stunned, do nothing (UI should prevent this, but be safe)
    if (state.isStunned) {
      return null;
    }
    if (!_combatUnlocked(state) || !_canEnter(state, dungeon)) return null;
    return state.startDungeon(dungeon, random: random);
  }
}

/// Whether no combat event locks other fights; if one does, toasts so.
bool _combatUnlocked(GlobalState state) {
  if (!state.isCombatLockedByEvent) return true;
  toastService.showError('Finish or stop the combat event first');
  return false;
}

/// Whether [state] meets [zone]'s entry requirements and deals a damage
/// type it allows; if not, toasts why.
bool _canEnter(GlobalState state, CombatZone zone) {
  final unmet = state.unmetEntryRequirements(zone);
  if (unmet.isNotEmpty) {
    final needs = describeRequirement(unmet.first, state.registries);
    toastService.showError('${zone.name} requires: $needs');
    return false;
  }
  return !_rejected(state.zoneDamageTypeError(zone));
}

/// Starts a stronghold run at [tier], or toasts which tier item is missing.
class StartStrongholdAction extends PlayerAction {
  StartStrongholdAction({
    required this.stronghold,
    this.tier = StrongholdTier.standard,
    Random? random,
  }) : random = random ?? actionRandom;
  final Stronghold stronghold;
  final StrongholdTier tier;
  final Random random;

  @override
  GlobalState? reduce() {
    if (state.isStunned) {
      return null;
    }
    if (!_combatUnlocked(state) || !_canEnter(state, stronghold)) return null;
    final missing = state.missingStrongholdTierItems(stronghold, tier);
    if (missing.isNotEmpty) {
      toastService.showError('Equip ${missing.first.name} to enter');
      return null;
    }
    return state.startStronghold(stronghold, random: random, tier: tier);
  }
}

/// Rolls a slayer task for the given category and, if [fight], starts
/// fighting the monster it assigns (if it can be fought now; the task is
/// kept either way).
class StartSlayerTaskAction extends PlayerAction {
  StartSlayerTaskAction({
    required this.category,
    this.fight = false,
    Random? random,
  }) : random = random ?? actionRandom;
  final SlayerTaskCategory category;
  final bool fight;
  final Random random;

  @override
  GlobalState? reduce() {
    // If stunned, do nothing (UI should prevent this, but be safe)
    if (state.isStunned) {
      return null;
    }
    final task = state.startSlayerTask(category: category, random: random);
    final monster = task.registries.combat.monsterById(
      task.slayerTask!.monsterId,
    );
    final slayerTask = task.slayerTask!;
    final rolled = _logged(
      task,
      'Slayer task: '
      '${preciseNumberString(slayerTask.killsRequired)} ${monster.name}',
      kind: ActivityLogKind.slayerTask,
      skill: Skill.slayer,
      media: monster.media,
      amounts: _currencyChange(task, state),
    );
    if (!fight) return rolled;
    return _startFight(rolled, monster, random) ?? rolled;
  }
}

/// Extends the active slayer task once, for a fee.
class ExtendSlayerTaskAction extends PlayerAction {
  @override
  GlobalState? reduce() {
    if (!state.canExtendSlayerTask) return null;
    return state.extendSlayerTask();
  }
}

/// Starts combat with a monster in a slayer area.
class StartSlayerAreaCombatAction extends PlayerAction {
  StartSlayerAreaCombatAction({
    required this.area,
    required this.monster,
    Random? random,
  }) : random = random ?? actionRandom;
  final SlayerArea area;
  final CombatAction monster;
  final Random random;

  @override
  GlobalState? reduce() {
    if (state.isStunned) return null;
    if (!_combatUnlocked(state) || !_canEnter(state, area)) return null;
    if (_rejected(state.monsterDamageTypeError(monster))) return null;
    return state.startSlayerAreaCombat(
      area: area,
      monster: monster,
      random: random,
    );
  }
}

/// Picks [passiveId], one of the enemy passives the running combat event
/// offers. Starting the event itself goes through [StartDungeonAction] on
/// the event's dungeon.
class ChooseCombatEventPassiveAction extends PlayerAction {
  ChooseCombatEventPassiveAction({required this.passiveId});
  final MelvorId passiveId;

  @override
  GlobalState? reduce() {
    if (state.combatEvent?.offeredPassiveIds.contains(passiveId) != true) {
      return null;
    }
    return state.chooseCombatEventPassive(passiveId);
  }
}

/// Starts fighting through [area], an active area of the running combat
/// event.
class StartCombatEventAreaAction extends PlayerAction {
  StartCombatEventAreaAction({required this.area, Random? random})
    : random = random ?? Random();
  final SlayerArea area;
  final Random random;

  @override
  GlobalState? reduce() {
    final eventState = state.combatEvent;
    if (state.isStunned || eventState == null) return null;
    if (eventState.isChoosingPassive || !eventState.isAreaActive(area.id)) {
      return null;
    }
    if (!_canEnter(state, area)) return null;
    return state.startCombatEventArea(area, random: random);
  }
}

/// Gives up the running combat event, leaving any event fight.
class StopCombatEventAction extends PlayerAction {
  @override
  GlobalState? reduce() {
    if (state.combatEvent == null) return null;
    return state.stopCombatEvent();
  }
}

/// Equips food from inventory to an equipment slot.
class EquipFoodAction extends PlayerAction {
  EquipFoodAction({required this.item, required this.count});
  final Item item;
  final int count;

  @override
  GlobalState? reduce() {
    if (_equipmentLocked(state)) return null;
    return _loggedGear(
      state.equipFood(ItemStack(item, count: count)),
      ActivityLogKind.equipped,
      item,
      count,
    );
  }
}

/// Toasts and returns true if equipment can't be changed right now (e.g.
/// mid-dungeon), so the caller drops the change.
bool _equipmentLocked(GlobalState state) =>
    _rejected(state.equipmentLockReason);

/// Toasts [error] and returns true if there is one.
bool _rejected(String? error) {
  if (error == null) return false;
  toastService.showError(error);
  return true;
}

/// Eats the currently selected food to heal.
class EatFoodAction extends PlayerAction {
  @override
  GlobalState? reduce() {
    return state.eatSelectedFood(Random());
  }
}

/// Selects a food equipment slot.
class SelectFoodSlotAction extends PlayerAction {
  SelectFoodSlotAction({required this.slotIndex});
  final int slotIndex;

  @override
  GlobalState? reduce() {
    if (_equipmentLocked(state)) return null;
    return state.selectFoodSlot(slotIndex);
  }
}

/// Unequips food from an equipment slot back to inventory.
class UnequipFoodAction extends PlayerAction {
  UnequipFoodAction({required this.slotIndex});
  final int slotIndex;

  @override
  GlobalState? reduce() {
    final food = state.equipment.foodSlots[slotIndex];
    if (food == null) return null;
    if (_equipmentLocked(state)) return null;
    if (!state.inventory.canAdd(food.item, capacity: state.inventoryCapacity)) {
      return null;
    }
    return _loggedGear(
      state.unequipFood(slotIndex),
      ActivityLogKind.unequipped,
      food.item,
      food.count,
    );
  }
}

/// Reads a readable item, marking it as read.
class ReadItemAction extends PlayerAction {
  ReadItemAction({required this.itemId});
  final MelvorId itemId;

  @override
  GlobalState? reduce() {
    return state.readItem(itemId);
  }
}

/// Opens a lore book, marking it read.
class ReadLoreBookAction extends PlayerAction {
  ReadLoreBookAction({required this.bookId});
  final MelvorId bookId;

  @override
  GlobalState reduce() => state.readLoreBook(bookId);
}

/// Claims token items, such as Bank Slot Tokens, for their bonus.
class ClaimTokensAction extends PlayerAction {
  ClaimTokensAction({required this.item, required this.count});
  final Item item;
  final int count;

  @override
  GlobalState reduce() => state.claimTokens(item, count);
}

/// Uses one "8" for a 1 in 8 chance of eight more; [onResult] hears
/// whether it won.
class UseEightAction extends PlayerAction {
  UseEightAction({required this.onResult, Random? random})
    : random = random ?? actionRandom;
  final void Function({required bool won}) onResult;
  final Random random;

  @override
  GlobalState reduce() {
    final (newState, won) = state.useEight(random);
    onResult(won: won);
    return newState;
  }
}

/// Opens openable items and receives the drops.
class OpenItemAction extends PlayerAction {
  OpenItemAction({
    required this.item,
    required this.count,
    required this.onResult,
    Random? random,
  }) : random = random ?? actionRandom;
  final Item item;
  final int count;
  final void Function(OpenResult) onResult;
  final Random random;

  @override
  GlobalState? reduce() {
    final (newState, result) = state.openItems(
      item,
      count: count,
      random: random,
    );

    // Call the result callback
    onResult(result);

    // Always return newState - even partial opens should be applied
    return newState;
  }
}

/// Sorts the bank in [order].
class SortInventoryAction extends PlayerAction {
  SortInventoryAction([this.order = BankSortOrder.standard]);
  final BankSortOrder order;

  @override
  GlobalState reduce() => state.sortInventory(order);
}

/// Moves [item] into [onto]'s place in the bank, remembered as the custom
/// sort order.
class MoveBankItemAction extends PlayerAction {
  MoveBankItemAction({required this.item, required this.onto});
  final Item item;
  final Item onto;

  @override
  GlobalState reduce() => state.moveBankItem(item, onto: onto);
}

/// Remembers which bank tab is being viewed.
class SelectBankTabAction extends PlayerAction {
  SelectBankTabAction(this.tab);
  final int tab;

  @override
  GlobalState reduce() => state.selectBankTab(tab);
}

/// Adds a bank tab and switches to it.
class AddBankTabAction extends PlayerAction {
  @override
  GlobalState reduce() {
    final added = state.addBankTab();
    return added.selectBankTab(added.bankTabs.tabCount - 1);
  }
}

/// Removes a bank tab; its items go to the first tab.
class RemoveBankTabAction extends PlayerAction {
  RemoveBankTabAction(this.tab);
  final int tab;

  @override
  GlobalState reduce() => state.removeBankTab(tab);
}

/// Names a bank tab; a blank name clears it.
class RenameBankTabAction extends PlayerAction {
  RenameBankTabAction({required this.tab, required this.name});
  final int tab;
  final String name;

  @override
  GlobalState reduce() => state.renameBankTab(tab, name);
}

/// Picks the item a bank tab shows as its icon; null goes back to its
/// first item.
class SetBankTabIconAction extends PlayerAction {
  SetBankTabIconAction({required this.tab, required this.item});
  final int tab;
  final Item? item;

  @override
  GlobalState reduce() => state.setBankTabIcon(tab, item);
}

/// Moves a bank tab to a new position.
class MoveBankTabAction extends PlayerAction {
  MoveBankTabAction({required this.from, required this.to});
  final int from;
  final int to;

  @override
  GlobalState reduce() => state.moveBankTab(from, to);
}

/// Moves items to a bank tab.
class MoveItemsToBankTabAction extends PlayerAction {
  MoveItemsToBankTabAction({required this.items, required this.tab});
  final List<Item> items;
  final int tab;

  @override
  GlobalState reduce() => state.moveItemsToBankTab(items, tab);
}

/// Locks or unlocks items so they cannot be sold.
class SetItemsLockedAction extends PlayerAction {
  SetItemsLockedAction({required this.items, required this.locked});
  final List<Item> items;
  final bool locked;

  @override
  GlobalState reduce() => state.setItemsLocked(items, locked: locked);
}

/// Locks or unlocks every item in a bank tab.
class SetBankTabLockedAction extends PlayerAction {
  SetBankTabLockedAction({required this.tab, required this.locked});
  final int tab;
  final bool locked;

  @override
  GlobalState reduce() => state.setTabLocked(tab, locked: locked);
}

/// Sells every unlocked item in a bank tab.
class SellUnlockedInTabAction extends PlayerAction {
  SellUnlockedInTabAction(this.tab, {this.type});
  final int tab;

  /// Sells only items of this type (Item.type), when given.
  final String? type;

  @override
  GlobalState reduce() => state.sellUnlockedInTab(tab, type: type);
}

/// [state] with [item] equipped in [slot], logged with how many: a stack of
/// tablets or ammo goes on whole.
GlobalState _equippedGear(GlobalState state, Item item, EquipmentSlot slot) {
  final equipped = state.equipGear(item, slot);
  return _loggedGear(
    equipped,
    ActivityLogKind.equipped,
    item,
    state.inventory.countOfItem(item) - equipped.inventory.countOfItem(item),
  );
}

/// Equips gear from inventory to an equipment slot.
class EquipGearAction extends PlayerAction {
  EquipGearAction({required this.item, required this.slot});
  final Item item;
  final EquipmentSlot slot;

  @override
  GlobalState? reduce() {
    if (_rejected(state.gearSlotChangeError(slot, replacement: item)) ||
        _rejected(state.equipConflictError(item, slot))) {
      return null;
    }
    return _equippedGear(state, item, slot);
  }
}

/// Equips an item in one step (the food picker's tap).
/// For food: equips all to food slot. For gear/summons: equips to first valid
/// slot. Returns error string on failure, null on success.
class QuickEquipAction extends PlayerAction {
  QuickEquipAction({required this.stack});
  final ItemStack stack;

  @override
  GlobalState? reduce() {
    final item = stack.item;

    if (item.isConsumable) {
      if (_equipmentLocked(state)) return null;
      if (!state.equipment.canEquipFood(item)) {
        toastService.showError('All food slots are full');
        return null;
      }
      return _loggedGear(
        state.equipFood(stack),
        ActivityLogKind.equipped,
        item,
        stack.count,
      );
    }

    if (item.isEquippable) {
      if (state.unmetEquipRequirements(item).isNotEmpty) {
        toastService.showError('Requirements not met');
        return null;
      }
      final slot = item.validSlots.first;
      if (_rejected(state.gearSlotChangeError(slot, replacement: item)) ||
          _rejected(state.equipConflictError(item, slot))) {
        return null;
      }
      return _equippedGear(state, item, slot);
    }

    return null;
  }
}

/// Unequips gear from an equipment slot back to inventory.
class UnequipGearAction extends PlayerAction {
  UnequipGearAction({required this.slot});
  final EquipmentSlot slot;

  @override
  GlobalState? reduce() {
    final gear = state.equipment.gearInSlot(slot);
    if (gear == null) return null;
    if (_rejected(state.gearSlotChangeError(slot))) return null;
    final unequipped = state.unequipGear(slot);
    if (unequipped == null) return null;
    return _loggedGear(
      unequipped,
      ActivityLogKind.unequipped,
      gear,
      unequipped.inventory.countOfItem(gear) -
          state.inventory.countOfItem(gear),
    );
  }
}

/// Wears equipment set [index], or toasts why the player can't.
class SwitchEquipmentSetAction extends PlayerAction {
  SwitchEquipmentSetAction(this.index);
  final int index;

  @override
  GlobalState? reduce() {
    if (_rejected(state.equipmentSetSwitchError(index))) return null;
    return _logged(
      state.switchEquipmentSet(index),
      'Equipment set ${index + 1}',
      kind: ActivityLogKind.equipmentSet,
    );
  }
}

/// Names equipment set [index]; a blank name restores the default.
class RenameEquipmentSetAction extends PlayerAction {
  RenameEquipmentSetAction(this.index, this.name);
  final int index;
  final String name;

  @override
  GlobalState reduce() => state.renameEquipmentSet(index, name);
}

/// Builds an agility obstacle in a course slot.
class BuildAgilityObstacleAction extends PlayerAction {
  BuildAgilityObstacleAction({required this.slot, required this.obstacleId});
  final int slot;
  final ActionId obstacleId;

  @override
  GlobalState reduce() {
    return state.buildAgilityObstacle(slot, obstacleId);
  }
}

/// Saves a realm's agility course as one of its blueprints.
class SaveAgilityBlueprintAction extends PlayerAction {
  SaveAgilityBlueprintAction({
    required this.realm,
    required this.index,
    required this.name,
  });
  final Realm realm;
  final int index;
  final String name;

  @override
  GlobalState reduce() => state.saveAgilityBlueprint(realm, index, name: name);
}

/// Rebuilds a realm's agility course from one of its blueprints.
class LoadAgilityBlueprintAction extends PlayerAction {
  LoadAgilityBlueprintAction({required this.realm, required this.index});
  final Realm realm;
  final int index;

  @override
  GlobalState reduce() => state.loadAgilityBlueprint(realm, index);
}

/// Destroys the agility obstacle in a slot of a realm's course.
class DestroyAgilityObstacleAction extends PlayerAction {
  DestroyAgilityObstacleAction({required this.slot, required this.realm});
  final int slot;
  final Realm realm;

  @override
  GlobalState reduce() {
    return state.destroyAgilityObstacle(slot, realm: realm);
  }
}

/// Builds an agility pillar in its pillar slot.
class BuildAgilityPillarAction extends PlayerAction {
  BuildAgilityPillarAction({required this.pillarId});
  final MelvorId pillarId;

  @override
  GlobalState reduce() {
    final pillar = state.registries.agility.pillarById(pillarId);
    if (pillar == null) throw StateError('Unknown pillar: $pillarId');
    return state.buildAgilityPillar(pillar);
  }
}

/// Destroys the agility pillar in a pillar slot of a realm's course.
class DestroyAgilityPillarAction extends PlayerAction {
  DestroyAgilityPillarAction({required this.slot, required this.realm});
  final int slot;
  final Realm realm;

  @override
  GlobalState reduce() => state.destroyAgilityPillar(slot, realm: realm);
}

/// Starts running [realm]'s agility course.
/// Completes obstacles in sequence, looping when the course ends.
class StartAgilityCourseAction extends PlayerAction {
  StartAgilityCourseAction({required this.realm, Random? random})
    : random = random ?? actionRandom;
  final Realm realm;
  final Random random;

  @override
  GlobalState? reduce() {
    // If stunned, do nothing
    if (state.isStunned) {
      return null;
    }
    // If course is already running, do nothing
    if (state.activeActivity is AgilityActivity) {
      return null;
    }
    // Start the course
    return state.startAgilityCourse(random: random, realm: realm);
  }
}

/// Stops running the agility course.
class StopAgilityCourseAction extends PlayerAction {
  @override
  GlobalState? reduce() {
    // If not running agility course, do nothing
    if (state.activeActivity is! AgilityActivity) {
      return null;
    }
    // Progress is tracked in AgilityActivity, cleared by clearAction()
    return state.clearAction();
  }
}

// Debug actions

/// Fills inventory with random items (one of each type not already present).
class DebugFillInventoryAction extends PlayerAction {
  @override
  GlobalState reduce() {
    var inventory = state.inventory;
    final capacity = state.inventoryCapacity;

    // Get items not already in inventory
    final existingItems = inventory.items.map((s) => s.item).toSet();
    final availableItems = state.registries.items.all
        .where((item) => !existingItems.contains(item))
        .toList();

    // Add items until inventory is full
    for (final item in availableItems) {
      if (inventory.items.length >= capacity) break;
      inventory = inventory.adding(ItemStack(item, count: 1));
    }

    return state.copyWith(inventory: inventory);
  }
}

/// Adds a specific item to inventory for debugging.
/// Returns null if inventory is full (cannot add new item type).
class DebugAddItemAction extends PlayerAction {
  DebugAddItemAction({required this.item, this.count = 1});
  final Item item;
  final int count;

  @override
  GlobalState? reduce() {
    if (!state.inventory.canAdd(item, capacity: state.inventoryCapacity)) {
      return null;
    }
    final stack = ItemStack(item, count: count);
    final newInventory = state.inventory.adding(stack);
    return state.copyWith(inventory: newInventory);
  }
}

/// Resets the game state to a fresh empty state.
class DebugResetStateAction extends PlayerAction {
  @override
  GlobalState reduce() {
    return GlobalState.empty(state.registries);
  }
}

class DebugAddCurrencyAction extends PlayerAction {
  DebugAddCurrencyAction(this.currency, this.amount);
  final Currency currency;
  final int amount;

  @override
  GlobalState reduce() {
    return state.addCurrency(currency, amount);
  }
}

// ============================================================================
// Farming Actions
// ============================================================================

/// Plants a crop in a farming plot.
class PlantCropAction extends PlayerAction {
  PlantCropAction({
    required this.plotId,
    required this.crop,
    this.compost,
    Random? random,
  }) : random = random ?? actionRandom;
  final MelvorId plotId;
  final FarmingCrop crop;

  /// What to fill the plot with first, on top of any compost left in it.
  final Item? compost;
  final Random random;

  @override
  GlobalState reduce() {
    final compost = this.compost;
    final composted = compost == null
        ? state
        : state.compostPlot(plotId, compost);
    return composted.plantCrop(plotId, crop, random);
  }
}

/// Harvests a ready crop from a plot.
class HarvestCropAction extends PlayerAction {
  HarvestCropAction({required this.plotId, Random? random})
    : random = random ?? actionRandom;
  final MelvorId plotId;
  final Random random;

  @override
  GlobalState reduce() {
    final (newState, changes) = state.harvestCrop(plotId, random);

    if (!changes.isEmpty) {
      toastService.showToast(changes);
    }

    return newState;
  }
}

/// Unlocks a farming plot.
class UnlockPlotAction extends PlayerAction {
  UnlockPlotAction({required this.plotId});
  final MelvorId plotId;

  @override
  GlobalState? reduce() {
    return state.unlockPlot(plotId);
  }
}

/// Clears a farming plot, destroying any growing crop and compost.
class ClearPlotAction extends PlayerAction {
  ClearPlotAction({required this.plotId});
  final MelvorId plotId;

  @override
  GlobalState reduce() {
    return state.clearPlot(plotId);
  }
}

/// Harvests all ready crops in a category (costs 2,000 GP). With [replant],
/// plants each harvested plot again with its crop
/// ([GlobalState.harvestAndReplantCrops]).
class HarvestAllCropsAction extends PlayerAction {
  HarvestAllCropsAction({
    required this.categoryId,
    this.replant = false,
    Random? random,
  }) : random = random ?? actionRandom;
  final MelvorId categoryId;
  final bool replant;
  final Random random;

  @override
  GlobalState? reduce() {
    final result = replant
        ? state.harvestAndReplantCrops(categoryId, random)
        : state.harvestAllCrops(categoryId, random);
    if (result == null) return null;

    final (newState, changes) = result;
    if (!changes.isEmpty) {
      toastService.showToast(changes);
    }

    return newState;
  }
}

/// Plants a crop in all empty plots of a category (costs 5,000+ GP).
class PlantAllCropsAction extends PlayerAction {
  PlantAllCropsAction({
    required this.categoryId,
    required this.crop,
    this.compost,
    Random? random,
  }) : random = random ?? actionRandom;

  final MelvorId categoryId;
  final FarmingCrop crop;
  final Item? compost;
  final Random random;

  @override
  GlobalState? reduce() {
    return state.plantAllCrops(categoryId, crop, compost, random);
  }
}

/// Sets the player's attack style for combat XP distribution.
class SetAttackStyleAction extends PlayerAction {
  SetAttackStyleAction({required this.attackStyle});
  final AttackStyle attackStyle;

  @override
  GlobalState reduce() {
    return state.setAttackStyle(attackStyle);
  }
}

/// Chooses the spell cast by magic attacks.
class SelectAttackSpellAction extends PlayerAction {
  SelectAttackSpellAction({required this.spell});
  final AttackSpell spell;

  @override
  GlobalState reduce() => state.selectAttackSpell(spell);
}

/// Chooses the aura kept active while attacking with magic, or none.
class SelectAuraAction extends PlayerAction {
  SelectAuraAction({required this.aura});
  final AuraSpell? aura;

  @override
  GlobalState reduce() => state.selectAura(aura);
}

/// Chooses the curse cast on each enemy while attacking, or none.
class SelectCurseAction extends PlayerAction {
  SelectCurseAction({required this.curse});
  final CurseSpell? curse;

  @override
  GlobalState reduce() => state.selectCurse(curse);
}

/// Sets whether spells are paid for with combination runes.
class SetUseCombinationRunesAction extends PlayerAction {
  SetUseCombinationRunesAction({required this.enabled});
  final bool enabled;

  @override
  GlobalState reduce() => state.setUseCombinationRunes(enabled: enabled);
}

// ============================================================================
// Prayer Actions
// ============================================================================

/// Turns gameplay [setting] on or off.
class SetGameplaySettingAction extends PlayerAction {
  SetGameplaySettingAction(this.setting, {required this.value});
  final GameplaySetting setting;
  final bool value;

  @override
  GlobalState reduce() => state.withGameplaySetting(setting, value: value);
}

/// Turns a prayer on or off. A prayer that can't be turned on is ignored.
class TogglePrayerAction extends PlayerAction {
  TogglePrayerAction({required this.prayer});
  final Prayer prayer;

  @override
  GlobalState? reduce() {
    if (state.prayerBlocker(prayer) != null) return null;
    return state.togglePrayer(prayer);
  }
}

/// Turns every prayer off.
class DeactivatePrayersAction extends PlayerAction {
  @override
  GlobalState reduce() => state.deactivatePrayers();
}

/// Turns the last set of prayers back on.
class RestorePrayersAction extends PlayerAction {
  @override
  GlobalState reduce() => state.restorePrayers();
}

/// Buries bones from the bank for prayer points.
class BuryBonesAction extends PlayerAction {
  BuryBonesAction({required this.item, required this.count});
  final Item item;
  final int count;

  @override
  GlobalState reduce() => state.buryBones(item, count);
}

/// Releases souls from the bank for soul points.
class ReleaseSoulsAction extends PlayerAction {
  ReleaseSoulsAction({required this.item, required this.count});
  final Item item;
  final int count;

  @override
  GlobalState reduce() => state.releaseSouls(item, count);
}

// ============================================================================
// Cooking Actions
// ============================================================================

/// Assigns a recipe to a cooking area.
class AssignCookingRecipeAction extends PlayerAction {
  AssignCookingRecipeAction({required this.area, required this.recipe});
  final CookingArea area;
  final CookingAction recipe;

  @override
  GlobalState reduce() => state.assignCookingRecipe(area, recipe);
}

/// Starts cooking in a specific area (makes it the active cooking action).
class StartCookingAction extends PlayerAction {
  StartCookingAction({required this.area, Random? random})
    : random = random ?? actionRandom;
  final CookingArea area;
  final Random random;

  @override
  GlobalState? reduce() {
    return state.startCookingInArea(area, random: random);
  }
}

// ============================================================================
// Township Actions
// ============================================================================

/// Selects a deity for Township worship.
class SelectTownshipDeityAction extends PlayerAction {
  SelectTownshipDeityAction({required this.deityId});
  final MelvorId deityId;

  @override
  GlobalState reduce() {
    return state.selectWorship(deityId);
  }
}

/// Builds a Township building in a biome.
class BuildTownshipBuildingAction extends PlayerAction {
  BuildTownshipBuildingAction({
    required this.biomeId,
    required this.buildingId,
    this.count = 1,
    Random? random,
  }) : random = random ?? Random();
  final MelvorId biomeId;
  final MelvorId buildingId;

  /// Copies to build at once.
  final int count;

  /// Rolls for Township's relics, one per copy built.
  final Random random;

  @override
  GlobalState reduce() {
    return state.buildTownshipBuilding(
      biomeId,
      buildingId,
      count: count,
      random: random,
    );
  }
}

/// Repairs a Township building in a biome.
class RepairTownshipBuildingAction extends PlayerAction {
  RepairTownshipBuildingAction({
    required this.biomeId,
    required this.buildingId,
    Random? random,
  }) : random = random ?? Random();
  final MelvorId biomeId;
  final MelvorId buildingId;

  /// Rolls for Township's relics.
  final Random random;

  @override
  GlobalState reduce() {
    return state.repairTownshipBuilding(biomeId, buildingId, random: random);
  }
}

/// Repairs every Township building in one biome.
class RepairTownshipBiomeAction extends PlayerAction {
  RepairTownshipBiomeAction({required this.biomeId, Random? random})
    : random = random ?? Random();
  final MelvorId biomeId;

  /// Rolls for Township's relics, one per building repaired.
  final Random random;

  @override
  GlobalState reduce() => state.repairTownshipBiome(biomeId, random: random);
}

/// Fights the next abyssal wave (Melvor: `processAbyssalWaveOnClick`).
class FightAbyssalWaveAction extends PlayerAction {
  FightAbyssalWaveAction({Random? random}) : random = random ?? Random();

  /// Rolls for Township's abyssal relics.
  final Random random;

  @override
  GlobalState? reduce() {
    final blocker = state.abyssalWaveBlocker;
    if (blocker != null) {
      toastService.showError(blocker);
      return null;
    }
    return state.fightAbyssalWave(random: random);
  }
}

/// Repairs all Township buildings across all biomes.
class RepairAllTownshipBuildingsAction extends PlayerAction {
  RepairAllTownshipBuildingsAction({Random? random})
    : random = random ?? Random();

  /// Rolls for Township's relics, one per building repaired.
  final Random random;

  @override
  GlobalState reduce() {
    return state.repairAllTownshipBuildings(random: random);
  }
}

/// Repairs the Township buildings whose costs are all in [storage].
class RepairTownshipStorageAction extends PlayerAction {
  RepairTownshipStorageAction(this.storage, {Random? random})
    : random = random ?? Random();
  final TownshipStorage storage;

  /// Rolls for Township's relics, one per building repaired.
  final Random random;

  @override
  GlobalState reduce() => state.repairTownshipStorage(storage, random: random);
}

/// Claims a completed Township task and shows rewards in a toast.
class ClaimTownshipTaskAction extends PlayerAction {
  ClaimTownshipTaskAction(this.taskId);
  final MelvorId taskId;

  @override
  GlobalState reduce() {
    final (newState, changes) = state.claimTaskRewardWithChanges(taskId);

    // Show toast with rewards
    if (!changes.isEmpty) {
      toastService.showToast(changes);
    }

    return newState;
  }
}

/// Discards an assigned casual Township task for its GP skip cost.
class SkipCasualTaskAction extends PlayerAction {
  SkipCasualTaskAction(this.taskId);
  final MelvorId taskId;

  @override
  GlobalState reduce() => state.skipCasualTask(taskId);
}

/// Buys items from the Township Trading Post. A [quantity] beyond what the
/// player can afford is clamped, so "Max" is a single tap.
class BuyTownshipTradeAction extends PlayerAction {
  BuyTownshipTradeAction({required this.tradeId, required this.quantity});

  final MelvorId tradeId;
  final int quantity;

  @override
  GlobalState? reduce() {
    final trade = state.registries.township.tradeById(tradeId);
    final affordable = trade == null
        ? 0
        : state.maxTownshipTradeQuantity(trade);
    final count = quantity < affordable ? quantity : affordable;
    final error = state.cannotExecuteTownshipTradeReason(
      tradeId,
      quantity: count,
    );
    if (error != null) {
      toastService.showError(error);
      return null;
    }
    final item = state.registries.items.byId(trade!.itemId);
    toastService.showToast(
      const Changes.empty().adding(ItemStack(item, count: count)),
    );
    return state.executeTownshipTrade(tradeId, quantity: count);
  }
}

/// Caps a Township resource at a share of storage.
class SetTownshipResourceCapAction extends PlayerAction {
  SetTownshipResourceCapAction({required this.resourceId, required this.cap});

  final MelvorId resourceId;

  /// Percent of storage, 0-100.
  final int cap;

  @override
  GlobalState reduce() =>
      state.copyWith(township: state.township.setResourceCap(resourceId, cap));
}

/// Converts bank items into a Township resource at the Trading Post. A
/// [quantity] beyond what fits is clamped, so "All but one" is one tap.
class ConvertToTownshipAction extends PlayerAction {
  ConvertToTownshipAction({
    required this.itemId,
    required this.resourceId,
    required this.quantity,
  });

  final MelvorId itemId;
  final MelvorId resourceId;
  final int quantity;

  @override
  GlobalState? reduce() {
    final conversion = state.registries.township.conversion(itemId, resourceId);
    if (conversion == null) return null;
    final count = min(
      quantity,
      state.maxTownshipConversionQuantity(conversion),
    );
    final error = state.cannotConvertToTownshipReason(
      conversion,
      quantity: count,
    );
    if (error != null) {
      toastService.showError(error);
      return null;
    }
    return state.convertToTownship(conversion, quantity: count);
  }
}

/// Throws away up to [amount] of a Township resource to free storage.
class DiscardTownshipResourceAction extends PlayerAction {
  DiscardTownshipResourceAction({
    required this.resourceId,
    required this.amount,
  });

  final MelvorId resourceId;
  final int amount;

  @override
  GlobalState reduce() => state.copyWith(
    township: state.township.discardResource(resourceId, amount),
  );
}

class HealTownshipAction extends PlayerAction {
  HealTownshipAction({required this.resource, required this.amount});

  final HealingResource resource;
  final int amount;

  @override
  GlobalState reduce() {
    return state.copyWith(
      township: state.township.healWith(
        resource,
        amount,
        modifiers: state.townshipModifiers,
      ),
    );
  }
}

// ============================================================================
// Potion Actions
// ============================================================================

/// Drinks a potion from the bank for a specific skill.
class SelectPotionAction extends PlayerAction {
  SelectPotionAction(this.skillId, this.potionId);
  final MelvorId skillId;
  final MelvorId potionId;

  @override
  GlobalState reduce() {
    final potion = state.registries.items.byId(potionId);
    return _logged(
      state.selectPotion(skillId, potionId),
      'Potion: ${potion.name}',
      kind: ActivityLogKind.potion,
      skill: Skill.maybeFromId(skillId),
      media: potion.media,
    );
  }
}

/// Stops using the potion for a specific skill.
class ClearPotionSelectionAction extends PlayerAction {
  ClearPotionSelectionAction(this.skillId);
  final MelvorId skillId;

  @override
  GlobalState reduce() {
    return state.clearSelectedPotion(skillId);
  }
}

/// Turns drinking a skill's potion again when it runs out on or off.
class SetPotionAutoReuseAction extends PlayerAction {
  SetPotionAutoReuseAction(this.skillId, {required this.reuse});
  final MelvorId skillId;
  final bool reuse;

  @override
  GlobalState reduce() => state.setPotionAutoReuse(skillId, reuse: reuse);
}

/// Starts a bonfire from a firemaking action.
class StartBonfireAction extends PlayerAction {
  StartBonfireAction(this.action, {Random? random})
    : random = random ?? actionRandom;
  final FiremakingAction action;
  final Random random;

  @override
  GlobalState? reduce() {
    if (!state.canLightBonfire(action)) return null;
    return state.startBonfire(action, random);
  }
}

/// Stops the current bonfire.
class StopBonfireAction extends PlayerAction {
  @override
  GlobalState reduce() {
    return state.stopBonfire();
  }
}

/// Chooses [oil] for the Firemaking logs and, if they aren't coated and
/// the bank holds enough, oils them with it at once: picking an oil is
/// one tap, not Melvor's select-then-oil.
class SelectFiremakingOilAction extends PlayerAction {
  SelectFiremakingOilAction(this.oil);
  final Item oil;

  @override
  GlobalState reduce() {
    final chosen = state.selectFiremakingOil(oil);
    if (chosen.firemakingOil.isOiling || !chosen.canOilLogs) return chosen;
    return chosen.oilLogs();
  }
}

/// Oils the Firemaking logs with the chosen oil.
class OilLogsAction extends PlayerAction {
  @override
  GlobalState? reduce() => state.canOilLogs ? state.oilLogs() : null;
}

/// Stops oiling the Firemaking logs, keeping the chosen oil.
class StopOilingLogsAction extends PlayerAction {
  @override
  GlobalState reduce() => state.stopOilingLogs();
}

// ============================================================================
// Astrology Actions
// ============================================================================

/// Purchases one level of an astrology modifier for a constellation.
class PurchaseAstrologyModifierAction extends PlayerAction {
  PurchaseAstrologyModifierAction({
    required this.constellationId,
    required this.modifierType,
    required this.modifierIndex,
  });

  final MelvorId constellationId;
  final AstrologyModifierType modifierType;
  final int modifierIndex;

  @override
  GlobalState? reduce() {
    if (!state.canPurchaseAstrologyModifier(
      constellationId: constellationId,
      modifierType: modifierType,
      modifierIndex: modifierIndex,
    )) {
      return null;
    }
    return state.purchaseAstrologyModifier(
      constellationId: constellationId,
      modifierType: modifierType,
      modifierIndex: modifierIndex,
    );
  }
}

/// Spends mastery pool XP on up to [levels] of an action's mastery levels:
/// as many as the pool covers.
class SpendMasteryPoolAction extends PlayerAction {
  SpendMasteryPoolAction({
    required this.skill,
    required this.actionId,
    this.levels = 1,
    this.claimTokens = false,
  });
  final Skill skill;
  final ActionId actionId;
  final int levels;

  /// Whether to claim the skill's held mastery tokens into the pool first.
  final bool claimTokens;

  @override
  GlobalState? reduce() =>
      (claimTokens ? state.claimAllMasteryTokens(skill) : state)
          .spendMasteryPoolXpOnLevels(skill, actionId, levels);
}

/// Spreads mastery pool XP greedily across all actions in a skill.
class SpreadMasteryPoolAction extends PlayerAction {
  SpreadMasteryPoolAction({
    required this.skill,
    this.floorPercent = 0,
    this.realm = Realm.melvor,
    this.claimTokens = false,
  });
  final Skill skill;
  final int floorPercent;

  /// The realm whose pool and actions to spread over.
  final Realm realm;

  /// Whether to spend the skill's held mastery tokens too.
  final bool claimTokens;

  @override
  GlobalState? reduce() {
    final result = claimTokens
        ? state.spreadMasteryPoolXpClaimingTokens(
            skill,
            floorPercent: floorPercent,
            realm: realm,
          )
        : state.spreadMasteryPoolXp(
            skill,
            floorPercent: floorPercent,
            realm: realm,
          );
    return result?.state;
  }
}

/// Claims a single mastery token for a skill.
class ClaimMasteryTokenAction extends PlayerAction {
  ClaimMasteryTokenAction({required this.skill});
  final Skill skill;

  @override
  GlobalState? reduce() {
    return state.claimMasteryToken(skill);
  }
}

/// Claims all mastery tokens for a skill.
class ClaimAllMasteryTokensAction extends PlayerAction {
  ClaimAllMasteryTokensAction({required this.skill});
  final Skill skill;

  @override
  GlobalState? reduce() {
    return state.claimAllMasteryTokens(skill);
  }
}

/// Claims a specific number of mastery tokens for a skill.
class ClaimMasteryTokensAction extends PlayerAction {
  ClaimMasteryTokensAction({required this.skill, required this.count});
  final Skill skill;
  final int count;

  @override
  GlobalState? reduce() {
    final claimable = state.claimableMasteryTokenCount(skill);
    final actual = count.clamp(0, claimable);
    if (actual < count) {
      toastService.showError('Not enough pool space for all tokens');
    }
    if (actual < 1) return null;
    return state.claimMasteryTokens(skill, actual);
  }
}

/// Makes a new map of [site] for its cost.
class CreateDigSiteMapAction extends PlayerAction {
  CreateDigSiteMapAction({required this.site, Random? random})
    : random = random ?? actionRandom;
  final DigSite site;
  final Random random;

  @override
  GlobalState reduce() => state.createDigSiteMap(site, random: random);
}

/// Chooses which of [site]'s maps excavations spend.
class SelectDigSiteMapAction extends PlayerAction {
  SelectDigSiteMapAction({required this.site, required this.index});
  final DigSite site;
  final int index;

  @override
  GlobalState reduce() => state.selectDigSiteMap(site, index);
}

/// Turns one of [site]'s excavation tools on or off.
class ToggleArchaeologyToolAction extends PlayerAction {
  ToggleArchaeologyToolAction({required this.site, required this.size});
  final DigSite site;
  final ArtefactSize size;

  @override
  GlobalState reduce() => state.toggleArchaeologyTool(site, size);
}

/// Starts or stops excavating [site]. A site with no tools chosen yet
/// starts with every tool, saving the player a tap per tool.
class ToggleExcavationAction extends PlayerAction {
  ToggleExcavationAction({required this.site, Random? random})
    : random = random ?? actionRandom;
  final DigSite site;
  final Random random;

  @override
  GlobalState? reduce() {
    if (state.isStunned) return null;
    if (state.isActionActive(site)) return state.clearAction();
    return withDefaultArchaeologyTools(
      state,
      site,
    ).startAction(site, random: random);
  }
}

/// [state] with every tool chosen at [site] if none is yet.
GlobalState withDefaultArchaeologyTools(GlobalState state, DigSite site) {
  if (state.archaeology.digSite(site.id.localId).selectedTools.isNotEmpty) {
    return state;
  }
  var next = state;
  for (final size in ArtefactSize.values) {
    next = next.toggleArchaeologyTool(site, size);
  }
  return next;
}

/// Donates one of each of [itemIds] to the museum.
class DonateArtefactsAction extends PlayerAction {
  DonateArtefactsAction(this.itemIds);
  final List<MelvorId> itemIds;

  @override
  GlobalState reduce() {
    var next = state;
    for (final id in itemIds) {
      next = next.donateArtefact(id);
    }
    return next;
  }
}

/// Donates the bank's generic artefacts for Museum Tokens.
class DonateGenericArtefactsAction extends PlayerAction {
  DonateGenericArtefactsAction({required this.keepOne});
  final bool keepOne;

  @override
  GlobalState reduce() => state.donateGenericArtefacts(keepOne: keepOne);
}

/// Queues [hex] for surveying, or takes it off the queue, and starts
/// surveying when a hex is queued and the player isn't already.
class ToggleSurveyQueueAction extends PlayerAction {
  ToggleSurveyQueueAction({required this.hex, Random? random})
    : random = random ?? actionRandom;
  final MapHex hex;
  final Random random;

  @override
  GlobalState reduce() {
    final next = state.copyWith(cartography: state.togglingSurveyQueue(hex));
    final survey = state.registries.cartography.survey!;
    final queued = next.cartography.surveyQueue.contains(hex.index);
    if (!queued || next.isActionActive(survey)) return next;
    if (!next.canStartAction(survey)) return next;
    return next.startAction(survey, random: random);
  }
}

/// Explores to [hex]: surveys and travels there without the player. Tells
/// [onJourney] about each journey made right away.
class ExploreAction extends PlayerAction {
  ExploreAction({required this.hex, this.onJourney, Random? random})
    : random = random ?? actionRandom;
  final MapHex hex;
  final void Function(Journey journey)? onJourney;
  final Random random;

  @override
  GlobalState reduce() {
    final name = state.hexName(state.activeWorldMap!, hex);
    final (state: next, :journeys, ended: _) = state.startingExploration(
      hex,
      random: random,
    );
    if (onJourney case final tell?) journeys.forEach(tell);
    final logged = _logged(
      next,
      'Exploring to $name',
      kind: ActivityLogKind.exploring,
      skill: Skill.cartography,
    );
    final survey = state.registries.cartography.survey!;
    return logged.isActionActive(survey) || !logged.canStartAction(survey)
        ? logged
        : logged.startAction(survey, random: random);
  }
}

/// Gives up exploring; surveying goes on around the player.
class StopExploringAction extends PlayerAction {
  @override
  GlobalState reduce() =>
      state.copyWith(cartography: state.cartography.withExploration(null));
}

/// Travels to [hex], then tells [onJourney] what happened on the way.
class TravelAction extends PlayerAction {
  TravelAction({required this.hex, this.onJourney, Random? random})
    : random = random ?? actionRandom;
  final MapHex hex;
  final void Function(Journey journey)? onJourney;
  final Random random;

  @override
  GlobalState reduce() {
    final journey = state.travelTo(hex, random: random);
    onJourney?.call(journey);
    return journey.state;
  }
}

/// Steps through [portal] on [map], then tells [onJourney] what was found
/// at the far end.
class UsePortalAction extends PlayerAction {
  UsePortalAction({required this.map, required this.portal, this.onJourney});
  final WorldMap map;
  final PointOfInterest portal;
  final void Function(Journey journey)? onJourney;

  @override
  GlobalState reduce() {
    final journey = state.usingPortal(map, portal);
    onJourney?.call(journey);
    return journey.state;
  }
}

/// Discovers [poi], which the player stands on, on [map].
class DiscoverPoiAction extends PlayerAction {
  DiscoverPoiAction({required this.map, required this.poi});
  final WorldMap map;
  final PointOfInterest poi;

  @override
  GlobalState reduce() => state.discoveringPoi(map, poi);
}

/// Chooses which of [site]'s maps Cartography upgrades.
class SelectDigSiteUpgradeMapAction extends PlayerAction {
  SelectDigSiteUpgradeMapAction({required this.site, required this.index});
  final DigSite site;
  final int index;

  @override
  GlobalState reduce() => state.selectDigSiteUpgradeMap(site, index);
}

/// Fills the next refinement slot of [site]'s map at [mapIndex] with
/// [choice], paying its cost.
class RefineDigSiteMapAction extends PlayerAction {
  RefineDigSiteMapAction({
    required this.site,
    required this.mapIndex,
    required this.choice,
    Random? random,
  }) : random = random ?? actionRandom;
  final DigSite site;
  final int mapIndex;
  final int choice;
  final Random random;

  @override
  GlobalState reduce() =>
      state.refineDigSiteMap(site, mapIndex, choice, random);
}

/// Unlocks a skill tree node, if it can be unlocked now.
class UnlockSkillTreeNodeAction extends PlayerAction {
  UnlockSkillTreeNodeAction({required this.tree, required this.node});
  final SkillTree tree;
  final SkillTreeNode node;

  @override
  GlobalState? reduce() {
    if (state.cannotUnlockSkillTreeNodeReason(tree, node) != null) return null;
    return state.unlockSkillTreeNode(tree, node);
  }
}
