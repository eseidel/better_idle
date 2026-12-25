import 'package:logic/src/action_state.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/summoning_state.dart';
import 'package:logic/src/types/inventory.dart';

/// A save with everything on screen, for benchmarks and screenshots through
/// `package:logic/testing.dart`: high skill levels, every starting plot,
/// every action's mastery at 40, full mastery pools, every familiar's marks,
/// and 500 of every item.
GlobalState lateGameState(Registries registries) {
  final state = GlobalState.empty(registries);
  var inventory = state.inventory;
  for (final item in registries.items.all) {
    inventory = inventory.adding(ItemStack(item, count: 500));
  }
  return state.copyWith(
    inventory: inventory,
    skillStates: {
      for (final skill in Skill.values)
        skill: SkillState(
          xp: startXpForLevel(baseSkillLevelCap),
          masteryPoolXp: maxMasteryPoolXpForSkill(registries, skill).toDouble(),
        ),
    },
    actionStates: {
      for (final action in registries.allActions)
        action.id: ActionState(masteryXp: startXpForLevel(40)),
    },
    summoning: SummoningState(
      marks: {
        for (final familiar in registries.summoning.actions)
          familiar.productId: markLevelThresholds.last,
      },
    ),
    currencies: {for (final currency in Currency.values) currency: 1000000000},
  );
}
