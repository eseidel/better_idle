import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Unholy prayers (Atlas of Discovery): usable with two unholy items worn,
/// and as strong as the Unholy Mark stacks on the enemy.
void main() {
  late Registries aod;

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  Prayer prayer(String id) => aod.prayers.byId(MelvorId(id));
  Item item(String id) => aod.items.byId(MelvorId(id));

  // Grudge: +2 minHitBasedOnMaxHit, -4 enemy evasion, unholy.
  Prayer grudge() => prayer('melvorAoD:Grudge');

  Equipment wearing(List<String> ids) {
    var equipment = const Equipment.empty();
    for (final id in ids) {
      final gear = item(id);
      equipment = equipment.equipGear(gear, gear.validSlots.first).$1;
    }
    return equipment;
  }

  const maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

  GlobalState stateWith(List<String> gear) => GlobalState.test(
    aod,
    equipment: wearing(gear),
    skillStates: const {
      Skill.prayer: maxed,
      Skill.hitpoints: maxed,
      Skill.attack: maxed,
      Skill.strength: maxed,
    },
    prayer: const PrayerState(points: 10000),
  );

  const twoUnholy = ['melvorAoD:Unholy_Amulet', 'melvorAoD:Unholy_Ring'];

  group('enabling (Player.canEnablePrayer)', () {
    test('needs two unholy items worn (allowUnholyPrayerUse >= 2)', () {
      expect(grudge().book, PrayerBook.unholy);
      expect(
        stateWith([]).prayerBlocker(grudge()),
        PrayerBlocker.needsUnholyGear,
      );
      expect(
        stateWith(['melvorAoD:Unholy_Amulet']).prayerBlocker(grudge()),
        PrayerBlocker.needsUnholyGear,
      );
      final ready = stateWith(twoUnholy);
      expect(ready.unholyPrayersAllowed, isTrue);
      expect(ready.prayerBlocker(grudge()), isNull);
      expect(ready.togglePrayer(grudge()).prayer.isActive(grudge().id), isTrue);
    });

    test('unholy and standard prayers do not mix', () {
      final state = stateWith(
        twoUnholy,
      ).togglePrayer(prayer('melvorF:Thick_Skin'));
      expect(state.prayerBlocker(grudge()), PrayerBlocker.mixedBooks);
    });
  });

  test('unholyPrayerPointPreservationChance preserves unholy costs only '
      '(Player.applyPreservationToPrayerCost)', () {
    final costs = PrayerCosts.fromModifiers(
      StubModifierProvider({
        'prayerPointPreservationChance': 10,
        'unholyPrayerPointPreservationChance': 5,
      }),
    );
    expect(costs.of(grudge()).preservationChance, 15);
    expect(costs.of(prayer('melvorF:Thick_Skin')).preservationChance, 10);
  });

  test('unholy prayers pay for every hit (Player.attack)', () {
    // A later hit of a multi-hit attack drains with unholyOnly.
    PrayerState drainLaterHit(Prayer prayer) =>
        PrayerState(points: 100, active: {prayer.id}).drain(
          PrayerTrigger.playerAttack,
          prayers: aod.prayers,
          costs: PrayerCosts.none,
          random: Random(0),
          unholyOnly: true,
        );
    expect(drainLaterHit(grudge()).points, 100 - grudge().pointsPerPlayer);
    expect(drainLaterHit(prayer('melvorF:Thick_Skin')).points, 100);
  });

  group('strength (Player.unholyPrayerMultiplier)', () {
    test('the Unholy Mark sets it to its stacks '
        '(Player.updateUnholyPrayerMultiplier)', () {
      const marked = CombatantEffects([
        ActiveEffect(
          effectId: MelvorId('melvorAoD:UnholyMark'),
          source: CombatSide.player,
          parameters: {'stacks': 3, 'maxStacks': 5},
        ),
      ]);
      expect(
        EffectContributions.of(marked, aod.combatEffects).prayerMultiplier,
        3,
      );
      expect(
        EffectContributions.of(
          CombatantEffects.none,
          aod.combatEffects,
        ).prayerMultiplier,
        0,
      );
    });

    test('scales only unholy prayers (Player.addPrayerModifiers)', () {
      expect(grudge().modifierMultiplier(3), 3);
      expect(prayer('melvorF:Thick_Skin').modifierMultiplier(3), 1);
    });

    test('an unholy prayer applies as many times as the enemy has marks', () {
      final start = stateWith(twoUnholy)
          .togglePrayer(grudge())
          .startAction(
            aod.combat.monsterById(const MelvorId('melvorD:Golbin')),
            random: Random(0),
          );
      expect(start.unholyPrayerMultiplier, 0);
      // Fight until a hit marks the Golbin (each unholy item applies a
      // mark on hit), up to 50 seconds.
      final builder = StateUpdateBuilder(start);
      var fighting = start;
      for (var i = 0; i < 50 && fighting.unholyPrayerMultiplier == 0; i++) {
        consumeTicks(builder, 10, random: Random(i));
        fighting = builder.build();
      }
      final marks = fighting.unholyPrayerMultiplier;
      expect(marks, greaterThan(0));
      final modifiers = fighting.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      expect(modifiers.getModifier('minHitBasedOnMaxHit'), 2 * marks);
      expect(
        fighting.enemyModifiers(ConditionContext.empty)('evasion'),
        -4 * marks,
      );
    });
  });
}
