import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Character.modifyAccuracy (character.js): with accuracyRatingHPScaling,
/// accuracy is floor(accuracy * scaling * hitpointsPercent / 100). The
/// Adaptive Accuracy potions grant 1.5.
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

  int accuracy(Map<String, num> modifiers, {double hitpointsPercent = 100}) =>
      PlayerCombatStats.compute(
        levels: levels,
        attackStyle: AttackStyle.stab,
        bonuses: StubModifierProvider(modifiers),
        hitpointsPercent: hitpointsPercent,
        numberMultiplier: 10,
      ).accuracy;

  test('accuracyRatingHPScaling scales accuracy by current HP', () {
    final base = accuracy(const {});
    const potion = {'accuracyRatingHPScaling': 1.5};
    expect(accuracy(potion), (base * 1.5).floor());
    expect(accuracy(potion, hitpointsPercent: 50), (base * 0.75).floor());
    // Without the modifier HP doesn't matter.
    expect(accuracy(const {}, hitpointsPercent: 50), base);
  });
}
