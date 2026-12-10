import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Item item(String id) => testItems.byId(MelvorId(id));
  const wolf = 'melvorF:Summoning_Familiar_Wolf';
  const ent = 'melvorF:Summoning_Familiar_Ent';

  GlobalState withTablet(String? tabletId, {int charges = 100}) =>
      GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            if (tabletId != null) EquipmentSlot.summon1: item(tabletId),
          },
          summonCounts: {if (tabletId != null) EquipmentSlot.summon1: charges},
        ),
      );

  group('familiar stats', () {
    test('the summoning max hit is scaled by the number multiplier', () {
      int maxHit(String id, int numberMultiplier) =>
          item(id).equipmentStats.summoningMaxHitFor(
            DamageType.normal,
            numberMultiplier: numberMultiplier,
          );
      // Character.adjustSummoningMaxHit: round(5.9 * numberMultiplier).
      expect(maxHit(wolf, 10), 59);
      expect(maxHit(wolf, 100), 590);
      expect(maxHit(ent, 10), 0);
    });

    test('only combat familiars attack', () {
      expect(withTablet(wolf).hasAttackingFamiliar, isTrue);
      expect(withTablet(ent).hasAttackingFamiliar, isFalse);
      expect(withTablet(null).hasAttackingFamiliar, isFalse);
    });

    // Player.computeSummonMaxHit: applyModifier(maxHit, summoningMaxHit).
    test('summoningMaxHit scales the max hit', () {
      final state = withTablet(wolf);
      expect(state.familiarMaxHit(StubModifierProvider()), 59);
      expect(
        state.familiarMaxHit(StubModifierProvider({'summoningMaxHit': 50})),
        88,
      );
    });

    // Player.summonAttackInterval: 3000 * (1 + pct/100) + flat, >= 250 ms.
    test('the attack interval', () {
      final state = withTablet(wolf);
      expect(state.familiarAttackTicks(StubModifierProvider()), 30);
      expect(
        state.familiarAttackTicks(
          StubModifierProvider({'summoningAttackInterval': -10}),
        ),
        27,
      );
      expect(
        state.familiarAttackTicks(
          StubModifierProvider({'flatSummoningAttackInterval': -500}),
        ),
        25,
      );
      expect(
        state.familiarAttackTicks(
          StubModifierProvider({'flatSummoningAttackInterval': -5000}),
        ),
        3,
      );
    });
  });

  group('familiars in combat', () {
    StateUpdateBuilder fight(GlobalState state, {required int ticks}) {
      final started = state.startAction(
        testRegistries.combatAction('Plant'),
        random: Random(0),
      );
      final builder = StateUpdateBuilder(started);
      consumeTicks(builder, ticks, random: Random(0));
      return builder;
    }

    int chargesLeft(GlobalState state) =>
        state.equipment.summonCounts[EquipmentSlot.summon1] ?? 0;

    test('a combat familiar spends a charge per attack, every 3 s', () {
      final builder = fight(withTablet(wolf), ticks: 600);
      final used = 100 - chargesLeft(builder.state);
      // 60 s of fighting, with respawn pauses: at most 20 familiar attacks.
      expect(used, inInclusiveRange(1, 20));
      expect(
        builder.build().statistics.generalStat(
          GeneralStat.summoningTabletsUsed,
        ),
        used,
      );
      expect(builder.state.skillState(Skill.summoning).xp, greaterThan(0));
    });

    test('a skilling familiar spends nothing in combat', () {
      final builder = fight(withTablet(ent), ticks: 600);
      expect(chargesLeft(builder.state), 100);
    });

    test('the familiar timer is saved with the fight', () {
      final builder = fight(withTablet(wolf), ticks: 200);
      CombatProgressState progress() =>
          (builder.state.activeActivity! as CombatActivity).progress;
      // The timer stops while the next monster spawns and restarts on its
      // first tick, so step until it runs (at most one respawn, 3 s).
      final random = Random(1);
      for (
        var i = 0;
        i < 40 && progress().summonAttackTicksRemaining == null;
        i++
      ) {
        consumeTicks(builder, 1, random: random);
      }
      final json = progress().toJson();
      final ticks = progress().summonAttackTicksRemaining;
      expect(ticks, isNotNull);
      expect(
        CombatProgressState.fromJson(json).summonAttackTicksRemaining,
        ticks,
      );
    });
  });
}
