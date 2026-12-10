import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  GameMode mode(String id) => testRegistries.gameModes.byId(MelvorId(id));
  GameMode hardcore() => mode('melvorF:Hardcore');
  GameMode standard() => testRegistries.gameModes.standard;

  // A Bronze Helmet in the helmet slot, so the death penalty has something
  // it may take.
  Equipment helmetOnly() {
    final helmet = testRegistries.items.byName('Bronze Helmet');
    return Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {EquipmentSlot.helmet: helmet},
    );
  }

  /// Fights [monsterName] on one hit point with no food until the fight
  /// stops.
  GlobalState fightToTheDeath(GameMode gameMode, String monsterName) {
    final monster = testRegistries.combatAction(monsterName);
    final random = Random(1);
    var state = GlobalState.test(
      testRegistries,
      gameMode: gameMode,
      skillStates: const {
        Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0),
      },
      health: const HealthState(lostHp: 99),
    );
    state = state.startAction(monster, random: random);
    final builder = StateUpdateBuilder(state);
    consumeTicksUntil(
      builder,
      random: random,
      stopCondition: (s) => s.activeActivity == null,
      maxTicks: 100000,
    );
    return builder.build();
  }

  group('permadeath', () {
    test('dying in Hardcore leaves a gravestone and ends the game', () {
      final state = fightToTheDeath(hardcore(), 'Black Dragon');
      expect(state.isGameOver, isTrue);
      expect(state.gravestone!.killedBy, 'Black Dragon');
      expect(state.activeActivity, isNull);
    });

    test('dying in Standard is not the end', () {
      final state = fightToTheDeath(standard(), 'Black Dragon');
      expect(state.isGameOver, isFalse);
      expect(state.gravestone, isNull);
    });

    test('killPlayer in Hardcore takes no equipment', () {
      final builder = StateUpdateBuilder(
        GlobalState.test(
          testRegistries,
          gameMode: hardcore(),
          equipment: helmetOnly(),
          health: const HealthState(lostHp: 100),
        ),
      )..killPlayer(Random(0), killedBy: 'Thieving');
      final state = builder.build();
      expect(state.gravestone, const Gravestone(killedBy: 'Thieving'));
      expect(state.equipment.gearInSlot(EquipmentSlot.helmet), isNotNull);
      expect(builder.changes.deathCount, 1);
    });

    test('killPlayer outside permadeath applies the death penalty', () {
      // Seeds that roll the helmet slot lose it; any roll records the death.
      final builder = StateUpdateBuilder(
        GlobalState.test(
          testRegistries,
          equipment: helmetOnly(),
          health: const HealthState(lostHp: 100),
        ),
      )..killPlayer(Random(0), killedBy: 'Cow');
      final state = builder.build();
      expect(state.isGameOver, isFalse);
      expect(builder.changes.deathCount, 1);
    });

    group('revival (Melvor: Player.processDeath)', () {
      const protectItem = Prayer.protectItemId;
      const thickSkin = MelvorId('melvorD:Thick_Skin');

      GlobalState dieWith({Equipment? equipment}) {
        final builder = StateUpdateBuilder(
          GlobalState.test(
            testRegistries,
            skillStates: const {
              // Level 20 Hitpoints: 200 max HP.
              Skill.hitpoints: SkillState(xp: 4470, masteryPoolXp: 0),
            },
            equipment: equipment ?? const Equipment.empty(),
            health: const HealthState(lostHp: 200),
            prayer: PrayerState(points: 100, active: {protectItem, thickSkin}),
          ),
        )..killPlayer(Random(0), killedBy: 'Cow');
        return builder.build();
      }

      test('comes back at floor(maxHP * 0.2), regenerating', () {
        final state = dieWith();
        expect(state.maxPlayerHp, 200);
        expect(state.playerHp, 40);
        expect(state.health.hpRegenTicksRemaining, greaterThan(0));
      });

      test('turns every prayer off', () {
        expect(dieWith().prayer.active, isEmpty);
      });

      test('keeps Protect Item on while it is free', () {
        // Gold Diamond Ring: freeProtectItem (Player.disableActivePrayers).
        final ring = testRegistries.items.byName('Gold Diamond Ring');
        final state = dieWith(
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.ring: ring},
          ),
        );
        expect(state.prayer.active, {protectItem});
      });
    });

    test('a dead save does not advance and cannot start actions', () {
      final dead = GlobalState.test(
        testRegistries,
        gameMode: hardcore(),
        health: const HealthState(lostHp: 5),
        gravestone: const Gravestone(killedBy: 'Cow'),
      );
      final builder = StateUpdateBuilder(dead);
      final reason = consumeTicksUntil(
        builder,
        random: Random(0),
        stopCondition: (_) => false,
        maxTicks: 1000,
      );
      expect(reason, ConsumeTicksStopReason.gameOver);
      expect(builder.ticksElapsed, 0);

      expect(
        () => dead.startAction(
          testRegistries.woodcuttingAction('Normal Tree'),
          random: Random(0),
        ),
        throwsStateError,
      );
    });

    test('the gravestone round-trips through JSON', () {
      final state = GlobalState.test(
        testRegistries,
        gameMode: hardcore(),
        gravestone: const Gravestone(killedBy: 'Black Dragon'),
      );
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.gravestone, state.gravestone);
      expect(loaded.isGameOver, isTrue);
    });
  });

  group('hit point regeneration', () {
    GlobalState hurt(GameMode gameMode) => GlobalState.test(
      testRegistries,
      gameMode: gameMode,
      skillStates: const {
        Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0),
      },
      health: const HealthState(lostHp: 5, hpRegenTicksRemaining: 100),
    );

    test('Standard regenerates over time', () {
      final state = hurt(standard());
      expect(state.isRegeneratingHp, isTrue);
      expect(state.hasActiveBackgroundTimers, isTrue);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: Random(0));
      expect(builder.state.health.lostHp, 4);
    });

    test('Hardcore never regenerates', () {
      final state = hurt(hardcore());
      expect(state.isRegeneratingHp, isFalse);
      expect(state.hasActiveBackgroundTimers, isFalse);
      final builder = StateUpdateBuilder(state);
      final next = consumeTicks(builder, 1000, random: Random(0));
      expect(builder.state.health.lostHp, 5);
      expect(next, isNull);
    });
  });

  group('combat triangle', () {
    // Values from CombatTriangleSet.normalSetData in combatTriangle.js.
    test('Hardcore punishes a disadvantage harder than Standard', () {
      final standardMods = CombatTriangle.getModifiers(
        CombatType.melee,
        AttackType.magic,
      );
      final hardcoreMods = CombatTriangle.getModifiers(
        CombatType.melee,
        AttackType.magic,
        type: CombatTriangleType.hardcore,
      );
      expect(standardMods.damageModifier, 0.85);
      expect(standardMods.damageReductionModifier, 0.75);
      expect(hardcoreMods.damageModifier, 0.75);
      expect(hardcoreMods.damageReductionModifier, 0.5);
    });

    test('Hardcore advantage matches Standard', () {
      final mods = CombatTriangle.getModifiers(
        CombatType.ranged,
        AttackType.magic,
        type: CombatTriangleType.hardcore,
      );
      expect(mods.damageModifier, 1.1);
      expect(mods.damageReductionModifier, 1.25);
    });

    test('inverted Hardcore flips who wins', () {
      final mods = CombatTriangle.getModifiers(
        CombatType.melee,
        AttackType.ranged,
        type: CombatTriangleType.invertedHardcore,
      );
      expect(mods.damageModifier, 0.75);
      expect(mods.damageReductionModifier, 0.75);
    });

    test('same type is neutral in every triangle', () {
      for (final type in CombatTriangleType.values) {
        final mods = CombatTriangle.getModifiers(
          CombatType.magic,
          AttackType.magic,
          type: type,
        );
        expect(mods.damageModifier, 1);
        expect(mods.damageReductionModifier, 1);
      }
    });
  });

  group('shop buy limits', () {
    const bankSlotId = MelvorId('melvorD:Extra_Bank_Slot');

    test('Hardcore caps extra bank slots at 88', () {
      final bankSlot = testRegistries.shop.byId(bankSlotId)!;
      expect(bankSlot.buyLimitIn(standard()), isNull);
      expect(bankSlot.buyLimitIn(hardcore()), 88);
    });

    test('purchases stop at the mode limit', () {
      GlobalState withSlots(GameMode gameMode) => GlobalState.test(
        testRegistries,
        gameMode: gameMode,
        gp: 1000000000,
        shop: ShopState(purchaseCounts: {bankSlotId: 88}),
      );
      final bankSlot = testRegistries.shop.byId(bankSlotId)!;

      final hardcoreState = withSlots(hardcore());
      expect(hardcoreState.shopPurchasesRemaining(bankSlot), 0);
      expect(
        () => hardcoreState.purchaseShopItem(bankSlotId),
        throwsStateError,
      );
      expect(
        testRegistries.shop.visiblePurchases(
          hardcoreState.shop.purchaseCounts,
          gameMode: hardcore(),
        ),
        isNot(contains(bankSlot)),
      );

      final standardState = withSlots(standard());
      expect(standardState.shopPurchasesRemaining(bankSlot), isNull);
      expect(
        standardState
            .purchaseShopItem(bankSlotId)
            .shop
            .purchaseCount(bankSlotId),
        89,
      );
    });
  });
}
