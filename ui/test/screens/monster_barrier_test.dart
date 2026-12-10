import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

/// Fighting [monster] with [barrier] left.
GlobalState _fighting(UiTester t, CombatAction monster, {int barrier = 0}) =>
    t.state(
      activeActivity: CombatActivity(
        context: MonsterCombatContext(monsterId: monster.id.localId),
        progress: CombatProgressState(
          monsterHp: monster.maxHp(10),
          playerAttackTicksRemaining: 24,
          monsterAttackTicksRemaining: 24,
          monsterBarrier: barrier,
        ),
        progressTicks: 0,
        totalTicks: 24,
      ),
    );

void main() {
  const aod = {Expansion.atlasOfDiscovery};

  testScreen('a monster with barrier shows its barrier next to its HP', (
    t,
  ) async {
    final monster = t.registries.combat.monsterById(
      const MelvorId('melvorAoD:BlindWarrior'),
    );
    final state = _fighting(t, monster, barrier: 7);
    final max = state.enemyMaxBarrier(monster);
    expect(max, greaterThan(7));
    await t.pumpRoute('/combat', state);
    expect(find.text('Barrier: 7 / $max', skipOffstage: false), findsOneWidget);
  }, expansions: aod);

  testScreen('a monster without barrier shows no barrier', (t) async {
    final monster = t.registries.combat.monsters.firstWhere(
      (m) => !m.hasBarrier,
    );
    await t.pumpRoute('/combat', _fighting(t, monster));
    expect(find.textContaining('Barrier:', skipOffstage: false), findsNothing);
  });
}
