import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  AttackSpell attackSpell(String id) =>
      testRegistries.spells.attackSpell(MelvorId(id))!;
  AuraSpell aura(String id) => testRegistries.spells.aura(MelvorId(id))!;
  CurseSpell curse(String id) => testRegistries.spells.curse(MelvorId(id))!;
  Item item(String id) => testItems.byId(MelvorId(id));
  MelvorId rune(String name) => MelvorId('melvorD:${name}_Rune');

  Map<Skill, SkillState> magicLevel(int level) => {
    Skill.magic: SkillState(xp: startXpForLevel(level), masteryPoolXp: 0),
  };

  Equipment wearing(Map<EquipmentSlot, Item> gear) => Equipment(
    foodSlots: const [null, null, null],
    selectedFoodSlot: 0,
    gearSlots: gear,
  );

  GlobalState mage({
    int level = 99,
    SpellSelection spellSelection = const SpellSelection.empty(),
    Map<EquipmentSlot, Item> gear = const {},
    Map<MelvorId, int> dungeonCompletions = const {},
    List<ItemStack> items = const [],
    AttackStyle attackStyle = AttackStyle.standard,
  }) => GlobalState.test(
    testRegistries,
    attackStyle: attackStyle,
    skillStates: magicLevel(level),
    spellSelection: spellSelection,
    equipment: gear.containsKey(EquipmentSlot.weapon)
        ? wearing(gear)
        : armedFor(attackStyle, wearing(gear)),
    dungeonCompletions: dungeonCompletions,
    inventory: Inventory.fromItems(testItems, items),
  );

  PlayerCombatStats stats(GlobalState state) => PlayerCombatStats.fromState(
    state,
    conditionContext: ConditionContext.empty,
  );

  ModifierAccessors noModifiers() => StubModifierProvider();

  group('spellBlocker', () {
    test('names the first unmet level, item or requirement', () {
      expect(
        mage(level: 1).spellBlocker(attackSpell('melvorD:FireSurge')),
        isA<SpellLevelBlocker>(),
      );
      expect(
        mage().spellBlocker(attackSpell('melvorF:NaturesCall')),
        isA<SpellItemBlocker>(),
      );
      expect(
        mage().spellBlocker(attackSpell('melvorF:SlicingWinds')),
        isA<SpellRequirementBlocker>(),
      );
      expect(mage().spellBlocker(attackSpell('melvorD:WindStrike')), isNull);
    });
  });

  group('attack spell selection', () {
    test('defaults to Wind Strike', () {
      expect(
        mage(level: 1).attackSpell?.id,
        const MelvorId('melvorD:WindStrike'),
      );
    });

    test('selecting a spell above the Magic level throws', () {
      expect(
        () =>
            mage(level: 1).selectAttackSpell(attackSpell('melvorD:FireSurge')),
        throwsStateError,
      );
    });

    test('remembers the pick across a save and load', () {
      // A real staff: a save only keeps items the registries know.
      final state = mage(
        gear: {EquipmentSlot.weapon: item('melvorF:Staff_of_Air')},
      ).selectAttackSpell(attackSpell('melvorD:FireSurge'));
      expect(state.attackSpell?.id, const MelvorId('melvorD:FireSurge'));
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.spellSelection, state.spellSelection);
      expect(loaded.attackSpell?.id, const MelvorId('melvorD:FireSurge'));
    });

    test("Nature's Call falls back without its staff and returns with it", () {
      final staff = item('melvorF:Natures_Call_Staff');
      final withStaff = mage(
        gear: {EquipmentSlot.weapon: staff},
      ).selectAttackSpell(attackSpell('melvorF:NaturesCall'));
      expect(withStaff.attackSpell?.id, const MelvorId('melvorF:NaturesCall'));

      // Player.checkMagicUsage resets the spell when the staff comes off.
      final unequipped = withStaff.copyWith(equipment: const Equipment.empty());
      expect(unequipped.attackSpell?.id, const MelvorId('melvorD:WindStrike'));

      // Unlike Melvor, the pick is kept, so re-equipping restores it.
      final reequipped = unequipped.copyWith(equipment: withStaff.equipment);
      expect(reequipped.attackSpell?.id, const MelvorId('melvorF:NaturesCall'));
    });

    test('ancient spells need 100 Volcanic Cave completions', () {
      final slicingWinds = attackSpell('melvorF:SlicingWinds');
      expect(mage().canCastSpell(slicingWinds), isFalse);
      final veteran = mage(
        dungeonCompletions: {const MelvorId('melvorD:Volcanic_Cave'): 100},
      );
      expect(veteran.canCastSpell(slicingWinds), isTrue);
      expect(
        veteran.selectAttackSpell(slicingWinds).attackSpellbook?.id,
        const MelvorId('melvorF:Ancient'),
      );
    });
  });

  group('magic max hit', () {
    test('Wind Strike at Magic 1', () {
      // Player.computeMagicMaxHit: floor(10 * 2 * (1 + 0) * (1 + 2/200)) = 20
      expect(stats(mage(level: 1)).maxHit, 20);
    });

    test('Fire Surge at Magic 99 with a magic damage bonus', () {
      final state = mage(
        gear: {EquipmentSlot.weapon: item('melvorF:Staff_of_Air')},
      ).selectAttackSpell(attackSpell('melvorD:FireSurge'));
      // The Magic style's +6 hidden Magic levels make it 105:
      // floor(10 * 25.5 * (1 + 5/100) * (1 + 106/200)) = floor(409.6) = 409
      expect(stats(state).maxHit, 409);
    });

    // Player.computeMagicMaxHit: damageBonus =
    // applyModifier(equipmentStats.magicDamageBonus, magicDamageBonus
    //   + magicDamageBonusWith2HWeapon when the weapon is two-handed).
    test('the magicDamageBonus modifier scales the gear bonus', () {
      final modifiers = StubModifierProvider({
        'equipmentMagicDamageBonus': 10,
        'magicDamageBonus': 50,
        'magicDamageBonusWith2HWeapon': 100,
      });
      // One-handed (or nothing): floor(10 * 1.5) = 15.
      expect(
        playerMagicDamageBonus(
          mage().equipment.gearInSlot(EquipmentSlot.weapon),
          modifiers,
        ),
        15,
      );
      // A two-handed weapon adds its bonus: floor(10 * 2.5) = 25.
      final twoHanded = mage(
        gear: {EquipmentSlot.weapon: item('melvorD:Bronze_2H_Sword')},
      );
      expect(
        playerMagicDamageBonus(
          twoHanded.equipment.gearInSlot(EquipmentSlot.weapon),
          modifiers,
        ),
        25,
      );
      // Without gear bonus the modifier has nothing to scale.
      expect(
        playerMagicDamageBonus(
          mage().equipment.gearInSlot(EquipmentSlot.weapon),
          StubModifierProvider({'magicDamageBonus': 50}),
        ),
        0,
      );
    });

    test('ancient spells ignore magic damage bonuses', () {
      final state = mage(
        gear: {EquipmentSlot.weapon: item('melvorF:Staff_of_Air')},
        dungeonCompletions: {const MelvorId('melvorD:Volcanic_Cave'): 100},
      ).selectAttackSpell(attackSpell('melvorF:SlicingWinds'));
      // A book without damage modifiers hits for round(10 * 17.5).
      expect(stats(state).maxHit, 175);
    });

    // AttackSpell.modQuery: the spell, its spellbook and its categories,
    // which Character asks magic's max hit, min hit and accuracy for.
    test("gear scoped to a spell's category applies to it alone", () {
      // Glacia's helmet: +2.5 flat magic min hit for Elemental spells.
      final helmet = {EquipmentSlot.helmet: item('melvorF:Glacia_God_Helmet')};
      int minHit(String spell, Map<EquipmentSlot, Item> gear) =>
          stats(mage(gear: gear).selectAttackSpell(attackSpell(spell))).minHit;
      expect(
        minHit('melvorD:FireSurge', helmet) - minHit('melvorD:FireSurge', {}),
        25,
      );

      // Cloudburst Staff: +40 flat magic max hit (400 scaled) for Water
      // spells; the same spell without its categories misses it.
      final state = mage(
        gear: {EquipmentSlot.weapon: item('melvorF:Cloudburst_Staff')},
      );
      final bonuses = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      final water = attackSpell('melvorD:WaterSurge');
      int maxHit(AttackSpell spell) => PlayerCombatStats.compute(
        levels: const MonsterLevels(
          hitpoints: 10,
          attack: 1,
          strength: 1,
          defense: 1,
          ranged: 1,
          magic: 99,
        ),
        attackStyle: AttackStyle.standard,
        bonuses: bonuses,
        attackSpell: spell,
        numberMultiplier: 10,
      ).maxHit;
      final uncategorized = AttackSpell(
        id: water.id,
        name: water.name,
        level: water.level,
        runes: water.runes,
        maxHit: water.maxHit,
        spellbookId: water.spellbookId,
      );
      expect(maxHit(water) - maxHit(uncategorized), 400);
    });

    test('attack spells load their categories', () {
      expect(attackSpell('melvorD:WindBolt').categories, {
        const MelvorId('melvorD:Air'),
        const MelvorId('melvorD:Elemental'),
        const MelvorId('melvorD:Bolt'),
      });
      expect(attackSpell('melvorF:SlicingWinds').categories, isEmpty);
    });
  });

  group('curses and auras', () {
    test('an aura grants its modifiers while attacking with magic', () {
      final plain = mage();
      final surging = plain.toggleAura(aura('melvorF:SurgeI'));
      expect(surging.activeAura?.id, const MelvorId('melvorF:SurgeI'));
      // Surge I: flatAttackInterval -100 on the unarmed 4000ms interval.
      expect(stats(plain).attackSpeed, 4.0);
      expect(stats(surging).attackSpeed, 3.9);
    });

    test('an aura is inactive with a melee style', () {
      final state = mage(
        attackStyle: AttackStyle.stab,
      ).toggleAura(aura('melvorF:SurgeI'));
      expect(state.activeAura, isNull);
      expect(stats(state).attackSpeed, 4.0);
    });

    // Player.checkMagicUsage: allowAttackAugmentingMagic lets melee and
    // ranged attacks use curses and auras.
    test('allowAttackAugmentingMagic allows auras and curses with melee', () {
      final melee = mage(attackStyle: AttackStyle.stab)
          .toggleAura(aura('melvorF:SurgeI'))
          .toggleCurse(curse('melvorF:BlindingI'));
      expect(melee.canAura, isFalse);
      expect(melee.canCurse, isFalse);
      expect(melee.activeCurse, isNull);

      final sceptre = melee.copyWith(
        equipment: wearing({
          EquipmentSlot.weapon: item('melvorF:Miolite_Sceptre'),
        }),
      );
      expect(sceptre.canAura, isTrue);
      expect(sceptre.canCurse, isTrue);
      expect(sceptre.activeAura?.id, const MelvorId('melvorF:SurgeI'));
      expect(sceptre.activeCurse?.id, const MelvorId('melvorF:BlindingI'));
      // The aura is paid on melee attacks too.
      expect(sceptre.castsRemaining(noModifiers()), 0);
    });

    test('selecting no aura clears it', () {
      final state = mage().selectAura(aura('melvorF:SurgeI'));
      expect(state.selectAura(null).spellSelection.auraId, isNull);
    });

    test('toggling a selected aura clears it', () {
      final state = mage().toggleAura(aura('melvorF:SurgeI'));
      expect(state.toggleAura(aura('melvorF:SurgeI')).activeAura, isNull);
    });

    test('an aura needing the Book of Eli is inactive without it', () {
      final fury = aura('melvorF:FuryIII');
      expect(() => mage().toggleAura(fury), throwsStateError);
      final withBook = mage(
        gear: {EquipmentSlot.shield: item('melvorD:Book_of_Eli')},
      ).toggleAura(fury);
      expect(withBook.activeAura, fury);
      final without = withBook.copyWith(equipment: const Equipment.empty());
      expect(without.activeAura, isNull);
    });

    test('Ancient Magicks allows no curses', () {
      final cursed = mage(
        dungeonCompletions: {const MelvorId('melvorD:Volcanic_Cave'): 100},
      ).toggleCurse(curse('melvorF:BlindingI'));
      expect(cursed.activeCurse?.id, const MelvorId('melvorF:BlindingI'));
      final ancient = cursed.selectAttackSpell(
        attackSpell('melvorF:SlicingWinds'),
      );
      expect(ancient.activeCurse, isNull);
      // The pick is remembered for when a standard spell is chosen again.
      expect(ancient.spellSelection.curseId, isNotNull);
    });

    // Player.applyDamageModifiers returns after the combat triangle when
    // cantUseDamageModifiers: Ancient Magicks hits skip damageDealt and the
    // other damage bonuses.
    test('Ancient Magicks skips damage modifiers', () {
      final veteran = {const MelvorId('melvorD:Volcanic_Cave'): 100};
      final slicingWinds = attackSpell('melvorF:SlicingWinds');
      final fireSurge = attackSpell('melvorD:FireSurge');
      expect(
        mage(
          dungeonCompletions: veteran,
        ).selectAttackSpell(slicingWinds).attacksSkipDamageModifiers,
        isTrue,
      );
      expect(
        mage().selectAttackSpell(fireSurge).attacksSkipDamageModifiers,
        isFalse,
      );

      int damageDealt(AttackSpell spell, {required bool boosted}) {
        final ring = ringWithModifier('damageDealt', 100);
        final state = GlobalState.test(
          testRegistries,
          attackStyle: AttackStyle.standard,
          skillStates: {
            ...magicLevel(99),
            Skill.hitpoints: const SkillState(xp: 13034431, masteryPoolXp: 0),
          },
          equipment: armedFor(
            AttackStyle.standard,
            boosted ? ring : const Equipment.empty(),
          ),
          dungeonCompletions: veteran,
          inventory: Inventory.fromItems(testItems, [
            for (final runeId in spell.runes.keys)
              ItemStack(testItems.byId(runeId), count: 100000),
          ]),
        ).selectAttackSpell(spell);
        // A monster with HP to spare: a killing blow counts only the HP
        // left, which would hide the boost.
        final fighting = state.startAction(
          testRegistries.combatAction('Dark Wizard'),
          random: Random(7),
        );
        final builder = StateUpdateBuilder(fighting);
        consumeTicks(builder, 600, random: Random(7));
        return builder.build().statistics.generalStat(GeneralStat.damageDealt);
      }

      final ancient = damageDealt(slicingWinds, boosted: false);
      expect(ancient, greaterThan(0));
      expect(damageDealt(slicingWinds, boosted: true), ancient);
      expect(
        damageDealt(fireSurge, boosted: true),
        greaterThan(damageDealt(fireSurge, boosted: false)),
      );
    });

    test('a curse below the Magic level cannot be selected', () {
      expect(
        () => mage(level: 1).toggleCurse(curse('melvorF:BlindingI')),
        throwsStateError,
      );
    });
  });

  group('rune costs', () {
    test('Wind Strike costs two air and one mind', () {
      expect(
        mage().runeCost(attackSpell('melvorD:WindStrike'), noModifiers()),
        {rune('Air'): 2, rune('Mind'): 1},
      );
    });

    test('a staff supplies runes but never below one per rune', () {
      // Staff of Air supplies 3 air; Player.getRuneCosts keeps at least 1.
      final state = mage(
        gear: {EquipmentSlot.weapon: item('melvorF:Staff_of_Air')},
      );
      expect(state.runeCost(attackSpell('melvorD:WindStrike'), noModifiers()), {
        rune('Air'): 1,
        rune('Mind'): 1,
      });
      // Wind Wave needs 10 air, so the staff saves 3 of them.
      expect(state.runeCost(attackSpell('melvorD:WindWave'), noModifiers()), {
        rune('Air'): 7,
        rune('Blood'): 1,
      });
    });

    test('doubleRuneProvision doubles what gear supplies', () {
      final state = mage(
        gear: {EquipmentSlot.weapon: item('melvorF:Staff_of_Air')},
      );
      expect(
        state.runeCost(
          attackSpell('melvorD:WindWave'),
          StubModifierProvider({'doubleRuneProvision': 1}),
        ),
        {rune('Air'): 4, rune('Blood'): 1},
      );
    });

    // Player.getRuneCosts: cost - provided + flatAttackSpellRuneCost (attack
    // spells only) + flatSpellRuneCost (per rune), never below 1.
    test('flat rune cost modifiers', () {
      final state = mage();
      final windWave = attackSpell('melvorD:WindWave'); // 10 air, 1 blood
      expect(
        state.runeCost(
          windWave,
          StubModifierProvider({'flatAttackSpellRuneCost': -4}),
        ),
        {rune('Air'): 6, rune('Blood'): 1},
      );
      expect(
        state.runeCost(
          windWave,
          StubModifierProvider({'flatSpellRuneCost': 2}),
        ),
        {rune('Air'): 12, rune('Blood'): 3},
      );
      // Curses aren't attack spells: only flatSpellRuneCost applies.
      final blinding = curse('melvorF:BlindingI'); // 2 mind, 1 body
      expect(
        state.runeCost(
          blinding,
          StubModifierProvider({
            'flatAttackSpellRuneCost': 5,
            'flatSpellRuneCost': -1,
          }),
        ),
        {rune('Mind'): 1, rune('Body'): 1},
      );
    });

    test('combination runes replace the standard recipe when preferred', () {
      final state = mage().setUseCombinationRunes(enabled: true);
      expect(state.spellSelection.useCombinationRunes, isTrue);
      expect(
        state.runeCost(attackSpell('melvorD:WaterStrike'), noModifiers()),
        {rune('Mist'): 1, rune('Mind'): 1},
      );
      // Spells without a combination recipe keep their standard runes.
      expect(state.runeCost(attackSpell('melvorD:WindStrike'), noModifiers()), {
        rune('Air'): 2,
        rune('Mind'): 1,
      });
    });

    test('casts remaining counts the attack spell and aura together', () {
      ItemStack stack(String name, int count) =>
          ItemStack(item('melvorD:${name}_Rune'), count: count);
      final state = mage(
        items: [stack('Air', 10), stack('Mind', 10), stack('Light', 10)],
      );
      // Wind Strike: 2 air + 1 mind per attack.
      expect(state.castsRemaining(noModifiers()), 5);
      // Surge I adds 3 air + 1 light, so each attack takes 5 air.
      final surging = state.toggleAura(aura('melvorF:SurgeI'));
      expect(surging.castsRemaining(noModifiers()), 2);
      // Melee attacks cost no runes.
      expect(
        state
            .copyWith(equipment: const Equipment.empty())
            .castsRemaining(noModifiers()),
        isNull,
      );
    });
  });

  group('paying runes in combat', () {
    ItemStack runes(String name, int count) =>
        ItemStack(item('melvorD:${name}_Rune'), count: count);

    StateUpdateBuilder fight(GlobalState state, {required int ticks}) {
      final started = state.startAction(
        testRegistries.combatAction('Plant'),
        random: Random(0),
      );
      final builder = StateUpdateBuilder(started);
      consumeTicks(builder, ticks, random: Random(0));
      return builder;
    }

    test('each magic attack spends the attack spell runes', () {
      final builder = StateUpdateBuilder(
        mage(items: [runes('Air', 10), runes('Mind', 10)]),
      );
      expect(builder.payAttackRunes(StubModifierProvider(), Random(0)), isTrue);
      expect(builder.state.inventory.countById(rune('Air')), 8);
      expect(builder.state.inventory.countById(rune('Mind')), 9);
    });

    test('a short attack spell spends nothing and fails', () {
      final builder = StateUpdateBuilder(
        mage(items: [runes('Air', 1), runes('Mind', 10)]),
      );
      expect(
        builder.payAttackRunes(StubModifierProvider(), Random(0)),
        isFalse,
      );
      expect(builder.state.inventory.countById(rune('Mind')), 10);
    });

    // Player.attack (player.js) pays the aurora before it checks canAttack,
    // so an attack that fails for want of spell runes still pays it.
    test('a short attack spell still pays the aura', () {
      final state = mage(
        items: [runes('Air', 4), runes('Light', 1)],
      ).toggleAura(aura('melvorF:SurgeI'));
      final builder = StateUpdateBuilder(state);
      // Wind Strike needs a mind rune; Surge I takes 3 air and 1 light.
      expect(
        builder.payAttackRunes(StubModifierProvider(), Random(0)),
        isFalse,
      );
      expect(builder.state.inventory.countById(rune('Air')), 1);
      expect(builder.state.inventory.countById(rune('Light')), 0);
      expect(builder.state.activeAura, isNotNull);
    });

    test('a short attack spell with a short aura switches the aura off', () {
      final state = mage(
        items: [runes('Air', 10)],
      ).toggleAura(aura('melvorF:SurgeI'));
      final builder = StateUpdateBuilder(state);
      expect(
        builder.payAttackRunes(StubModifierProvider(), Random(0)),
        isFalse,
      );
      expect(builder.state.inventory.countById(rune('Air')), 10);
      expect(builder.state.activeAura, isNull);
    });

    test('melee attacks cost no runes', () {
      final builder = StateUpdateBuilder(mage(attackStyle: AttackStyle.stab));
      expect(builder.payAttackRunes(StubModifierProvider(), Random(0)), isTrue);
    });

    test('rune preservation can keep a cast free', () {
      final builder = StateUpdateBuilder(
        mage(items: [runes('Air', 100), runes('Mind', 100)]),
      );
      final modifiers = StubModifierProvider({'runePreservationChance': 80});
      final random = Random(1);
      for (var i = 0; i < 40; i++) {
        builder.payAttackRunes(modifiers, random);
      }
      // 80% preserved (the cap): about 8 of 40 casts spend 2 air each.
      final spent = 100 - builder.state.inventory.countById(rune('Air'));
      expect(spent, inInclusiveRange(2, 40));
    });

    test('the aura is paid each attack and switched off when short', () {
      final state = mage(
        items: [runes('Air', 10), runes('Mind', 10), runes('Light', 1)],
      ).toggleAura(aura('melvorF:SurgeI'));
      final builder = StateUpdateBuilder(state);
      // Wind Strike (2 air, 1 mind) plus Surge I (3 air, 1 light).
      expect(builder.payAttackRunes(StubModifierProvider(), Random(0)), isTrue);
      expect(builder.state.inventory.countById(rune('Air')), 5);
      expect(builder.state.inventory.countById(rune('Light')), 0);
      expect(builder.state.activeAura, isNotNull);
      // No light runes left: the attack still goes out, the aura goes off.
      expect(builder.payAttackRunes(StubModifierProvider(), Random(0)), isTrue);
      expect(builder.state.inventory.countById(rune('Air')), 3);
      expect(builder.state.activeAura, isNull);
    });

    test('a fight with no runes stops at the first attack', () {
      final builder = fight(mage(), ticks: 1000);
      expect(builder.stopReason, ActionStopReason.outOfRunes);
      expect(builder.state.activeActivity, isNull);
    });

    test('a fight stops once the runes run out', () {
      final builder = fight(
        mage(items: [runes('Air', 6), runes('Mind', 100)]),
        ticks: 10000,
      );
      expect(builder.stopReason, ActionStopReason.outOfRunes);
      // Three Wind Strikes were cast before the air ran out.
      expect(builder.state.inventory.countById(rune('Air')), 0);
      expect(builder.state.inventory.countById(rune('Mind')), 97);
    });
  });
}
