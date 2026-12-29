// Golbin Raid's attacks follow the same rules as any fight (#963): Melvor's
// RaidPlayer and Golbin are a Player and an Enemy, so Character.attack's
// rules (protection prayers, dodge, critical hits, reflect, lifesteal, food
// preservation) apply to them unchanged.
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  RaidRun runOf(GlobalState state) => state.golbinRaid.run!;

  GlobalState withRun(GlobalState state, RaidRun run) =>
      state.copyWith(golbinRaid: state.golbinRaid.withRun(run));

  /// A raid on easy, advanced to its first fight, with [player] and
  /// [golbin] picks.
  GlobalState fight({
    List<RaidModifier> player = const [],
    List<RaidModifier> golbin = const [],
  }) {
    var state = GlobalState.test(
      testRegistries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(1));
    final random = Random(1);
    while (runOf(state).phase is! RaidFighting) {
      state = runOf(state).isChoosing
          ? state.skipRaidOffer()
          : state.advanceRaid(1, random);
    }
    return withRun(
      state,
      runOf(state).copyWith(playerModifiers: player, golbinModifiers: golbin),
    );
  }

  /// Runs [attacks] single attacks by one side in [state], each from the
  /// same start: the player at full health (less [playerLostHp]) and the
  /// golbin at [golbinHp] (its full health if null). [measure] reads each
  /// attack's outcome from the state before and after; returns the total.
  int attacksBy(
    GlobalState state,
    CombatSide side, {
    required int Function(GlobalState before, GlobalState after) measure,
    int attacks = 300,
    int playerLostHp = 0,
    int? golbinHp,
    ItemStack? food,
  }) {
    final random = Random(7);
    var total = 0;
    for (var i = 0; i < attacks; i++) {
      final run = runOf(state);
      final phase = run.phase as RaidFighting;
      var player = run.player.withHealth(HealthState(lostHp: playerLostHp));
      if (food != null) player = player.withFood(food);
      final before = withRun(
        state,
        run.copyWith(
          player: player,
          phase: phase.copyWith(
            golbinHp: golbinHp ?? state.golbinMaxHp(run, phase.golbin),
            playerTicks: side == CombatSide.player ? 1 : 1000,
            golbinTicks: side == CombatSide.monster ? 1 : 1000,
          ),
        ),
      );
      final after = before.advanceRaid(1, random);
      total += measure(before, after);
    }
    return total;
  }

  int playerDamageTaken(GlobalState before, GlobalState after) =>
      runOf(after).player.health.lostHp - runOf(before).player.health.lostHp;

  int golbinHpOf(GlobalState state) =>
      (runOf(state).phase as RaidFighting).golbinHp;

  int golbinDamageTaken(GlobalState before, GlobalState after) =>
      golbinHpOf(before) - golbinHpOf(after);

  int golbinAttackDamage(GlobalState state) =>
      attacksBy(state, CombatSide.monster, measure: playerDamageTaken);

  test('golbins hit the raid player without dodge or protection', () {
    expect(golbinAttackDamage(fight()), greaterThan(0));
  });

  // Golbin.modifyMaxHP scales the base by the difficulty, then
  // Character.modifyMaxHP adds flatMaxHitpoints and applies the summed
  // maxHitpoints percent.
  group('golbin max hit points', () {
    int maxHp(GlobalState state) {
      final run = runOf(state);
      return state.golbinMaxHp(run, (run.phase as RaidFighting).golbin);
    }

    test('flatMaxHitpoints adds 10 hit points a point', () {
      int withFlat(int flat) =>
          maxHp(fight(golbin: [RaidModifier('flatMaxHitpoints', flat)]));
      expect(withFlat(10) - withFlat(5), 50);
    });

    test('maxHitpoints picks add up rather than compound', () {
      const flat = RaidModifier('flatMaxHitpoints', 10);
      const double = RaidModifier('maxHitpoints', 100);
      final base = maxHp(fight(golbin: const [flat]));
      expect(
        maxHp(fight(golbin: const [flat, double, double])),
        closeTo(3 * base, 3),
      );
    });

    // Character.modifyMaxHP: at least 10 hit points.
    test('has at least 10 hit points', () {
      expect(
        maxHp(fight(golbin: const [RaidModifier('maxHitpoints', -99)])),
        10,
      );
    });

    test('the fight reads the same max hit points', () {
      final state = fight(golbin: const [RaidModifier('flatMaxHitpoints', 5)]);
      final run = runOf(state);
      final golbin = (run.phase as RaidFighting).golbin;
      expect(state.golbinStats(run, golbin).maxHitpoints, maxHp(state));
    });
  });

  // Character.computeHitchance via monsterHitChanceAgainstPlayer.
  test('dodgeChance dodges golbin attacks', () {
    final state = fight(player: const [RaidModifier('dodgeChance', 100)]);
    expect(golbinAttackDamage(state), 0);
  });

  test('protection prayers block golbin attacks', () {
    final state = fight(
      player: const [
        RaidModifier('meleeProtection', 100),
        RaidModifier('rangedProtection', 100),
        RaidModifier('magicProtection', 100),
      ],
    );
    expect(golbinAttackDamage(state), 0);
  });

  // Character.attack: a crit deals (150 + critMultiplier)% damage.
  test('golbins land critical hits', () {
    final base = golbinAttackDamage(fight());
    final crit = golbinAttackDamage(
      fight(
        golbin: const [
          RaidModifier('critChance', 100),
          RaidModifier('critMultiplier', 50),
        ],
      ),
    );
    expect(crit, greaterThan(1.6 * base));
  });

  test('the raid player lands critical hits', () {
    int damage(GlobalState state) => attacksBy(
      state,
      CombatSide.player,
      measure: golbinDamageTaken,
      golbinHp: 1000000,
    );
    final base = damage(fight());
    final crit = damage(
      fight(
        player: const [
          RaidModifier('critChance', 100),
          RaidModifier('critMultiplier', 50),
        ],
      ),
    );
    expect(base, greaterThan(0));
    expect(crit, greaterThan(1.6 * base));
  });

  // Character.attack: the defender reflects the first hit that lands.
  test('a golbin reflects damage onto the raid player', () {
    int reflected(GlobalState state) => attacksBy(
      state,
      CombatSide.player,
      measure: playerDamageTaken,
      golbinHp: 1000000,
      attacks: 50,
    );
    expect(reflected(fight()), 0);
    expect(
      reflected(fight(golbin: const [RaidModifier('flatReflectDamage', 1)])),
      greaterThan(0),
    );
  });

  // Character.attack reflects through applyDamageModifiers, so the golbin's
  // damageTakenBasedOnHP raises reflected damage as it does the player's hits.
  test('reflected damage grows with the hit points a golbin has lost', () {
    int reflected(List<RaidModifier> golbin) {
      final state = fight(
        player: const [RaidModifier('reflectDamage', 100)],
        // Enough hit points that they don't cap the damage.
        golbin: [const RaidModifier('flatMaxHitpoints', 10000), ...golbin],
      );
      final run = runOf(state);
      final maxHp = state.golbinMaxHp(run, (run.phase as RaidFighting).golbin);
      return attacksBy(
        state,
        CombatSide.monster,
        measure: golbinDamageTaken,
        golbinHp: maxHp ~/ 2,
      );
    }

    final base = reflected(const []);
    expect(base, greaterThan(0));
    expect(
      reflected(const [RaidModifier('damageTakenBasedOnHP', 1)]),
      greaterThan(1.2 * base),
    );
  });

  // Character.lifesteal: a golbin heals by its hit.
  test('a golbin heals by lifesteal', () {
    int healed(GlobalState state) => -attacksBy(
      state,
      CombatSide.monster,
      measure: golbinDamageTaken,
      golbinHp: 1,
    );
    expect(healed(fight()), 0);
    expect(
      healed(fight(golbin: const [RaidModifier('lifesteal', 100)])),
      greaterThan(0),
    );
  });

  // Character.getFlatAttackDamageBonus adds to every hit before the crit,
  // for both sides.
  test("a golbin's flat attack damage bonus adds to its hits", () {
    final base = golbinAttackDamage(fight());
    final bonus = golbinAttackDamage(
      fight(golbin: const [RaidModifier('damageBasedOnMaxHitpointsSelf', 50)]),
    );
    expect(base, greaterThan(0));
    expect(bonus, greaterThan(base));
  });

  test("the raid player's flat attack damage bonus adds to its hits", () {
    int damage(GlobalState state) => attacksBy(
      state,
      CombatSide.player,
      measure: golbinDamageTaken,
      golbinHp: 1000000,
    );
    final base = damage(fight());
    final bonus = damage(
      fight(player: const [RaidModifier('damageBasedOnMaxHitpointsSelf', 50)]),
    );
    expect(base, greaterThan(0));
    expect(bonus, greaterThan(base));
  });

  int prayerGained(GlobalState before, GlobalState after) =>
      runOf(after).player.prayer.points - runOf(before).player.prayer.points;

  // Player.damage: damageTakenAddedAsPrayerPoints, in tenths of a percent.
  test('damage taken in the raid adds prayer points', () {
    final state = fight(
      player: const [RaidModifier('damageTakenAddedAsPrayerPoints', 1000)],
    );
    final taken = golbinAttackDamage(state);
    expect(taken, greaterThan(0));
    expect(attacksBy(state, CombatSide.monster, measure: prayerGained), taken);
  });

  // Character.getDamageModifiers: damageTakenBasedOnHP adds a percent per
  // percent of hit points the target has lost.
  test("golbin hits gain the player's damageTakenBasedOnHP", () {
    int damage(GlobalState state) {
      // Without food, so auto-eat doesn't heal between hits.
      final run = runOf(state);
      final player = run.player;
      return attacksBy(
        withRun(
          state,
          run.copyWith(player: player.eating(player.food?.count ?? 0)),
        ),
        CombatSide.monster,
        measure: playerDamageTaken,
        playerLostHp: 50,
      );
    }

    final base = damage(fight());
    expect(base, greaterThan(0));
    // Half the player's 100 HP lost: +50%.
    expect(
      damage(fight(player: const [RaidModifier('damageTakenBasedOnHP', 1)])),
      greaterThan(1.3 * base),
    );
  });

  test("player hits gain the golbin's damageTakenBasedOnHP", () {
    int damage(GlobalState state) {
      final run = runOf(state);
      final golbin = (run.phase as RaidFighting).golbin;
      return attacksBy(
        state,
        CombatSide.player,
        measure: golbinDamageTaken,
        golbinHp: state.golbinMaxHp(run, golbin) ~/ 2,
      );
    }

    // Enough hit points that no hit kills it.
    const tough = RaidModifier('maxHitpoints', 10000);
    final base = damage(fight(golbin: const [tough]));
    expect(base, greaterThan(0));
    // Half the golbin's hit points lost: +50%.
    expect(
      damage(
        fight(golbin: const [tough, RaidModifier('damageTakenBasedOnHP', 1)]),
      ),
      greaterThan(1.3 * base),
    );
  });

  // Player.onBeingHit: flatPrayerPointsWhenHit for every hit taken.
  test('each golbin hit adds flatPrayerPointsWhenHit', () {
    int gained(GlobalState state) =>
        attacksBy(state, CombatSide.monster, measure: prayerGained);
    expect(gained(fight()), 0);
    expect(
      gained(fight(player: const [RaidModifier('flatPrayerPointsWhenHit', 3)])),
      greaterThan(0),
    );
  });

  // Player.regen: hpRegenWhenEnemyHasMoreEvasion while the golbin's average
  // evasion beats the player's.
  test('regeneration gains hpRegenWhenEnemyHasMoreEvasion', () {
    int healed(GlobalState state) {
      final run = runOf(state);
      final phase = run.phase as RaidFighting;
      final before = withRun(
        state,
        run.copyWith(
          player: run.player.withHealth(const HealthState(lostHp: 50)),
          phase: phase.copyWith(playerTicks: 100000, golbinTicks: 100000),
        ),
      );
      final after = before.advanceRaid(200, Random(1));
      return runOf(before).player.health.lostHp -
          runOf(after).player.health.lostHp;
    }

    const regen = RaidModifier('hpRegenWhenEnemyHasMoreEvasion', 900);
    const evasion = RaidModifier('evasion', 1000);
    final base = healed(fight(golbin: const [evasion]));
    expect(base, greaterThan(0));
    expect(
      healed(fight(player: const [regen], golbin: const [evasion])),
      10 * base,
    );
    // Not while the player evades more.
    expect(healed(fight(player: const [regen, evasion])), base);
  });

  // Player.eatFood: foodPreservationChance keeps the food eaten.
  test('auto-eat keeps food by foodPreservationChance', () {
    final shrimp = ItemStack(testRegistries.items.byName('Shrimp'), count: 1);
    int eaten(GlobalState state) {
      final maxHp = state.raidPlayerMaxHp(runOf(state));
      return attacksBy(
        state,
        CombatSide.monster,
        // Below the auto-eat threshold, so the player eats after the attack.
        playerLostHp: maxHp - 1,
        food: ItemStack(shrimp.item, count: 1000),
        attacks: 100,
        measure: (before, after) =>
            runOf(before).player.food!.count -
            (runOf(after).player.food?.count ?? 0),
      );
    }

    final base = eaten(fight());
    expect(base, greaterThan(0));
    final kept = eaten(
      fight(player: const [RaidModifier('foodPreservationChance', 80)]),
    );
    expect(kept, lessThan(base / 2));
  });
  // Player.autoEat eats every bite it needs with one Player.eatFood
  // (quantity), which rolls foodPreservationChance once for all of them.
  test('auto-eat keeps all of its food or none of it', () {
    final shrimp = testRegistries.items.byName('Shrimp');
    final state = fight(
      player: const [
        RaidModifier('foodPreservationChance', 50),
        // Shrimp then heals a few HP, so an auto-eat takes many bites.
        RaidModifier('autoEatEfficiency', -70),
      ],
    );
    final maxHp = state.raidPlayerMaxHp(runOf(state));
    final eatenPerAttack = <int>[];
    attacksBy(
      state,
      CombatSide.monster,
      playerLostHp: maxHp - 1,
      food: ItemStack(shrimp, count: 1000),
      attacks: 60,
      measure: (before, after) {
        eatenPerAttack.add(
          runOf(before).player.food!.count - runOf(after).player.food!.count,
        );
        return 0;
      },
    );
    final kept = eatenPerAttack.where((eaten) => eaten == 0).length;
    // Rolling each bite would almost never keep every bite.
    expect(kept, greaterThan(eatenPerAttack.length / 4));
    expect(kept, lessThan(eatenPerAttack.length * 3 / 4));
  });
}
