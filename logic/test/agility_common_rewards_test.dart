// Agility.actionRewards ends with Skill.addCommonRewards: like any skill
// action, an obstacle rolls the skill's rare drops and a mastery token.
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  test('an obstacle rolls a mastery token and rare drops', () {
    final cargoNet = testRegistries.agility.byId(
      const MelvorId('melvorF:CargoNet'),
    )!;
    var state = GlobalState.test(
      testRegistries,
    ).addCurrency(Currency.gp, cargoNet.currencyCosts.gpCost);
    state = state.buildAgilityObstacle(0, cargoNet.id);
    state = state.startAgilityCourse(random: Random(0), realm: Realm.melvor)!;
    final activity = state.activeActivity! as AgilityActivity;

    final builder = StateUpdateBuilder(state);
    // Every roll succeeds.
    consumeTicks(builder, activity.totalTicks, random: FixedRandom(0));
    final inventory = builder.state.inventory;

    final token = testRegistries.items.byId(
      const MelvorId('melvorF:Mastery_Token_Agility'),
    );
    expect(inventory.countOfItem(token), 1);
    final ring = testRegistries.items.byId(
      const MelvorId('melvorD:Gold_Topaz_Ring'),
    );
    expect(inventory.countOfItem(ring), 1);
  });
}
