import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// The player's combat stats and max HP are worked out once per set of
/// inputs and reused, so a fight does not rebuild them for every attack.
/// Every input that changes the result must make new inputs: in debug
/// builds a reused result is checked against a fresh one.
void main() {
  late Registries abyss;
  // Echoes of Woe: +10 minHitBasedOnMaxHit while dealing Abyssal damage.
  const echoesOfWoe = MelvorId('melvorItA:Echoes_of_Woe');
  const abyssal = ConditionContext(playerDamageType: DamageType.abyssal);
  const normal = ConditionContext(playerDamageType: DamageType.normal);

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  group('liveInputs', () {
    test('tell apart contexts in which a condition holds or not', () {
      final state = GlobalState.test(
        abyss,
        shop: ShopState(purchaseCounts: {echoesOfWoe: 1}),
      );
      LiveModifierInputs live(ConditionContext context) => state
          .createCombatModifierProvider(conditionContext: context)
          .liveInputs;
      expect(live(abyssal), live(abyssal));
      expect(live(normal), live(normal));
      expect(live(abyssal), isNot(live(normal)));
    });

    test('are empty without conditions or harmful obstacles', () {
      final live = GlobalState.test(
        testRegistries,
      ).createCombatModifierProvider(conditionContext: abyssal).liveInputs;
      expect(live.conditionsHeld, isEmpty);
      expect(live.obstacleMasteryLevels, isEmpty);
    });
  });

  test('a provider in another context shares the same values', () {
    final state = GlobalState.test(
      abyss,
      shop: ShopState(purchaseCounts: {echoesOfWoe: 1}),
    );
    final outside = state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final inFight = state.withCombatConditions(outside, abyssal);
    expect(identical(inFight.sharedValues, outside.sharedValues), isTrue);
    expect(outside.minHitBasedOnMaxHit, 0);
    expect(inFight.minHitBasedOnMaxHit, 10);
  });

  group('PlayerCombatStats.fromState', () {
    test('reuses the stats for the same inputs', () {
      final state = GlobalState.test(testRegistries);
      final first = PlayerCombatStats.fromState(
        state,
        conditionContext: ConditionContext.empty,
      );
      final second = PlayerCombatStats.fromState(
        state,
        conditionContext: ConditionContext.empty,
      );
      expect(identical(first, second), isTrue);
    });

    test('works out new stats when a condition changes', () {
      final state = GlobalState.test(
        abyss,
        shop: ShopState(purchaseCounts: {echoesOfWoe: 1}),
        skillStates: const {
          Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      int minHit(ConditionContext context) =>
          PlayerCombatStats.fromState(state, conditionContext: context).minHit;
      final without = minHit(normal);
      final withRelic = minHit(abyssal);
      expect(withRelic, greaterThan(without));
      expect(minHit(normal), without);
      expect(minHit(abyssal), withRelic);
    });

    test('works out new stats when a level changes', () {
      final low = GlobalState.test(testRegistries);
      final high = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      int accuracy(GlobalState state) => PlayerCombatStats.fromState(
        state,
        conditionContext: ConditionContext.empty,
      ).accuracy;
      final before = accuracy(low);
      expect(accuracy(high), greaterThan(before));
      expect(accuracy(low), before);
    });

    test('reads HP while a modifier scales stats by it', () {
      // The same ring object, so the providers share their values.
      final ring = Item.test(
        'Adaptive Ring',
        gp: 0,
        modifiers: const ModifierDataSet([
          ModifierData(
            name: 'globalEvasionHPScaling',
            entries: [ModifierEntry(value: 1.75)],
          ),
        ]),
      );
      final full = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: ring},
        ),
      );
      final half = full.copyWith(health: const HealthState(lostHp: 495));
      int evasion(GlobalState state) => PlayerCombatStats.fromState(
        state,
        conditionContext: ConditionContext.empty,
      ).meleeEvasion;
      final atFull = evasion(full);
      expect(evasion(half), lessThan(atFull));
      expect(evasion(full), atFull);
    });
  });

  group('maxPlayerHpFrom', () {
    test('matches maxPlayerHp and follows the Hitpoints level', () {
      final low = GlobalState.test(testRegistries);
      final high = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      int maxHp(GlobalState state) => state.maxPlayerHpFrom(
        state.createCombatModifierProvider(
          conditionContext: ConditionContext.empty,
        ),
      );
      expect(maxHp(low), low.maxPlayerHp);
      expect(maxHp(high), 990);
      expect(maxHp(low), low.maxPlayerHp);
    });
  });
}
