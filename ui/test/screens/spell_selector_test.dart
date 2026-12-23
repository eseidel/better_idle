import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' show ListView, Offset;
import 'package:ui/src/widgets/spell_selector.dart';

import '../helpers/ui_harness.dart';

void main() {
  GlobalState mage(
    UiTester t, {
    int level = 20,
    AttackStyle attackStyle = AttackStyle.standard,
    Map<String, int> runes = const {},
    Map<MelvorId, int> dungeonCompletions = const {},
  }) => GlobalState.test(
    t.registries,
    attackStyle: attackStyle,
    skillStates: {
      Skill.magic: SkillState(xp: startXpForLevel(level), masteryPoolXp: 0),
    },
    // The weapon decides the combat type: a magic style needs a magic one.
    equipment: attackStyle.combatType == CombatType.magic
        ? const Equipment.empty()
              .equipGear(
                t.registries.items.byId(
                  const MelvorId('melvorD:Frostburn_Wand'),
                ),
                EquipmentSlot.weapon,
              )
              .$1
        : const Equipment.empty(),
    dungeonCompletions: dungeonCompletions,
    inventory: Inventory.fromItems(t.registries.items, [
      for (final MapEntry(key: name, value: count) in runes.entries)
        ItemStack(
          t.registries.items.byId(MelvorId('melvorD:${name}_Rune')),
          count: count,
        ),
    ]),
  );

  testScreen('magic style shows the spell card; melee hides it', (t) async {
    await t.pumpRoute('/combat', mage(t));
    expect(find.byType(SpellSelector), findsOneWidget);
    expect(find.text('Wind Strike'), findsOneWidget);

    await t.pumpRoute('/combat', mage(t, attackStyle: AttackStyle.stab));
    expect(find.byType(SpellSelector), findsNothing);
  });

  testScreen('a melee weapon that allows magic shows auras, not attacks', (
    t,
  ) async {
    final sceptre = t.registries.items.byId(
      const MelvorId('melvorF:Miolite_Sceptre'),
    );
    final state = mage(t, attackStyle: AttackStyle.stab).copyWith(
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: sceptre},
      ),
    );
    await t.pumpRoute('/combat', state);
    expect(find.byType(SpellSelector), findsOneWidget);
    expect(find.text('Aura'), findsOneWidget);
    expect(find.text('Attack'), findsNothing);
  });

  testScreen('picking an attack spell takes two taps and is remembered', (
    t,
  ) async {
    await t.pumpRoute('/combat', mage(t));
    await t.tap(find.text('Wind Strike'));
    await t.tap(find.textContaining('Fire Strike'));

    expect(
      t.store.state.spellSelection.attackSpellId,
      const MelvorId('melvorD:FireStrike'),
    );
    expect(find.text('Fire Strike'), findsOneWidget);
  });

  testScreen('each spellbook says what it rules out', (t) async {
    await t.pumpRoute('/combat', mage(t));
    await t.tap(find.text('Wind Strike'));
    // Ancient Magicks (AttackSpellbook's allowCurses, allowDamageModifiers
    // and allowSpecialAttacks are all false).
    final note = find.text(
      'No curses, no damage bonuses, no weapon special attacks.',
    );
    await t.tester.dragUntilVisible(
      note,
      find.byType(ListView).last,
      const Offset(0, -300),
    );
    expect(note, findsOneWidget);
  });

  testScreen('spells above the Magic level cannot be picked', (t) async {
    await t.pumpRoute('/combat', mage(t, level: 1));
    await t.tap(find.text('Wind Strike'));
    expect(find.text('Requires Magic level 3'), findsOneWidget);

    await t.tap(find.textContaining('Water Strike'));
    expect(t.store.state.spellSelection.attackSpellId, isNull);
  });

  testScreen('an aura can be picked and cleared', (t) async {
    await t.pumpRoute('/combat', mage(t));
    // The aura slot's 'None'; the curse slot's follows it.
    await t.tap(find.text('None').first);
    await t.tap(find.text('Surge I  (Lv 15)'));
    expect(
      t.store.state.spellSelection.auraId,
      const MelvorId('melvorF:SurgeI'),
    );

    await t.tap(
      find.descendant(
        of: find.byType(SpellSelector),
        matching: find.text('Surge I'),
      ),
    );
    await t.tap(find.text('None').last);
    expect(t.store.state.spellSelection.auraId, isNull);
  });

  testScreen('a curse can be picked and cleared', (t) async {
    await t.pumpRoute('/combat', mage(t));
    await t.tap(find.text('None').last);
    await t.tap(find.text('Blinding I  (Lv 10)'));
    expect(
      t.store.state.spellSelection.curseId,
      const MelvorId('melvorF:BlindingI'),
    );

    await t.tap(
      find.descendant(
        of: find.byType(SpellSelector),
        matching: find.text('Blinding I'),
      ),
    );
    await t.tap(find.text('None').last);
    expect(t.store.state.spellSelection.curseId, isNull);
  });

  testScreen('shows how many attacks the runes pay for', (t) async {
    await t.pumpRoute('/combat', mage(t, runes: {'Air': 20, 'Mind': 4}));
    // Wind Strike: 2 air + 1 mind, so mind runs out after 4.
    expect(find.text('4 casts left'), findsOneWidget);
  });

  testScreen('the combination rune switch is remembered', (t) async {
    await t.pumpRoute('/combat', mage(t));
    await t.tap(find.text('Use combination runes'));
    expect(t.store.state.spellSelection.useCombinationRunes, isTrue);
  });

  testScreen('lock reasons name the item or dungeon', (t) async {
    final registries = t.registries;
    final spells = registries.spells;
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.magic: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
    );
    expect(
      spellLockReason(
        state,
        spells.attackSpell(const MelvorId('melvorF:NaturesCall'))!,
      ),
      "Requires Nature's Call Staff equipped",
    );
    expect(
      spellLockReason(
        state,
        spells.attackSpell(const MelvorId('melvorF:SlicingWinds'))!,
      ),
      'Complete Volcanic Cave 100 times',
    );
    expect(
      spellLockReason(
        state,
        spells.attackSpell(const MelvorId('melvorD:WindStrike'))!,
      ),
      isNull,
    );
  });

  testScreen('abyssal spells name the abyssal level and the damage they need', (
    t,
  ) async {
    final spells = t.registries.spells;
    final staff = t.registries.items.byId(
      const MelvorId('melvorItA:Abyssal_Staff'),
    );
    GlobalState withWeapon(Item? weapon) => GlobalState.test(
      t.registries,
      skillStates: {
        Skill.magic: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: ?weapon},
      ),
    );
    final blast = spells.attackSpell(const MelvorId('melvorItA:AbyssalBlast'))!;
    final wave = spells.attackSpell(const MelvorId('melvorItA:AbyssalWave'))!;
    final fireSurge = spells.attackSpell(const MelvorId('melvorD:FireSurge'))!;
    expect(
      spellLockReason(withWeapon(null), blast),
      "Can't be cast with Normal Damage",
    );
    expect(spellLockReason(withWeapon(staff), blast), isNull);
    expect(
      spellLockReason(withWeapon(staff), wave),
      'Requires Abyssal Magic level 3',
    );
    expect(
      spellLockReason(withWeapon(staff), fireSurge),
      "Can't be cast with Abyssal Damage",
    );
  }, expansions: {Expansion.intoTheAbyss});
}
