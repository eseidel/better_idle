import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: agility.js `getXPModifier`, `getMasteryXPModifier` and
// `getCurrencyModifier`, which add to a negative obstacle's rewards and, for
// currency, to every obstacle's per active obstacle.
void main() {
  late AgilityObstacle negative;
  late AgilityObstacle positive;

  setUpAll(() async {
    await loadTestRegistries();
    final probe = GlobalState.test(testRegistries);
    bool isNegative(AgilityObstacle o) => probe.hasNegativeModifiers(o);
    final withGold = testRegistries.agility.obstacles.where(
      (o) => o.currencyRewards.isNotEmpty,
    );
    negative = withGold.firstWhere(isNegative);
    positive = withGold.firstWhere((o) => !isNegative(o));
  });

  /// A state with [built] obstacles built from the first slot, wearing a ring.
  GlobalState stateWith(
    String modifier,
    num value, {
    int built = 1,
    AgilityObstacle? obstacle,
  }) {
    final slots = {
      for (var i = 0; i < built; i++) i: (obstacle ?? negative).id,
    };
    return GlobalState.test(
      testRegistries,
      equipment: ringWithModifier(modifier, value),
    ).copyWith(
      agility: AgilityState(
        courses: {Realm.melvor: AgilityCourseState(obstacles: slots)},
      ),
    );
  }

  ModifierAccessors providerFor(GlobalState state, AgilityObstacle obstacle) =>
      state.createActionModifierProvider(
        obstacle,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );

  int gain(GlobalState state, AgilityObstacle o) =>
      providerFor(state, o).currencyGain(
        skillId: Skill.agility.id,
        actionId: o.id.localId,
        currency: o.currencyRewards.first.currency,
      );

  test('negative obstacles are told apart by their harmful modifiers', () {
    final state = GlobalState.test(testRegistries);
    expect(state.hasNegativeModifiers(negative), isTrue);
    expect(state.hasNegativeModifiers(positive), isFalse);
  });

  test('xpFromNegativeObstacles raises XP of negative obstacles only', () {
    final state = stateWith('xpFromNegativeObstacles', 25);
    int xp(GlobalState s, AgilityObstacle o) =>
        providerFor(s, o).skillXP(skillId: Skill.agility.id);
    // The built obstacle's own modifiers are part of the baseline.
    final base = stateWith('xpFromNegativeObstacles', 0);
    expect(xp(state, negative) - xp(base, negative), 25);
    expect(xp(state, positive), xp(base, positive));
  });

  test('masteryXPFromNegativeObstacles raises their mastery XP', () {
    final state = stateWith('masteryXPFromNegativeObstacles', 40);
    int mastery(GlobalState s, AgilityObstacle o) =>
        providerFor(s, o).masteryXP(skillId: Skill.agility.id).round();
    final base = stateWith('masteryXPFromNegativeObstacles', 0);
    expect(mastery(state, negative) - mastery(base, negative), 40);
    expect(mastery(state, positive), mastery(base, positive));
  });

  test('currencyGainFromNegativeObstacles raises their currency', () {
    final state = stateWith('currencyGainFromNegativeObstacles', 30);
    final base = stateWith('currencyGainFromNegativeObstacles', 0);
    expect(gain(state, negative) - gain(base, negative), 30);
    expect(gain(state, positive), gain(base, positive));
  });

  test('currencyGainFromAgilityPerActiveObstacle scales with the course', () {
    final state = stateWith(
      'currencyGainFromAgilityPerActiveObstacle',
      2,
      built: 3,
      obstacle: positive,
    );
    final base = stateWith(
      'currencyGainFromAgilityPerActiveObstacle',
      0,
      built: 3,
      obstacle: positive,
    );
    expect(gain(state, positive) - gain(base, positive), 6);
  });
}
