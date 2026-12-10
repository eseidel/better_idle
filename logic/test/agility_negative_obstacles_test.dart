import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// agility.js: an obstacle with a harmful modifier (hasNegativeModifiers,
// `modifier.isNegative`) earns xpFromNegativeObstacles (getXPModifier),
// masteryXPFromNegativeObstacles (getMasteryXPModifier) and
// currencyGainFromNegativeObstacles (getCurrencyModifier); every obstacle
// earns currencyGainFromAgilityPerActiveObstacle per active obstacle.
void main() {
  setUpAll(loadTestRegistries);

  AgilityObstacle obstacle(String localId) =>
      testRegistries.agility.byId(MelvorId('melvorF:$localId'))!;

  test('an obstacle has negatives when a modifier hurts its holder', () {
    final state = GlobalState.test(testRegistries);
    // skillXP -4 for Agility hurts.
    expect(state.hasNegativeModifiers(obstacle('PitJump')), isTrue);
    // skillInterval -4 for Firemaking helps.
    expect(state.hasNegativeModifiers(obstacle('MonkeyBars')), isFalse);
    expect(state.hasNegativeModifiers(obstacle('CargoNet')), isFalse);
  });

  GlobalState withRing(Map<String, num> modifiers) => GlobalState.test(
    testRegistries,
    equipment: Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {
        EquipmentSlot.ring: Item.test(
          'Agility Ring',
          gp: 0,
          modifiers: ModifierDataSet([
            for (final entry in modifiers.entries)
              ModifierData(
                name: entry.key,
                entries: [ModifierEntry(value: entry.value)],
              ),
          ]),
        ),
      },
    ),
  );

  XpPerAction xp(GlobalState state, AgilityObstacle action) => xpPerAction(
    state,
    action,
    state.createActionModifierProvider(
      action,
      conditionContext: ConditionContext.empty,
      consumesOnType: null,
    ),
  );

  test('XP and mastery XP from negative obstacles', () {
    const mods = {
      'xpFromNegativeObstacles': 100,
      'masteryXPFromNegativeObstacles': 100,
    };
    final plain = GlobalState.test(testRegistries);
    final boosted = withRing(mods);
    final pitJump = obstacle('PitJump');
    final base = xp(plain, pitJump);
    final more = xp(boosted, pitJump);
    expect(more.xp, greaterThan(base.xp));
    expect(more.masteryXp, greaterThan(base.masteryXp));
    // Added once: Pit Jump's own -4% plus 100%.
    final plainPercent = skillXpModifierPercent(
      plain.createActionModifierProvider(
        pitJump,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      ),
      Skill.agility,
    );
    expect(more.xp, (pitJump.xp * (1 + (plainPercent + 100) / 100)).round());
    // An obstacle without negatives gets nothing.
    final cargoNet = obstacle('CargoNet');
    expect(xp(boosted, cargoNet).xp, xp(plain, cargoNet).xp);
    expect(xp(boosted, cargoNet).masteryXp, xp(plain, cargoNet).masteryXp);
  });

  /// GP from running a one-obstacle course of Cargo Net once.
  int cargoNetGp(Map<String, num> modifiers) {
    final cargoNet = obstacle('CargoNet');
    var state = withRing(
      modifiers,
    ).addCurrency(Currency.gp, cargoNet.currencyCosts.gpCost);
    state = state.buildAgilityObstacle(0, cargoNet.id);
    final gpBefore = state.gp;
    state = state.startAgilityCourse(random: Random(0), realm: Realm.melvor)!;
    final activity = state.activeActivity! as AgilityActivity;
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, activity.totalTicks, random: Random(0));
    return builder.state.gp - gpBefore;
  }

  test('currency per active obstacle, and only from negative obstacles', () {
    final base = cargoNetGp(const {});
    expect(base, greaterThan(0));
    // Cargo Net has no negatives.
    expect(cargoNetGp(const {'currencyGainFromNegativeObstacles': 100}), base);
    // One active obstacle: +50%. Cargo Net's own currencyGain (+3%) is in
    // base; the total percent is what scales its reward.
    // Added once, then rounded down (Skill.modifyCurrencyReward).
    final reward = obstacle('CargoNet').currencyRewards.single.amount;
    expect(
      cargoNetGp(const {'currencyGainFromAgilityPerActiveObstacle': 50}),
      (reward * (1 + 53 / 100)).floor(),
    );
    expect(
      cargoNetGp(const {'flatCurrencyGain': 7}),
      (reward * (1 + 3 / 100)).floor() + 7,
    );
  });
}
