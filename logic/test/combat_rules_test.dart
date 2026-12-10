// cspell:words Abyssium
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

void main() {
  late Registries abyss;
  late Dungeon intoTheAbyss;
  late Dungeon approach;
  late CombatAction abyssalChicken;
  late Item abyssalSword;
  late Item abyssalDagger;
  late Item bronzeSword;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    intoTheAbyss = abyss.combat.dungeons.byId(
      const MelvorId('melvorItA:Into_The_Abyss'),
    );
    approach = abyss.combat.dungeons.byId(
      const MelvorId('melvorItA:The_Abyssal_Approach'),
    );
    abyssalChicken = abyss.combat.monsterById(
      const MelvorId('melvorItA:AbyssalChicken'),
    );
    abyssalSword = abyss.items.byId(const MelvorId('melvorItA:Abyssium_Sword'));
    abyssalDagger = abyss.items.byId(
      const MelvorId('melvorItA:Abyssium_Dagger'),
    );
    bronzeSword = abyss.items.byId(const MelvorId('melvorD:Bronze_Sword'));
  });

  Equipment holding(Item? weapon) => weapon == null
      ? const Equipment.empty()
      : const Equipment.empty().equipGear(weapon, EquipmentSlot.weapon).$1;

  /// A state fighting the first monster of Into the Abyss.
  GlobalState inTheAbyss({Item? weapon}) {
    final monsterId = intoTheAbyss.monsterIds.first;
    return GlobalState.test(
      abyss,
      equipment: holding(weapon),
      activeActivity: CombatActivity(
        context: SequenceCombatContext(
          sequenceType: SequenceType.dungeon,
          sequenceId: intoTheAbyss.id,
          currentMonsterIndex: 0,
          monsterIds: intoTheAbyss.monsterIds,
        ),
        progress: CombatProgressState(
          monsterHp: abyss.combat.monsterById(monsterId).maxHp(10),
          playerAttackTicksRemaining: 24,
          monsterAttackTicksRemaining: 24,
        ),
        progressTicks: 0,
        totalTicks: 24,
      ),
    );
  }

  group('combat triangle sets (CombatTriangleSet)', () {
    test('Into the Abyss defines Reversed, which flips each matchup', () {
      final reversed =
          abyss.combatTriangleSets[const MelvorId('melvorItA:Reversed')];
      expect(reversed.id, const MelvorId('melvorItA:Reversed'));
      const standard = CombatTriangleType.standard;
      // Normal: melee beats ranged. Reversed: ranged beats melee.
      expect(
        CombatTriangleSet.normal.entry(
          CombatType.melee,
          CombatType.ranged,
          standard,
        ),
        (1.1, 1.25),
      );
      expect(reversed.entry(CombatType.melee, CombatType.ranged, standard), (
        0.85,
        0.95,
      ));
      expect(reversed.entry(CombatType.ranged, CombatType.melee, standard), (
        1.1,
        1.25,
      ));
      expect(
        reversed.entry(
          CombatType.magic,
          CombatType.melee,
          CombatTriangleType.hardcore,
        ),
        (0.75, 0.5),
      );
      expect(
        reversed.entry(CombatType.magic, CombatType.magic, standard),
        isNull,
      );
    });

    test('an unknown or missing id reads the normal set', () {
      expect(abyss.combatTriangleSets[null], CombatTriangleSet.normal);
      expect(
        abyss.combatTriangleSets[const MelvorId('melvorD:Missing')],
        CombatTriangleSet.normal,
      );
    });

    test('fights in Into the Abyss use the reversed triangle', () {
      const melee = AttackType.melee;
      final out = GlobalState.test(abyss);
      expect(out.combatTriangle(CombatType.ranged, melee).damageModifier, 0.85);
      final inside = inTheAbyss(weapon: abyssalSword);
      expect(inside.fightZone, intoTheAbyss);
      expect(
        inside.combatTriangle(CombatType.ranged, melee).damageModifier,
        1.1,
      );
    });
  });

  group('zone rules (CombatArea)', () {
    test('parse allowed damage types and the triangle set', () {
      expect(intoTheAbyss.rules.allowedDamageTypes, {DamageType.abyssal});
      expect(
        intoTheAbyss.rules.combatTriangleSetId,
        const MelvorId('melvorItA:Reversed'),
      );
      expect(approach.rules.allowedDamageTypes, {DamageType.normal});
      expect(approach.rules.combatTriangleSetId, isNull);

      final farmlands = abyss.combat.areas.byId(
        const MelvorId('melvorD:Farmlands'),
      )!;
      expect(farmlands.rules, same(ZoneCombatRules.none));
      expect(farmlands.rules.allows(DamageType.eternal), isTrue);
    });
  });

  group('damage type entry (CombatManager.isDamageTypeBlockedFromArea)', () {
    test('Into the Abyss turns away Normal damage', () {
      final ready = GlobalState.test(
        abyss,
        equipment: holding(bronzeSword),
      ).meetingEntryRequirementsOf(intoTheAbyss);
      expect(
        ready.zoneDamageTypeError(intoTheAbyss),
        'Into the Abyss only allows Abyssal Damage',
      );
      expect(
        () => ready.startDungeon(intoTheAbyss, random: Random(0)),
        throwsStateError,
      );

      final armed = ready.copyWith(equipment: holding(abyssalSword));
      expect(armed.zoneDamageTypeError(intoTheAbyss), isNull);
      expect(
        armed.startDungeon(intoTheAbyss, random: Random(0)).fightZone,
        intoTheAbyss,
      );
    });

    test('a monster immune to the damage dealt cannot be fought '
        '(isDamageTypeBlockedFromMonster)', () {
      final unarmed = GlobalState.test(abyss);
      expect(
        unarmed.monsterDamageTypeError(abyssalChicken),
        'Abyssal Chicken is immune to Normal Damage',
      );
      expect(
        () => unarmed.startAction(abyssalChicken, random: Random(0)),
        throwsStateError,
      );
      final armed = unarmed.copyWith(equipment: holding(abyssalSword));
      expect(armed.monsterDamageTypeError(abyssalChicken), isNull);
    });
  });

  group('mid-fight damage type (Player.checkDamageTypeEquipRestrictions)', () {
    /// Fighting the Abyssal Chicken, which only Abyssal damage hurts, with
    /// a second equipment set bought and empty.
    GlobalState fightingChicken() => GlobalState.test(
      abyss,
      equipment: holding(abyssalSword),
      shop: const ShopState.empty().withPurchase(
        const MelvorId('melvorD:Extra_Equipment_Set_I'),
      ),
      activeActivity: CombatActivity(
        context: MonsterCombatContext(monsterId: abyssalChicken.id.localId),
        progress: CombatProgressState(
          monsterHp: abyssalChicken.maxHp(10),
          playerAttackTicksRemaining: 24,
          monsterAttackTicksRemaining: 24,
        ),
        progressTicks: 0,
        totalTicks: 24,
      ),
    );

    test('keeps a weapon the monster is not immune to in hand', () {
      final state = fightingChicken();
      const immune = 'Abyssal Chicken is immune to Normal Damage';
      expect(state.gearSlotChangeError(EquipmentSlot.weapon), immune);
      expect(
        state.gearSlotChangeError(
          EquipmentSlot.weapon,
          replacement: bronzeSword,
        ),
        immune,
      );
      expect(
        state.gearSlotChangeError(
          EquipmentSlot.weapon,
          replacement: abyssalDagger,
        ),
        isNull,
      );
      // Other slots never change the damage type.
      expect(state.gearSlotChangeError(EquipmentSlot.helmet), isNull);
    });

    test('blocks switching to a set without an allowed weapon', () {
      expect(
        fightingChicken().equipmentSetSwitchError(1),
        'Abyssal Chicken is immune to Normal Damage',
      );
    });

    test("the fight's area must allow the new damage type", () {
      final state = inTheAbyss(weapon: abyssalSword);
      expect(
        state.damageTypeChangeError(DamageType.normal),
        'Into the Abyss only allows Abyssal Damage',
      );
      expect(state.damageTypeChangeError(DamageType.abyssal), isNull);
    });

    test('nothing is restricted out of combat', () {
      final state = GlobalState.test(abyss, equipment: holding(abyssalSword));
      expect(state.damageTypeChangeError(DamageType.normal), isNull);
      expect(state.gearSlotChangeError(EquipmentSlot.weapon), isNull);
    });
  });
}
