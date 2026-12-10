import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show ApplicatorTrigger;
import 'package:test/test.dart';

import 'test_helper.dart';

// Monster.combatEffects (monsters.js) are merged into the enemy's
// applicators (Enemy.mergeEffectApplicators, enemy.js) alongside its
// passives'. The Griffin applies Slayer End of Turn Current Healing at the
// start of each fight.
void main() {
  setUpAll(loadTestRegistries);

  const healing = MelvorId('melvorD:SlayerEndOfTurnCurrentHealing');

  test('parses a monster combatEffects', () {
    final griffin = testRegistries.combatAction('Griffin');
    expect(griffin.combatEffects, hasLength(1));
    expect(
      griffin.combatEffects.single.appliesWhen,
      ApplicatorTrigger.startOfFight,
    );
    expect(testRegistries.combatAction('Chicken').combatEffects, isEmpty);
  });

  test('the Griffin applies its effect when the fight starts', () {
    final griffin = testRegistries.combatAction('Griffin');
    final builder = StateUpdateBuilder(
      // The High Lands need Slayer 60 and a Magical Ring.
      GlobalState.test(
        testRegistries,
        skillStates: {
          Skill.slayer: SkillState(xp: startXpForLevel(60), masteryPoolXp: 0),
        },
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.ring: testItems.byId(
              const MelvorId('melvorF:Magical_Ring'),
            ),
          },
        ),
      ).startAction(griffin, random: Random(0)),
    );
    consumeTicks(
      builder,
      builder.state.combatProgress!.spawnTicksRemaining!,
      random: Random(0),
    );
    expect(builder.state.combatProgress!.effects.monster[healing], isNotNull);
  });
}
