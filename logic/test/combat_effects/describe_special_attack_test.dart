import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  /// The first item attack called [name], described.
  String describe(String name) {
    final effects = testRegistries.combatEffects;
    final attack = testItems.all
        .expand((item) => item.specialAttacks)
        .map((entry) => effects.attack(entry.attackId))
        .firstWhere((attack) => attack.name == name);
    return describeSpecialAttack(
      attack,
      effects: effects,
      modifierMetadata: testRegistries.modifierMetadata,
      numberMultiplier: 10,
    );
  }

  test('damage terms of one hit add up', () {
    expect(
      describe('Topaz Shots'),
      'Hits for 100% of normal damage plus 75 damage.',
    );
  });

  test('hits that differ are listed in order', () {
    expect(
      describe('Double Edged'),
      '2 hits: 75% of normal damage, then 150% of normal damage.',
    );
  });

  test('an effect named after the attack lists its modifiers', () {
    expect(
      describe('Emerald Shots'),
      'Hits for 100% of normal damage. '
      'The enemy gets -30% Ranged Evasion for 2 turns.',
    );
    expect(
      describe('On The Hunt'),
      'Hits for 100% of normal damage. '
      'On a hit: you get -0.1s Attack Interval, up to 3 times.',
    );
  });

  test('other effects go by name, with their chance', () {
    expect(
      describe('Pebble Shot'),
      'Hits for 40% of normal damage. On a hit: 5% chance to apply Stunned.',
    );
  });

  test('every item attack has a description', () {
    for (final item in testItems.all) {
      for (final (:attackId, chance: _) in item.specialAttacks) {
        final attack = testRegistries.combatEffects.attack(attackId);
        expect(describe(attack.name), isNotEmpty, reason: attack.name);
      }
    }
  });
}
