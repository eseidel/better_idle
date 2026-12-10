// Melvor's numberMultiplier (main.js, set from the game mode's
// hitpointMultiplier): Standard keeps hit points, damage and healing at 10
// per displayed point, Adventure at 100, so its numbers are ten times
// Standard's.
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Always rolls the highest value.
class _MaxRandom implements Random {
  @override
  double nextDouble() => 0.99;

  @override
  int nextInt(int max) => max - 1;

  @override
  bool nextBool() => true;
}

void main() {
  setUpAll(loadTestRegistries);

  GameMode adventure() =>
      testRegistries.gameModes.byId(const MelvorId('melvorF:Adventure'));

  GlobalState standardState() => GlobalState.test(testRegistries);
  GlobalState adventureState() =>
      GlobalState.test(testRegistries, gameMode: adventure());

  test('Adventure multiplies by 100, Standard by 10', () {
    expect(standardState().numberMultiplier, 10);
    expect(adventureState().numberMultiplier, 100);
  });

  test('max hit points are ten times larger in Adventure', () {
    // Player.computeMaxHP: numberMultiplier per Hitpoints level.
    final state = standardState();
    final standard = state.maxPlayerHp;
    expect(standard, 10 * state.skillState(Skill.hitpoints).skillLevel);
    expect(adventureState().maxPlayerHp, 10 * standard);
  });

  test('flatMaxHitpoints is in displayed hit points', () {
    final modifiers = StubModifierProvider({'flatMaxHitpoints': 5});
    // Character.modifyMaxHP: maxHP += numberMultiplier * flatMaxHitpoints.
    expect(applyMaxHpModifiers(100, modifiers, numberMultiplier: 10), 150);
    expect(applyMaxHpModifiers(1000, modifiers, numberMultiplier: 100), 1500);
  });

  test('food heals ten times more in Adventure', () {
    // Player.getFoodHealing: healsFor * numberMultiplier.
    final shrimp = testRegistries.items.byName('Shrimp');
    int heal(int numberMultiplier) => foodHealAmount(
      shrimp,
      StubModifierProvider(),
      testRegistries.cooking,
      numberMultiplier: numberMultiplier,
    );
    expect(heal(10), 30);
    expect(heal(100), 300);
  });

  test("a monster's hit points and max hit scale with the mode", () {
    final cow = testRegistries.combatAction('Cow');
    final standard = MonsterCombatStats.fromAction(cow, numberMultiplier: 10);
    final adventure = MonsterCombatStats.fromAction(cow, numberMultiplier: 100);
    expect(adventure.maxHitpoints, 10 * standard.maxHitpoints);
    expect(
      adventureState().enemyMaxHitpoints(cow),
      10 * standardState().enemyMaxHitpoints(cow),
    );
    // Character.calculateStandardMaxHit floors after the multiplier, so
    // Adventure keeps the digit Standard rounds away.
    expect(
      adventure.maxHit,
      inInclusiveRange(10 * standard.maxHit, 10 * standard.maxHit + 9),
    );
    // The cached Standard stats are not reused for Adventure.
    expect(
      MonsterCombatStats.fromAction(cow, numberMultiplier: 10).maxHitpoints,
      standard.maxHitpoints,
    );
  });

  test("the player's max and min hit scale with the mode", () {
    PlayerCombatStats stats(int numberMultiplier, {num flatMinHit = 0}) =>
        PlayerCombatStats.compute(
          levels: const MonsterLevels(
            hitpoints: 10,
            attack: 1,
            strength: 1,
            defense: 1,
            ranged: 1,
            magic: 1,
          ),
          attackStyle: AttackStyle.stab,
          bonuses: StubModifierProvider({
            'flatMaxHit': 2,
            'flatMinHit': flatMinHit,
          }),
          numberMultiplier: numberMultiplier,
        );
    final standard = stats(10);
    final adventure = stats(100);
    // Character.modifyMaxHit: + numberMultiplier * flat max hit.
    expect(
      adventure.maxHit,
      inInclusiveRange(10 * standard.maxHit, 10 * standard.maxHit + 9),
    );
    // Character.modifyMinHit: 1 + numberMultiplier * flatMinHit.
    expect(stats(10, flatMinHit: 1).minHit, 11);
    expect(stats(100, flatMinHit: 1).minHit, 101);
  });

  test('thieving stun damage is ten times larger in Adventure', () {
    final man = testRegistries.thievingAction('Man');
    // Thieving: rollInteger(1, floor(maxHit * numberMultiplier)).
    expect(man.maxHit(10), 22);
    expect(man.maxHit(100), 220);
    expect(thievingStunDamage(standardState(), man, _MaxRandom()), 22);
    expect(thievingStunDamage(adventureState(), man, _MaxRandom()), 220);
  });

  test('regeneration scales with the mode', () {
    final modifiers = StubModifierProvider({'flatHPRegen': 3});
    HpRegenParams params(int numberMultiplier) => HpRegenParams.fromModifiers(
      modifiers,
      attackType: CombatType.melee,
      maxHit: 0,
      numberMultiplier: numberMultiplier,
    );
    // Player.regen: 1% of max HP plus numberMultiplier * flatHPRegen.
    expect(params(10).healAmount(100), 1 + 30);
    expect(params(100).healAmount(1000), 10 * (1 + 30));

    // Enemy.regen: numberMultiplier * flatHPRegen.
    int? monster(int numberMultiplier) => HpRegenParams.monsterHeal(
      (name) => name == 'flatHPRegen' ? 3 : 0,
      hp: 1,
      maxHp: 100000,
      buffered: 0,
      numberMultiplier: numberMultiplier,
    );
    expect(monster(10), 30);
    expect(monster(100), 300);
  });

  test('flat damage modifiers scale with the mode', () {
    int reflect(int numberMultiplier) => CombatCalculator.reflectDamage(
      StubModifierProvider({'flatReflectDamage': 2}),
      damageTaken: 0,
      triangle: CombatTriangleModifiers.neutral,
      damageDealtPercent: 0,
      damageModifierPercent: 0,
      resistance: 0,
      enemyHp: 100000,
      random: Random(1),
      numberMultiplier: numberMultiplier,
    );
    // Character.attack: numberMultiplier * getFlatReflectDamage().
    expect(reflect(10), 20);
    expect(reflect(100), 200);

    int barrier(int numberMultiplier) => familiarBarrierDamage(
      0,
      StubModifierProvider({'flatBarrierSummonDamage': 4}),
      combatType: CombatType.melee,
      numberMultiplier: numberMultiplier,
    );
    // Player.applySummonDamageModifiers: flatBonus * numberMultiplier.
    expect(barrier(10), 40);
    expect(barrier(100), 400);
  });

  test('rewards per damage are the same for the same displayed damage', () {
    // Player.rewardXPAndPetsForDamage: damage / numberMultiplier.
    expect(
      CombatXpGrant.fromDamage(
        1000,
        AttackStyle.stab,
        numberMultiplier: 100,
      ).xpGrants,
      CombatXpGrant.fromDamage(
        100,
        AttackStyle.stab,
        numberMultiplier: 10,
      ).xpGrants,
    );
    // Player.addPrayerPointsBasedOnDamage.
    expect(
      CombatCalculator.prayerPointsForDamageTaken(
        1000,
        50,
        numberMultiplier: 100,
      ),
      CombatCalculator.prayerPointsForDamageTaken(
        100,
        50,
        numberMultiplier: 10,
      ),
    );
  });

  test("the Golbin Raid player's hit points scale with the mode", () {
    GlobalState raid(GlobalState state) =>
        state.selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(1));
    final standard = raid(standardState());
    final adventure = raid(adventureState());
    // RaidPlayer: 10 * numberMultiplier at the start.
    expect(
      adventure.raidPlayerMaxHp(adventure.golbinRaid.run!),
      10 * standard.raidPlayerMaxHp(standard.golbinRaid.run!),
    );
  });

  test("modifier descriptions show hit points in the mode's units", () {
    final modifiers = ModifierDataSet.fromJson(const {
      'flatMaxHitpoints': 2,
      'flatHPRegen': 1,
    }, namespace: 'melvorD');
    List<String> describe(GlobalState state) => state
        .registries
        .modifierMetadata
        .describeModifiers(modifiers, numberMultiplier: state.numberMultiplier);
    expect(describe(standardState()), [
      '+20 Maximum Hitpoints',
      '+10 Flat HP Regen',
    ]);
    expect(describe(adventureState()), [
      '+200 Maximum Hitpoints',
      '+100 Flat HP Regen',
    ]);
  });
}
