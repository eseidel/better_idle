// Character.clampDamageValue (character.js): a hit counts at most the
// target's remaining hit points, so the killing blow's XP, currency and
// statistics come from what the monster had left, not the whole hit.
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A 10 HP monster that never attacks and drops nothing.
final _weakling = CombatAction(
  id: ActionId.test(Skill.combat, 'Weakling'),
  name: 'Weakling',
  levels: const MonsterLevels(
    hitpoints: 1,
    attack: 1,
    strength: 1,
    defense: 1,
    ranged: 1,
    magic: 1,
  ),
  attackType: AttackType.melee,
  attackSpeed: 1000,
  lootChance: 0,
  minGpDrop: 0,
  maxGpDrop: 0,
);

/// A sword that always hits for far more than 10.
const _sword = Item(
  id: MelvorId('test:Big_Sword'),
  name: 'Big Sword',
  itemType: 'Weapon',
  sellsFor: 0,
  validSlots: [EquipmentSlot.weapon],
  attackType: AttackType.melee,
  equipmentStats: EquipmentStats({
    'attackSpeed': 2400,
    'stabAttackBonus': 5000,
    'meleeStrengthBonus': 1000,
  }),
);

const _maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

void main() {
  setUpAll(loadTestRegistries);

  test('the killing blow counts only the HP the monster had left', () {
    final registries = Registries.test(
      actions: [_weakling],
      combat: CombatRegistry.test([_weakling]),
      combatEffects: testRegistries.combatEffects,
      items: [...testItems.all, _sword],
    );
    final start = GlobalState.test(
      registries,
      skillStates: const {
        Skill.hitpoints: _maxed,
        Skill.attack: SkillState(xp: 0, masteryPoolXp: 0),
        Skill.strength: _maxed,
        Skill.defence: _maxed,
      },
      equipment: const Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: _sword},
      ),
    ).startAction(_weakling, random: Random(0));
    final builder = StateUpdateBuilder(start);
    consumeTicks(builder, 600, random: Random(1));
    final after = builder.build();

    final kills = after.statistics.monsterKills[_weakling.id.localId] ?? 0;
    expect(kills, greaterThan(0));
    final hits = after.statistics.generalStat(GeneralStat.attacksHit);
    // Every hit is a killing blow of the 10 HP the monster has.
    expect(hits, kills);
    expect(after.statistics.generalStat(GeneralStat.damageDealt), 10 * kills);
    // Stab: 4 Attack XP per displayed point of damage, 1 point a kill.
    expect(after.skillState(Skill.attack).xp, closeTo(4.0 * kills, 1e-6));
  });
}
