import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// The Abyssal spellbook (Into the Abyss): its attack spells need abyssal
/// Magic levels and an abyssal weapon.
void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  AttackSpell attackSpell(String id) => abyss.spells.attackSpell(MelvorId(id))!;
  Item item(String id) => abyss.items.byId(MelvorId(id));

  Map<EquipmentSlot, Item> abyssalStaff() => {
    EquipmentSlot.weapon: item('melvorItA:Abyssal_Staff'),
  };

  Equipment wearing(Map<EquipmentSlot, Item> gear) => Equipment(
    foodSlots: const [null, null, null],
    selectedFoodSlot: 0,
    gearSlots: gear,
  );

  GlobalState mage({
    int abyssalLevel = 1,
    Map<EquipmentSlot, Item> gear = const {},
  }) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.magic: SkillState(
        xp: startXpForLevel(99),
        abyssalXp: startXpForAbyssalLevel(abyssalLevel),
        masteryPoolXp: 0,
      ),
    },
    equipment: wearing(gear),
  );

  // Player.canUseCombatSpell checks altMagic.abyssalLevel >= spell.
  // abyssalLevel; AttackSpellbook.canUseWithDamageType (spells.js) checks
  // the book's allowedDamageTypeIDs against Player.damageType, which
  // selectAttackSpell, checkMagicUsage and resetAttackSpell all enforce.
  test('needs an abyssal weapon', () {
    final blast = attackSpell('melvorItA:AbyssalBlast');
    final book = abyss.spells.spellbookOf(blast);
    expect(book.allowedDamageTypes, {
      DamageType.abyssal,
      DamageType.eternal,
      DamageType.pure,
    });
    // Abyssal level 1 is everyone's, so only the damage type stops a
    // base-game mage from casting it.
    expect(mage().canCastSpell(blast), isTrue);
    expect(mage().canAttackWith(blast), isFalse);
    expect(() => mage().selectAttackSpell(blast), throwsStateError);
    expect(mage(gear: abyssalStaff()).canAttackWith(blast), isTrue);
  });

  test('Standard spells need normal damage', () {
    final standard = abyss.spells.spellbook(
      const MelvorId('melvorD:Standard'),
    )!;
    final abyssal = mage(gear: abyssalStaff());
    expect(abyssal.canUseSpellbook(standard), isFalse);
    expect(abyssal.canAttackWith(attackSpell('melvorD:FireSurge')), isFalse);
  });

  test('higher spells need their abyssal Magic level', () {
    final wave = attackSpell('melvorItA:AbyssalWave');
    expect(wave.abyssalLevel, 3);
    expect(mage(gear: abyssalStaff()).canAttackWith(wave), isFalse);
    expect(
      mage(gear: abyssalStaff(), abyssalLevel: 3).canAttackWith(wave),
      isTrue,
    );
  });

  test('an abyssal weapon falls back to the first Abyssal spell', () {
    // Player.resetAttackSpell: the first castable spell of the first
    // book that allows the damage type.
    final picked = mage().selectAttackSpell(attackSpell('melvorD:FireSurge'));
    final armed = picked.copyWith(equipment: wearing(abyssalStaff()));
    expect(armed.attackSpell?.id, const MelvorId('melvorItA:AbyssalBlast'));
    expect(armed.attackSpellbook?.id, const MelvorId('melvorItA:Abyssal'));

    // The pick is kept, so going back to a normal staff restores it.
    final back = armed.copyWith(equipment: picked.equipment);
    expect(back.attackSpell?.id, const MelvorId('melvorD:FireSurge'));
  });
}
