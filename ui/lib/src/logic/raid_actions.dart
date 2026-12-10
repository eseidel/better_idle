import 'dart:math';

import 'package:async_redux/async_redux.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/services/action_random.dart';
import 'package:ui/src/services/toast_service.dart';

/// Golbin Raid's actions. Each applies one [GolbinRaid] operation.
abstract class _RaidAction extends ReduxAction<GlobalState> {
  _RaidAction({Random? random}) : random = random ?? actionRandom;

  final Random random;
}

class SelectRaidDifficultyAction extends _RaidAction {
  SelectRaidDifficultyAction(this.difficulty);
  final RaidDifficulty difficulty;

  @override
  GlobalState reduce() => state.selectRaidDifficulty(difficulty);
}

class StartRaidAction extends _RaidAction {
  StartRaidAction({super.random});

  @override
  GlobalState reduce() => state.startRaid(random);
}

/// Advances the raid by [ticks] of raid time. Only the raid screen
/// dispatches it, while it is open.
///
/// A pet the raid unlocks (the Golden Golbin, from raid kills) gets the
/// usual pet dialog, as one found outside the raid does.
class AdvanceRaidAction extends _RaidAction {
  AdvanceRaidAction(this.ticks, {super.random});
  final int ticks;

  @override
  GlobalState? reduce() {
    if (state.golbinRaid.run == null) return null;
    final next = state.advanceRaid(ticks, random);
    if (!identical(next.unlockedPets, state.unlockedPets)) {
      next.unlockedPets
          .difference(state.unlockedPets)
          .forEach(toastService.showPetUnlocked);
    }
    return next;
  }
}

class PickRaidModifierAction extends _RaidAction {
  PickRaidModifierAction(this.index, {super.random});
  final int index;

  @override
  GlobalState reduce() => state.pickRaidModifier(index, random);
}

class ChooseRaidCategoryAction extends _RaidAction {
  ChooseRaidCategoryAction(this.category, {super.random});
  final RaidItemCategory category;

  @override
  GlobalState reduce() => state.chooseRaidCategory(category, random);
}

/// Takes offer [index], or the top-up when null.
class TakeRaidOfferAction extends _RaidAction {
  TakeRaidOfferAction(this.index);
  final int? index;

  @override
  GlobalState reduce() => state.takeRaidOffer(index);
}

class SkipRaidOfferAction extends _RaidAction {
  @override
  GlobalState reduce() => state.skipRaidOffer();
}

class SkipRaidWaveAction extends _RaidAction {
  @override
  GlobalState reduce() => state.skipRaidWave();
}

class FleeRaidAction extends _RaidAction {
  @override
  GlobalState reduce() => state.fleeRaid();
}

class SetRaidAttackStyleAction extends _RaidAction {
  SetRaidAttackStyleAction(this.style);
  final AttackStyle style;

  @override
  GlobalState reduce() => state.setRaidAttackStyle(style);
}

/// Turns a raid prayer on or off. A prayer that can't be turned on is
/// ignored.
class ToggleRaidPrayerAction extends _RaidAction {
  ToggleRaidPrayerAction(this.prayer);
  final Prayer prayer;

  @override
  GlobalState? reduce() {
    if (state.golbinRaid.run == null) return null;
    if (state.raidPrayerBlocker(prayer) != null) return null;
    return state.toggleRaidPrayer(prayer);
  }
}

class DeactivateRaidPrayersAction extends _RaidAction {
  @override
  GlobalState? reduce() =>
      state.golbinRaid.run == null ? null : state.deactivateRaidPrayers();
}

class RestoreRaidPrayersAction extends _RaidAction {
  @override
  GlobalState? reduce() =>
      state.golbinRaid.run == null ? null : state.restoreRaidPrayers();
}

class SetRaidAttackSpellAction extends _RaidAction {
  SetRaidAttackSpellAction(this.spell);
  final AttackSpell spell;

  @override
  GlobalState reduce() => state.setRaidAttackSpell(spell);
}

/// Opens a Golbin Crate; [unlocked] holds the item it unlocked.
class OpenGolbinCrateAction extends _RaidAction {
  OpenGolbinCrateAction({super.random});

  Item? unlocked;

  @override
  GlobalState reduce() {
    final (next, item) = state.openGolbinCrate(random);
    unlocked = item;
    return next;
  }
}
