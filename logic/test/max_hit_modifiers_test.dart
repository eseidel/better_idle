import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Max hit modifiers Throne of the Herald gear grants (Character.
/// getMaxHitModifier and getFlatMaxHitModifier in character.js,
/// Player.computeMeleeMaxHit / computeRangedMaxHit in player.js).
void main() {
  late Registries throne;

  setUpAll(() async {
    await loadTestRegistries();
    throne = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
  });

  const levels = MonsterLevels(
    hitpoints: 99,
    attack: 99,
    strength: 99,
    defense: 99,
    ranged: 99,
    magic: 99,
  );

  PlayerCombatStats stats(
    AttackStyle style,
    Map<String, num> modifiers, {
    CombatType? enemyAttackType,
    AttackSpell? spell,
  }) => PlayerCombatStats.compute(
    levels: levels,
    attackStyle: style,
    bonuses: StubModifierProvider(modifiers),
    attackSpell: spell,
    enemyAttackType: enemyAttackType,
    numberMultiplier: 10,
  );

  group('max hit against a combat style', () {
    test('counts once in a fight, three times against its style', () {
      final base = stats(AttackStyle.stab, const {}).maxHit;
      const mods = {'meleeMaxHitAgainstRanged': 5};
      // Out of a fight it does nothing.
      expect(stats(AttackStyle.stab, mods).maxHit, base);
      expect(
        stats(AttackStyle.stab, mods, enemyAttackType: CombatType.magic).maxHit,
        (base * 1.05).floor(),
      );
      expect(
        stats(
          AttackStyle.stab,
          mods,
          enemyAttackType: CombatType.ranged,
        ).maxHit,
        (base * 1.15).floor(),
      );
    });

    test('ranged against magic', () {
      final base = stats(AttackStyle.accurate, const {}).maxHit;
      expect(
        stats(AttackStyle.accurate, const {
          'rangedMaxHitAgainstMagic': 5,
        }, enemyAttackType: CombatType.magic).maxHit,
        (base * 1.15).floor(),
      );
    });
  });

  group('strength bonus per attack interval', () {
    test('adds a strength bonus per 100ms of interval', () {
      final plain = stats(AttackStyle.stab, const {});
      final steps = (plain.attackSpeed * 1000).round() ~/ 100;
      expect(
        stats(AttackStyle.stab, const {
          'flatMeleeStrengthBonusPerAttackInterval': 1,
        }).maxHit,
        stats(AttackStyle.stab, {'flatMeleeStrengthBonus': steps}).maxHit,
      );
      expect(
        stats(AttackStyle.accurate, const {
          'flatRangedStrengthBonusPerAttackInterval': 1,
        }).maxHit,
        stats(AttackStyle.accurate, {'flatRangedStrengthBonus': steps}).maxHit,
      );
    });
  });

  test('flatMinMeteorShowerSpellDamage adds to Meteor Shower only', () {
    final meteor = throne.spells.attackSpell(
      const MelvorId('melvorTotH:MeteorShower'),
    )!;
    final other = throne.spells.attackSpell(
      const MelvorId('melvorD:FireSurge'),
    )!;
    const mods = {'flatMinMeteorShowerSpellDamage': 2};
    int maxHit(AttackSpell spell, Map<String, num> modifiers) =>
        stats(AttackStyle.standard, modifiers, spell: spell).maxHit;
    // Flat max hit counts in tens (numberMultiplier).
    expect(maxHit(meteor, mods), maxHit(meteor, const {}) + 20);
    expect(maxHit(other, mods), maxHit(other, const {}));
  });
}
