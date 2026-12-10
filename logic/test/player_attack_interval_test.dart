import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Character.computeAttackInterval (character.js): the weapon's speed (4000
/// unarmed) through modifyAttackInterval (applyModifier with attackInterval
/// plus the style's, then flatAttackInterval, then halveAttackInterval),
/// floored to the 50 ms tick (roundToTickInterval, utils.js) and at least
/// 250 ms. RaidPlayer.modifyAttackInterval halves it again in Golbin Raid.
void main() {
  setUpAll(loadTestRegistries);

  const levels = MonsterLevels(
    hitpoints: 99,
    attack: 99,
    strength: 99,
    defense: 99,
    ranged: 99,
    magic: 99,
  );

  double attackSpeed(
    Map<String, num> modifiers, {
    AttackStyle style = AttackStyle.stab,
    double attackIntervalScale = 1,
  }) => PlayerCombatStats.compute(
    levels: levels,
    attackStyle: style,
    bonuses: StubModifierProvider(modifiers),
    attackIntervalScale: attackIntervalScale,
    numberMultiplier: 10,
  ).attackSpeed;

  test('floors to the 50 ms tick', () {
    // 2400 * 0.97 = 2328, floored to 2300.
    expect(
      attackSpeed(const {'equipmentAttackSpeed': 2400, 'attackInterval': -3}),
      2.3,
    );
    // 2400 - 30 = 2370, floored to 2350.
    expect(
      attackSpeed(const {
        'equipmentAttackSpeed': 2400,
        'flatAttackInterval': -30,
      }),
      2.35,
    );
  });

  test('floors at 250 ms, not 500 ms', () {
    expect(
      attackSpeed(const {
        'equipmentAttackSpeed': 1800,
        'attackInterval': -50,
        'flatAttackInterval': -500,
      }),
      0.4,
    );
    expect(
      attackSpeed(const {
        'equipmentAttackSpeed': 1800,
        'flatAttackInterval': -5000,
      }),
      0.25,
    );
  });

  test('has no upper cap', () {
    expect(
      attackSpeed(const {'equipmentAttackSpeed': 4000, 'attackInterval': 200}),
      12.0,
    );
  });

  test("the style's attack interval modifier applies only to that style", () {
    const modifiers = {
      'equipmentAttackSpeed': 3000,
      'meleeAttackInterval': -10,
    };
    expect(attackSpeed(modifiers), 2.7);
    expect(attackSpeed(modifiers, style: AttackStyle.accurate), 3.0);
  });

  test('halveAttackInterval halves before the tick floor', () {
    // 2650 / 2 = 1325, floored to 1300.
    expect(
      attackSpeed(const {
        'equipmentAttackSpeed': 2650,
        'halveAttackInterval': 1,
      }),
      1.3,
    );
  });

  test("Golbin Raid's halving rounds after halving", () {
    // 2600 / 2 = 1300; 2650 / 2 = 1325, floored to 1300.
    expect(
      attackSpeed(const {
        'equipmentAttackSpeed': 2650,
      }, attackIntervalScale: 0.5),
      1.3,
    );
  });
}
