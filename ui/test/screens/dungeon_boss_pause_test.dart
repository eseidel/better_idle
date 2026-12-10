import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('a dungeon paused before a boss resumes with one tap', (t) async {
    final mist = t.registries.dungeons.byId(
      const MelvorId('melvorF:Into_the_Mist'),
    );
    final monsterIds = t.registries.combat.rollMonsterIds(
      mist.monsterIds,
      Random(0),
    );
    CombatAction monster(MelvorId id) =>
        t.registries.actionById(ActionId(Skill.combat.id, id)) as CombatAction;
    final bossIndex = monsterIds.indexWhere((id) => monster(id).isBoss);
    final boss = monster(monsterIds[bossIndex]);

    // Spawn the boss: the run pauses.
    final builder = StateUpdateBuilder(
      GlobalState.test(
        t.registries,
        activeActivity: CombatActivity(
          context: SequenceCombatContext(
            sequenceType: SequenceType.dungeon,
            sequenceId: mist.id,
            currentMonsterIndex: bossIndex,
            monsterIds: monsterIds,
          ),
          progress: const CombatProgressState(
            monsterHp: 0,
            playerAttackTicksRemaining: 24,
            monsterAttackTicksRemaining: 24,
            spawnTicksRemaining: 1,
          ),
          progressTicks: 0,
          totalTicks: 1,
        ),
      ),
    );
    consumeTicks(builder, 1, random: Random(0));
    expect(builder.state.combatProgress!.paused, isTrue);

    await t.pumpRoute('/combat', builder.build());
    await t.tap(find.text('Fight ${boss.name}'));

    expect(t.store.state.combatProgress!.paused, isFalse);
    expect(find.text('Fight ${boss.name}'), findsNothing);
  });
}
