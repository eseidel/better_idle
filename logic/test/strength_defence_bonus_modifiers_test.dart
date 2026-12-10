// The player's strength and defence bonus modifiers (Player.
// computeMeleeMaxHit, computeRangedMaxHit and get*DefenceBonus).
import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _levels = MonsterLevels(
  hitpoints: 40,
  attack: 50,
  strength: 50,
  defense: 50,
  ranged: 50,
  magic: 30,
);

/// Answers skill-scoped lookups only for [skill], like entries scoped to it.
class _OnlyForSkill extends StubModifierProvider {
  _OnlyForSkill(this.skill, super.values);

  final Skill skill;

  @override
  num getModifier(
    String name, {
    MelvorId? skillId,
    MelvorId? actionId,
    MelvorId? itemId,
    MelvorId? categoryId,
    MelvorId? currencyId,
    Set<MelvorId>? subcategoryIds,
  }) => skillId == null || skillId == skill.id ? values[name] ?? 0 : 0;
}

final _twoHanded = Item.test(
  'Heavy Sword',
  gp: 1,
  occupiesSlots: const [EquipmentSlot.shield],
);

PlayerCombatStats _stats(
  ModifierAccessors bonuses, {
  AttackStyle style = AttackStyle.stab,
  Item? weapon,
  CombatType? enemy,
  EquipmentStats? enemyEquipment,
  int defenceAbyssalLevel = 0,
}) => PlayerCombatStats.compute(
  levels: _levels,
  attackStyle: style,
  bonuses: bonuses,
  weapon: weapon,
  enemyAttackType: enemy,
  enemyEquipment: enemyEquipment,
  defenceAbyssalLevel: defenceAbyssalLevel,
  numberMultiplier: 10,
);

/// Character.calculateStandardMaxHit with Strength (or Ranged) 50.
int _maxHit(num strengthBonus) =>
    (10 * (2.2 + 50 / 10 + (50 + 17) * strengthBonus / 640)).floor();

void main() {
  group('melee strength', () {
    final flat = {'flatMeleeStrengthBonus': 64};

    test('baseline', () {
      expect(_stats(StubModifierProvider(flat)).maxHit, _maxHit(64));
    });

    // The Sacrificial Dagger: its Hitpoints level as strength bonus.
    test('flatMeleeStrengthBonusBasedOnSkillLevel adds the level', () {
      final stats = _stats(
        _OnlyForSkill(Skill.hitpoints, {
          ...flat,
          'flatMeleeStrengthBonusBasedOnSkillLevel': 1,
        }),
      );
      expect(stats.maxHit, _maxHit(64 + 40));
    });

    test('meleeStrengthBonusWith2HWeapon needs a two-handed weapon', () {
      final mods = StubModifierProvider({
        ...flat,
        'meleeStrengthBonusWith2HWeapon': 50,
      });
      expect(_stats(mods, weapon: _twoHanded).maxHit, _maxHit(96));
      expect(_stats(mods).maxHit, _maxHit(64));
    });

    // The Pirate Captain's Sword: per 10 points of the enemy's resistance.
    test('meleeStrengthBonusPer10EnemyResistance in a fight', () {
      final mods = StubModifierProvider({
        ...flat,
        'meleeStrengthBonusPer10EnemyResistance': 25,
      });
      const enemyGear = EquipmentStats({'damageReduction': 25});
      expect(enemyGear.resistance(DamageType.normal), 25);
      // Two tens of Normal resistance: +50%. The stub answers every damage
      // type, and the enemy resists only Normal.
      expect(
        _stats(mods, enemy: CombatType.melee, enemyEquipment: enemyGear).maxHit,
        _maxHit(96),
      );
      expect(_stats(mods, enemyEquipment: enemyGear).maxHit, _maxHit(64));
    });
  });

  group('ranged strength', () {
    final flat = {'flatRangedStrengthBonus': 64};

    // The Charged Relic Quiver: per 8 Ranged levels.
    test('rangedStrengthBonusPer8Ranged', () {
      final mods = StubModifierProvider({
        ...flat,
        'rangedStrengthBonusPer8Ranged': 1,
      });
      // Rapid's hidden levels are none; floor(50 / 8) = 6, so +6%.
      expect(
        _stats(mods, style: AttackStyle.rapid).maxHit,
        _maxHit((64 * 1.06).floor()),
      );
    });

    test('rangedStrengthBonusWith2HWeapon', () {
      final mods = StubModifierProvider({
        ...flat,
        'rangedStrengthBonusWith2HWeapon': 50,
      });
      expect(
        _stats(mods, style: AttackStyle.rapid, weapon: _twoHanded).maxHit,
        _maxHit(96),
      );
      expect(_stats(mods, style: AttackStyle.rapid).maxHit, _maxHit(64));
    });
  });

  // The Abyssal skill tree: +1 of each defence bonus per abyssal Defence
  // level.
  test('defence bonuses per abyssal Defence level', () {
    final mods = StubModifierProvider(const {
      'flatMeleeDefenceBonusPerAbyssalLevel': 1,
      'flatRangedDefenceBonusPerAbyssalLevel': 1,
      'flatMagicDefenceBonusPerAbyssalLevel': 1,
    });
    final base = _stats(mods);
    final abyssal = _stats(mods, defenceAbyssalLevel: 20);
    expect(abyssal.meleeEvasion, greaterThan(base.meleeEvasion));
    expect(abyssal.rangedEvasion, greaterThan(base.rangedEvasion));
    expect(abyssal.magicEvasion, greaterThan(base.magicEvasion));
    expect(_stats(StubModifierProvider()).meleeEvasion, base.meleeEvasion);
  });
}
