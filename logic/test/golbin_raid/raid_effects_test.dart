import 'dart:math';

import 'package:logic/logic.dart';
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
}
