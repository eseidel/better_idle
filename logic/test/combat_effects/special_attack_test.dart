// cspell:words Dragonbreath dragonfire onhit Reapand
import 'package:logic/logic.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

SpecialAttack _attack(String id) =>
    testRegistries.combatEffects.attack(MelvorId(id));

void main() {
  setUpAll(loadTestRegistries);

  group('loading', () {
    test('loads every base-game special attack', () {
      // 41 in melvorDemo + 116 in melvorFull.
      expect(testRegistries.combatEffects.attacks, hasLength(157));
    });

    test('Normal damage is a share of min to max hit', () {
      final flurry = _attack('melvorF:Flurry');
      expect(flurry.name, 'Flurry');
      expect(flurry.defaultChance, 25);
      expect(flurry.attackCount, 5);
      expect(flurry.attackIntervalMs, 150);
      final damage = flurry.damage.single;
      expect(damage.character, DamageRollCharacter.attacker);
      expect(damage.maxRoll, DamageRollType.maxHit);
      expect(damage.minRoll, DamageRollType.minHit);
      expect(damage.maxPercent, 50);
      expect(damage.minPercent, 50);
      expect(damage.roll, isTrue);
      expect(flurry.onhitEffects.single.selection, isA<SingleEffect>());
    });

    test('Dragonbreath is unavoidable fixed dragonfire', () {
      final breath = _attack('melvorD:Dragonbreath');
      expect(breath.isDragonbreath, isTrue);
      expect(breath.cantMiss, isTrue);
      expect(breath.minAccuracy, isNull);
      expect(breath.attackCount, 30);
      expect(breath.damage.single.maxRoll, DamageRollType.fixed);
    });

    test('Reap and Return consumes Mark of Death stacks', () {
      final reap = _attack('melvorF:ReapandReturn');
      expect(reap.consumesEffect, (
        effectId: const MelvorId('melvorF:MarkOfDeath'),
        parameter: 'stacks',
      ));
      expect(reap.lifesteal, 100);
    });

    test('Spirit Power is magic-only and costs extra runes', () {
      final spirit = _attack('melvorF:SpiritPower');
      expect(spirit.attackTypes, {SpecialAttackType.magic});
      expect(spirit.usesRunesPerProc, isTrue);
      expect(spirit.extraRunes, {const MelvorId('melvorF:Spirit_Rune'): 3});
      expect(spirit.damage, hasLength(2));
    });

    test('a hit-specific damage term only counts on that hit', () {
      const everyHit = DamageRoll(
        character: DamageRollCharacter.attacker,
        maxRoll: DamageRollType.fixed,
        maxPercent: 1,
        roll: false,
      );
      const lastHit = DamageRoll(
        character: DamageRollCharacter.attacker,
        maxRoll: DamageRollType.fixed,
        maxPercent: 2,
        roll: false,
        attackCount: 2,
      );
      const attack = SpecialAttack(
        id: MelvorId('test:Attack'),
        name: 'Attack',
        damage: [everyHit, lastHit],
        attackCount: 3,
      );
      expect(attack.damageForHit(0), [everyHit]);
      expect(attack.damageForHit(2), [everyHit, lastHit]);
    });
  });

  group('who uses them', () {
    test('monsters take overridden chances', () {
      final dragon = testRegistries.combat.monsterById(
        const MelvorId('melvorD:GreenDragon'),
      );
      final attacks = dragon.attacks.attacks;
      expect(attacks.first.attack.id.localId, 'LesserDragonbreath');
      expect(attacks.first.chance, 10);
      // The rest is a normal attack.
      expect(attacks.last.attack.isNormal, isTrue);
      expect(attacks.last.chance, 90);
    });

    test('monsters with no specials always attack normally', () {
      final chicken = testRegistries.combat.monsterById(
        const MelvorId('melvorD:Chicken'),
      );
      expect(chicken.attacks.hasSpecials, isFalse);
      expect(chicken.attacks.pick(99.9).isNormal, isTrue);
    });

    test('items list their special attacks', () {
      final sword = testRegistries.items.byId(
        const MelvorId('melvorD:Ancient_Sword'),
      );
      expect(sword.specialAttacks.single.attackId.localId, 'LifeLeech');
      expect(sword.specialAttacks.single.chance, isNull);
    });

    test('Ancient Magicks spells cast a special attack', () {
      final spell = testRegistries.spells.attackSpell(
        const MelvorId('melvorF:NaturesCall'),
      );
      expect(spell?.specialAttackId, const MelvorId('melvorF:NaturesCall'));
    });
  });

  group('AttackSelection', () {
    const special = SpecialAttack(
      id: MelvorId('test:Special'),
      name: 'Special',
      damage: [SpecialAttack.normalDamage],
    );

    test('picks by cumulative chance, then a normal attack', () {
      final selection = AttackSelection(const [(attack: special, chance: 25)]);
      expect(selection.pick(0), special);
      expect(selection.pick(24.9), special);
      expect(selection.pick(25).isNormal, isTrue);
    });

    test('scales chances over 100 down to 100', () {
      final selection = AttackSelection(const [
        (attack: special, chance: 150),
        (attack: SpecialAttack.normal, chance: 50),
      ]);
      expect(selection.attacks.first.chance, 75);
      expect(selection.attacks.last.chance, 25);
    });
  });
}
