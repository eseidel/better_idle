import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Melvor: `CombatManager.spawnEnemy` pauses a `pauseOnBosses` dungeon when
/// a boss spawns; `resumeDungeon` starts the fight.
void main() {
  setUpAll(loadTestRegistries);

  late Dungeon mist;
  late int firstBossIndex;

  /// [dungeon]'s monsters, with its random placeholders rolled.
  List<MelvorId> monstersOf(Dungeon dungeon) =>
      testRegistries.combat.rollMonsterIds(dungeon.monsterIds, Random(0));

  CombatAction monster(MelvorId id) =>
      testRegistries.actionById(ActionId(Skill.combat.id, id)) as CombatAction;

  setUp(() {
    mist = testRegistries.dungeons.byId(
      MelvorId.fromJson('melvorF:Into_the_Mist'),
    );
    firstBossIndex = monstersOf(mist).indexWhere((id) => monster(id).isBoss);
  });

  /// A state in [dungeon] whose monster at [index] spawns in one tick.
  GlobalState aboutToSpawn(Dungeon dungeon, int index) {
    const highSkill = SkillState(xp: 13034431, masteryPoolXp: 0);
    return GlobalState.test(
      testRegistries,
      skillStates: const {
        Skill.hitpoints: highSkill,
        Skill.attack: highSkill,
        Skill.strength: highSkill,
        Skill.defence: highSkill,
      },
      activeActivity: CombatActivity(
        context: SequenceCombatContext(
          sequenceType: SequenceType.dungeon,
          sequenceId: dungeon.id,
          currentMonsterIndex: index,
          monsterIds: monstersOf(dungeon),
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
    );
  }

  GlobalState run(GlobalState state, int ticks, {int seed = 0}) {
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, ticks, random: Random(seed));
    return builder.build();
  }

  test('Into the Mist pauses on bosses; other dungeons do not', () {
    expect(mist.pauseOnBosses, isTrue);
    final others = testRegistries.dungeons.all.where((d) => d != mist);
    expect(others.where((d) => d.pauseOnBosses), isEmpty);
  });

  test('a boss spawns paused and no fight happens while paused', () {
    final boss = monster(monstersOf(mist)[firstBossIndex]);
    final paused = run(aboutToSpawn(mist, firstBossIndex), 1);
    final combat = paused.combatProgress!;
    expect(combat.paused, isTrue);
    expect(combat.isSpawning, isFalse);
    expect(combat.monsterHp, paused.enemyMaxHitpoints(boss));

    // An hour later the boss is untouched and the player unhurt.
    final later = run(paused, 36000);
    expect(later.combatProgress!.paused, isTrue);
    expect(later.combatProgress!.monsterHp, combat.monsterHp);
    expect(later.health.lostHp, paused.health.lostHp);
  });

  test('the pause survives a save', () {
    final paused = run(aboutToSpawn(mist, firstBossIndex), 1);
    final restored = GlobalState.fromJson(testRegistries, paused.toJson());
    expect(restored.combatProgress!.paused, isTrue);
  });

  test('resumeDungeon starts the fight', () {
    final paused = run(aboutToSpawn(mist, firstBossIndex), 1);
    final builder = StateUpdateBuilder(paused);
    resumeDungeon(builder, Random(0));
    final resumed = builder.build();
    expect(resumed.combatProgress!.paused, isFalse);

    // Now the fight runs: someone takes damage.
    final later = run(resumed, 600);
    final bossHurt =
        later.combatProgress?.monsterHp != resumed.combatProgress!.monsterHp;
    expect(bossHurt || later.health.lostHp > 0, isTrue);
  });

  test('resumeDungeon does nothing unless paused', () {
    final state = aboutToSpawn(mist, firstBossIndex);
    final builder = StateUpdateBuilder(state);
    resumeDungeon(builder, Random(0));
    expect(builder.build().combatProgress!.isSpawning, isTrue);
  });

  test('non-boss monsters in Into the Mist start fighting at once', () {
    final spawned = run(aboutToSpawn(mist, 0), 1);
    expect(spawned.combatProgress!.paused, isFalse);
  });

  test('bosses in other dungeons start fighting at once', () {
    final other = testRegistries.dungeons.all.firstWhere(
      (d) => !d.pauseOnBosses,
    );
    final last = other.monsterIds.length - 1;
    expect(monster(monstersOf(other)[last]).isBoss, isTrue);
    final spawned = run(aboutToSpawn(other, last), 1);
    expect(spawned.combatProgress!.paused, isFalse);
  });
}
