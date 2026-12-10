import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Monsters with `attackType: random` roll melee, ranged or magic each
/// spawn and keep it for the fight (enemy.js Enemy.computeAttackType).
void main() {
  setUpAll(loadTestRegistries);

  CombatAction monster(String id) =>
      testRegistries.combat.monsterById(MelvorId(id));

  GlobalState spawning(CombatAction action) => GlobalState.test(
    testRegistries,
    activeActivity: CombatActivity(
      context: MonsterCombatContext(monsterId: action.id.localId),
      progress: const CombatProgressState(
        monsterHp: 0,
        playerAttackTicksRemaining: 100,
        monsterAttackTicksRemaining: 100,
        spawnTicksRemaining: 1,
      ),
      progressTicks: 0,
      totalTicks: 24,
    ),
  );

  test('a random monster rolls each of the three styles', () {
    final bane = monster('melvorF:Bane');
    expect(bane.attackType, AttackType.random);
    final random = Random(3);
    final rolled = {for (var i = 0; i < 50; i++) bane.rollAttackType(random)};
    expect(rolled, {AttackType.melee, AttackType.ranged, AttackType.magic});
    expect(bane.attackTypeFor(AttackType.magic), AttackType.magic);
    expect(bane.attackTypeFor(null), AttackType.melee);
  });

  test('a monster with a fixed attack type rolls nothing', () {
    final chicken = monster('melvorD:Chicken');
    expect(chicken.rollAttackType(Random(0)), isNull);
    expect(chicken.attackTypeFor(AttackType.magic), chicken.attackType);
  });

  test('stats are computed and cached per rolled attack type', () {
    final bane = monster('melvorF:Bane');
    final melee = MonsterCombatStats.fromAction(
      bane,
      rolled: AttackType.melee,
      numberMultiplier: 10,
    );
    final magic = MonsterCombatStats.fromAction(
      bane,
      rolled: AttackType.magic,
      numberMultiplier: 10,
    );
    expect(
      MonsterCombatStats.fromAction(bane, numberMultiplier: 10),
      same(melee),
    );
    expect(
      MonsterCombatStats.fromAction(
        bane,
        rolled: AttackType.magic,
        numberMultiplier: 10,
      ),
      same(magic),
    );
    // Bane's magicDamageBonus is lower than its melee strength.
    expect(magic.maxHit, lessThan(melee.maxHit));
  });

  test('the monster rolls its attack type when it spawns', () {
    final bane = monster('melvorF:Bane');
    final builder = StateUpdateBuilder(spawning(bane));
    consumeTicks(builder, 1, random: Random(7));
    final rolled = builder.state.combatProgress!.rolledAttackType;
    expect(rolled, bane.rollAttackType(Random(7)));

    // The roll drives the fight's condition context.
    final context = builder.state.buildCombatConditionContext(
      enemyAction: bane,
      enemyCurrentHp: 1,
    );
    expect(context.enemyAttackType, rolled!.combatType);
  });

  test('the rolled attack type survives a save', () {
    const progress = CombatProgressState(
      monsterHp: 10,
      playerAttackTicksRemaining: 1,
      monsterAttackTicksRemaining: 2,
      rolledAttackType: AttackType.ranged,
    );
    final json = progress.toJson();
    expect(json['rolledAttackType'], 'ranged');
    expect(
      CombatProgressState.fromJson(json).rolledAttackType,
      AttackType.ranged,
    );
    expect(
      const CombatProgressState(
        monsterHp: 10,
        playerAttackTicksRemaining: 1,
        monsterAttackTicksRemaining: 2,
      ).toJson().containsKey('rolledAttackType'),
      isFalse,
    );
  });
}
