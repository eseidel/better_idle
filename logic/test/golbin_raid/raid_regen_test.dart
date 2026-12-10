import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// Raid golbins are Enemies, so they regenerate like any monster
/// (Enemy.regen, enemy.js), on the Character.hpRegenInterval timer that
/// Enemy.setStatsFromMonster starts as they spawn.
void main() {
  setUpAll(loadTestRegistries);

  const justAScratch = MelvorId('melvorD:JustAScratch');

  GlobalState newRaid(int seed) => GlobalState.test(
    testRegistries,
  ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(seed));

  RaidRun runOf(GlobalState state) => state.golbinRaid.run!;

  /// The first fight of a raid.
  GlobalState firstFight() {
    final random = Random(0);
    var state = newRaid(0);
    for (var i = 0; i < 2000 && runOf(state).phase is! RaidFighting; i++) {
      state = state.advanceRaid(1, random);
    }
    return state;
  }

  /// [state]'s fight against [golbin] at [golbinHp], its regen due in
  /// [regenTicks], neither side attacking for 50 ticks.
  GlobalState withFight(
    GlobalState state,
    Golbin golbin, {
    required int golbinHp,
    int regenTicks = 1,
    int buffered = 0,
  }) {
    final run = runOf(state);
    return state.copyWith(
      golbinRaid: state.golbinRaid.withRun(
        run.copyWith(
          phase: RaidFighting(
            golbin: golbin,
            golbinHp: golbinHp,
            playerTicks: 50,
            golbinTicks: 50,
            regen: MonsterRegenState(
              ticksRemaining: regenTicks,
              buffered: buffered,
            ),
          ),
        ),
      ),
    );
  }

  /// [golbin] with [passiveIds] and 1000 Hitpoints levels, so percent
  /// heals are large enough to see.
  Golbin golbinWith(Golbin golbin, List<MelvorId> passiveIds) => Golbin(
    name: golbin.name,
    levels: MonsterLevels(
      hitpoints: 1000,
      attack: golbin.levels.attack,
      strength: golbin.levels.strength,
      defense: golbin.levels.defense,
      ranged: golbin.levels.ranged,
      magic: golbin.levels.magic,
    ),
    attackType: golbin.attackType,
    isBoss: golbin.isBoss,
    passiveIds: passiveIds,
  );

  test('the regen timer starts as a golbin spawns', () {
    final fight = runOf(firstFight()).phase as RaidFighting;
    expect(
      fight.regen,
      MonsterRegenState(ticksRemaining: HpRegenParams.intervalTicks(0)),
    );
  });

  test('Just a Scratch heals the golbin 2.5% of max HP when due', () {
    final start = firstFight();
    final fight = runOf(start).phase as RaidFighting;
    final golbin = golbinWith(fight.golbin, const [justAScratch]);
    final maxHp = start.golbinMaxHp(runOf(start), golbin);
    final hp = maxHp ~/ 2;
    final heal = (2.5 * maxHp / 100).floor();
    expect(heal, greaterThan(0));
    final after = withFight(
      start,
      golbin,
      golbinHp: hp,
    ).advanceRaid(1, Random(0));
    final next = runOf(after).phase as RaidFighting;
    expect(next.golbinHp, hp + heal);
    expect(next.regen, const MonsterRegenState(ticksRemaining: 100));
    // No attack happened.
    expect(next.playerTicks, 49);
    expect(next.golbinTicks, 49);
  });

  test('the timer counts down between attacks', () {
    final start = firstFight();
    final fight = runOf(start).phase as RaidFighting;
    final golbin = golbinWith(fight.golbin, const [justAScratch]);
    final after = withFight(
      start,
      golbin,
      golbinHp: 10,
      regenTicks: 30,
    ).advanceRaid(20, Random(0));
    final next = runOf(after).phase as RaidFighting;
    expect(next.golbinHp, 10);
    expect(next.regen, const MonsterRegenState(ticksRemaining: 10));
  });

  test('a buffered regen is spent on the next regen', () {
    final start = firstFight();
    final fight = runOf(start).phase as RaidFighting;
    final golbin = golbinWith(fight.golbin, const []);
    final maxHp = start.golbinMaxHp(runOf(start), golbin);
    final after = withFight(
      start,
      golbin,
      golbinHp: maxHp - 7,
      buffered: 7,
    ).advanceRaid(1, Random(0));
    final next = runOf(after).phase as RaidFighting;
    expect(next.golbinHp, maxHp);
    expect(next.regen!.buffered, 0);
  });

  test('the regen state survives a save', () {
    final run = runOf(firstFight());
    final fight = run.phase as RaidFighting;
    final loaded = RaidRun.fromJson(testRegistries.items, run.toJson());
    expect((loaded.phase as RaidFighting).regen, fight.regen);
  });
}
