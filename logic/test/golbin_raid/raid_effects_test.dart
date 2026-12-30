import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/golbin_raid/raid_round.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  const poison = MelvorId('melvorD:Poison');

  GlobalState newRaid(int seed) => GlobalState.test(
    testRegistries,
  ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(seed));

  RaidRun runOf(GlobalState state) => state.golbinRaid.run!;

  /// Advances one tick at a time, passing on item offers between waves,
  /// until [done] or [limit] ticks pass.
  GlobalState advanceUntil(
    GlobalState state,
    Random random,
    bool Function(GlobalState state) done, {
    int limit = 20000,
  }) {
    var current = state;
    for (var i = 0; i < limit; i++) {
      final run = current.golbinRaid.run;
      if (run == null) break;
      if (done(current)) break;
      current = run.isChoosing
          ? current.skipRaidOffer()
          : current.advanceRaid(1, random);
    }
    return current;
  }

  bool hasEffect(CombatantEffects effects, MelvorId id) =>
      effects.effects.any((effect) => effect.effectId == id);

  /// A raid wearing the Poison Virulence Ring, advanced until [done], with
  /// the random it ran with; tries seeds until one gets there.
  (GlobalState, Random) ringRaidUntil(bool Function(RaidRun run) done) {
    final ring = testRegistries.items.byName('Poison Virulence Ring');
    for (var seed = 0; seed < 50; seed++) {
      final start = newRaid(seed);
      final withRing = start.copyWith(
        golbinRaid: start.golbinRaid.withRun(
          runOf(start).copyWith(player: runOf(start).player.equip(ring)),
        ),
      );
      final random = Random(seed);
      final state = advanceUntil(
        withRing,
        random,
        (state) => done(runOf(state)),
      );
      final run = state.golbinRaid.run;
      if (run != null && done(run)) return (state, random);
    }
    throw StateError('no seed reached the state');
  }

  // RaidManager.spawnEnemy: a golbin's StartOfFight applicators (Nerf This
  // Guy) run as it spawns, like any monster passive.
  test("a golbin's start-of-fight passive applies as it spawns", () {
    const nerf = MelvorId('melvorD:NerfThisGuy');
    for (var seed = 0; seed < 400; seed++) {
      final random = Random(seed);
      final state = advanceUntil(
        newRaid(seed),
        random,
        (state) => runOf(state).phase is RaidFighting,
      );
      final run = runOf(state);
      final fight = run.phase;
      if (fight is! RaidFighting || !fight.golbin.passiveIds.contains(nerf)) {
        continue;
      }
      expect(run.effects.isEmpty, isFalse);
      return;
    }
    fail('no seed spawned a Nerf This Guy golbin');
  });

  // Player.computeEffectApplicators: raid gear's applicators apply as the
  // main game's do; the Poison Virulence Ring poisons on 20% of hits.
  test('raid gear applies its effects, and poison ticks the golbin', () {
    // A poisoned golbin whose poison fires before either attack.
    bool poisonFiresNext(RaidRun run) {
      final fight = run.phase;
      final timer = run.effects.ticksUntilNextTimer;
      return fight is RaidFighting &&
          hasEffect(run.effects.monster, poison) &&
          timer != null &&
          timer < min(fight.playerTicks, fight.golbinTicks);
    }

    final (poisoned, random) = ringRaidUntil(poisonFiresNext);
    final run = runOf(poisoned);

    // The poison's timer is an event of its own: the golbin loses hit
    // points when it fires, between attacks.
    final fight = run.phase as RaidFighting;
    final after = poisoned.advanceRaid(
      run.effects.ticksUntilNextTimer!,
      random,
    );
    final next = runOf(after).phase as RaidFighting;
    expect(next.golbinHp, lessThan(fight.golbinHp));
    expect(next.playerTicks, lessThan(fight.playerTicks));

    // Effects save with the run.
    final loaded = RaidRun.fromJson(testRegistries.items, run.toJson());
    expect(loaded.effects, run.effects);
  });

  test("a golbin's effects die with it; the player's carry on", () {
    final (poisoned, random) = ringRaidUntil(
      (run) => hasEffect(run.effects.monster, poison),
    );
    final kills = runOf(poisoned).kills;
    final killed = advanceUntil(
      poisoned,
      random,
      (state) => runOf(state).kills > kills,
    );
    expect(runOf(killed).kills, greaterThan(kills));
    expect(runOf(killed).effects.monster.isEmpty, isTrue);
  });

  // Character.checkEffectApplicatorCondition: an applicator's modifier
  // condition reads the raid fight, as it reads the main game's.
  test('applicator modifier conditions read the raid fight', () {
    final random = Random(0);
    final state = advanceUntil(
      newRaid(0),
      random,
      (state) => runOf(state).phase is RaidFighting,
    );
    final run = runOf(state);
    final fight = run.phase as RaidFighting;
    final round = RaidRound(
      state,
      run,
      fight.golbin,
      golbinHp: fight.golbinHp,
      random: random,
    );
    EffectApplicator burnWhen(ModifierCondition condition) => EffectApplicator(
      selection: const SingleEffect(MelvorId('melvorD:Burn')),
      condition: ModifierApplicatorCondition(condition),
    );
    // The player fights with its own combat type against the golbin's.
    final playerType = burnWhen(
      CombatTypeCondition(
        character: ConditionCharacter.player,
        thisAttackType: run.player.combatType,
        targetAttackType: fight.golbin.attackType.combatType,
      ),
    );
    round.battle.processApplicator(CombatSide.player, playerType);
    expect(round.battle.state.monster.isEmpty, isFalse);

    // The golbin's conditions see it as `Player`: at full HP it is not
    // below half.
    final golbinHurt = burnWhen(
      const HitpointsCondition(
        character: ConditionCharacter.player,
        operator: ComparisonOperator.lessThan,
        value: 50,
      ),
    );
    round.battle.processApplicator(CombatSide.monster, golbinHurt);
    expect(round.battle.state.player.isEmpty, isTrue);
  });

  test("a raid item's conditional modifiers count while they hold", () {
    final state = advanceUntil(
      newRaid(0),
      Random(0),
      (state) => runOf(state).phase is RaidFighting,
    );
    // -20% damage below full hitpoints.
    final sword = testRegistries.items.byName('Ancient Sword');
    final full = runOf(state);
    final run = full.copyWith(
      player: full.player.equip(sword).withHealth(const HealthState.full()),
    );
    num damage(RaidRun run) =>
        state.raidModifiersFor(run).damageDealtToAllMonsters;
    final hurt = run.copyWith(
      player: run.player.withHealth(const HealthState.full().takeDamage(1)),
    );
    expect(damage(hurt), damage(run) - 20);
    expect(state.raidPlayerMaxHp(hurt), state.raidPlayerMaxHp(run));
    // Between fights there is nothing for a condition to read.
    expect(damage(hurt.copyWith(phase: const RaidSpawning(5))), damage(run));
  });

  test('raidConditionContext reads both sides of the fight', () {
    final state = advanceUntil(
      newRaid(0),
      Random(0),
      (state) => runOf(state).phase is RaidFighting,
    );
    final run = runOf(state);
    final golbin = (run.phase as RaidFighting).golbin;
    final context = raidConditionContext(
      state,
      run,
      golbin,
      playerHp: 30,
      playerMaxHp: 120,
      golbinHp: 50,
      golbinMaxHp: 100,
    );
    expect(context.playerHpPercent, 25);
    expect(context.enemyHpPercent, 50);
    expect(context.playerAttackType, run.player.combatType);
    expect(context.enemyAttackType, golbin.attackType.combatType);
    expect(context.isFightingBoss, golbin.isBoss);
    expect(context.mirrored.playerHpPercent, 50);
  });
}
