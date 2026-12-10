import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Creates a test item equipped in the ring slot with the given modifiers.
Item _testRing(List<ModifierData> modifiers) {
  return Item(
    id: const MelvorId('test:combatCurrencyRing'),
    name: 'Test Ring',
    itemType: 'Equipment',
    sellsFor: 0,
    validSlots: const [EquipmentSlot.ring],
    modifiers: ModifierDataSet(modifiers),
  );
}

/// Equips the given ring on a high-combat-skill state and starts combat
/// against [monster]. Returns the resulting state.
GlobalState _startCombatWithRing(
  Item ring,
  CombatAction monster,
  Random random, {
  SlayerTask? slayerTask,
}) {
  const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
  return GlobalState.test(
    testRegistries,
    skillStates: const {
      Skill.hitpoints: highSkill,
      Skill.attack: highSkill,
      Skill.strength: highSkill,
      Skill.defence: highSkill,
      Skill.slayer: highSkill,
    },
    equipment: Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {EquipmentSlot.ring: ring},
    ),
    slayerTask: slayerTask,
  ).startAction(monster, random: random);
}

/// Runs combat for a fixed number of ticks and returns the GP earned.
int _runCombatForGp(
  GlobalState initialState,
  Random random, {
  int ticks = 50000,
}) {
  final builder = StateUpdateBuilder(initialState);
  consumeTicks(builder, ticks, random: random);
  return builder.build().currency(Currency.gp);
}

/// Runs combat for a fixed number of ticks and returns slayer coins earned.
int _runCombatForSc(
  GlobalState initialState,
  Random random, {
  int ticks = 50000,
}) {
  final builder = StateUpdateBuilder(initialState);
  consumeTicks(builder, ticks, random: random);
  return builder.build().currency(Currency.slayerCoins);
}

void main() {
  setUpAll(loadTestRegistries);

  // Use Plant: 2 HP, guaranteed quick kills, and has GP drops (1-5).
  late CombatAction plant;

  setUp(() {
    plant = testRegistries.combatAction('Plant');
  });

  group('currencyGainFromCombat', () {
    test('increases GP from monster kills', () {
      // Run long enough to get multiple kills for a clear signal.
      final noModRing = _testRing(const []);
      final baseGp = _runCombatForGp(
        _startCombatWithRing(noModRing, plant, Random(42)),
        Random(42),
      );

      // With 100% currencyGainFromCombat.
      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromCombat',
          entries: [ModifierEntry(value: 100)],
        ),
      ]);
      final modGp = _runCombatForGp(
        _startCombatWithRing(ring, plant, Random(42)),
        Random(42),
      );

      // With 100% bonus, GP should be roughly double the base.
      expect(modGp, greaterThan(baseGp));
    });
  });

  group('currencyGainFromMonsterDrops', () {
    test('increases GP from monster kills', () {
      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromMonsterDrops',
          entries: [ModifierEntry(value: 100)],
        ),
      ]);
      final baseGp = _runCombatForGp(
        _startCombatWithRing(_testRing(const []), plant, Random(42)),
        Random(42),
      );
      final modGp = _runCombatForGp(
        _startCombatWithRing(ring, plant, Random(42)),
        Random(42),
      );
      expect(modGp, greaterThan(baseGp));
    });
  });

  group('currencyGainFromSlayerTaskMonsterDrops', () {
    test('applies extra GP only when fighting slayer task monster', () {
      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromSlayerTaskMonsterDrops',
          entries: [ModifierEntry(value: 200)],
        ),
      ]);

      // On slayer task for this monster.
      final task = SlayerTask(
        categoryId: const MelvorId('melvorF:Easy'),
        monsterId: plant.id.localId,
        killsRequired: 99999,
        killsCompleted: 0,
      );
      final onTaskGp = _runCombatForGp(
        _startCombatWithRing(ring, plant, Random(42), slayerTask: task),
        Random(42),
      );

      // Off task (no slayer task set).
      final offTaskGp = _runCombatForGp(
        _startCombatWithRing(ring, plant, Random(42)),
        Random(42),
      );

      // On-task should earn more GP from the extra modifier.
      expect(onTaskGp, greaterThan(offTaskGp));
    });

    test('does not apply when not on slayer task', () {
      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromSlayerTaskMonsterDrops',
          entries: [ModifierEntry(value: 200)],
        ),
      ]);
      // No slayer task - modifier should not apply.
      final withRingGp = _runCombatForGp(
        _startCombatWithRing(ring, plant, Random(42)),
        Random(42),
      );
      final noRingGp = _runCombatForGp(
        _startCombatWithRing(_testRing(const []), plant, Random(42)),
        Random(42),
      );
      // Should be same GP since modifier only applies on-task.
      expect(withRingGp, noRingGp);
    });
  });

  group('flatCurrencyGainFromMonsterDrops', () {
    test('adds flat GP per monster kill', () {
      final ring = _testRing(const [
        ModifierData(
          name: 'flatCurrencyGainFromMonsterDrops',
          entries: [ModifierEntry(value: 500)],
        ),
      ]);
      final modGp = _runCombatForGp(
        _startCombatWithRing(ring, plant, Random(42)),
        Random(42),
      );
      final baseGp = _runCombatForGp(
        _startCombatWithRing(_testRing(const []), plant, Random(42)),
        Random(42),
      );
      // Each kill adds 500 flat GP, so total should be much higher.
      expect(modGp, greaterThan(baseGp + 500));
    });
  });

  group('flatCurrencyGainOnEnemyHit', () {
    test('grants GP on each successful hit', () {
      final ring = _testRing(const [
        ModifierData(
          name: 'flatCurrencyGainOnEnemyHit',
          entries: [ModifierEntry(value: 10)],
        ),
      ]);
      final modGp = _runCombatForGp(
        _startCombatWithRing(ring, plant, Random(42)),
        Random(42),
      );
      final baseGp = _runCombatForGp(
        _startCombatWithRing(_testRing(const []), plant, Random(42)),
        Random(42),
      );
      // With the modifier, should earn more GP (from hits before kill).
      expect(modGp, greaterThan(baseGp));
    });
  });

  // Bank.getItemSalePrice: raw fish (and Raw Magic Fish) sell for
  // currencyGainFromRawFishSales percent more, rounded down.
  group('currencyGainFromRawFishSales', () {
    GlobalState seller() => GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {
          EquipmentSlot.ring: _testRing(const [
            ModifierData(
              name: 'currencyGainFromRawFishSales',
              entries: [ModifierEntry(value: 50)],
            ),
          ]),
        },
      ),
    );

    test('raises the price of raw fish', () {
      final shrimp = ItemStack(testItems.byName('Raw Shrimp'), count: 3);
      expect(seller().salePrice(shrimp), (shrimp.sellsFor * 1.5).floor());
      final magic = ItemStack(testItems.byId(rawMagicFishId), count: 1);
      expect(seller().salePrice(magic), (magic.sellsFor * 1.5).floor());
    });

    test('leaves cooked fish and logs alone', () {
      final shrimp = ItemStack(testItems.byName('Shrimp'), count: 3);
      expect(seller().salePrice(shrimp), shrimp.sellsFor);
      final logs = ItemStack(testItems.byName('Normal Logs'), count: 3);
      expect(seller().salePrice(logs), logs.sellsFor);
    });
  });

  group('currencyGainFromLogSales', () {
    test('increases GP when selling logs', () {
      // Find a log item from woodcutting.
      final tree = testRegistries.woodcutting.actions.first;
      final logItem = testRegistries.items.byId(tree.productId);
      final logStack = ItemStack(logItem, count: 10);
      final baseSellValue = logStack.sellsFor;

      // Create state with the ring equipped and logs in inventory.
      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromLogSales',
          entries: [ModifierEntry(value: 50)],
        ),
      ]);
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [logStack]),
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: ring},
        ),
      );

      state = state.sellItem(logStack);

      // Should earn 50% more than base sell value.
      final expectedGp = (baseSellValue * 1.5).round();
      expect(state.currency(Currency.gp), expectedGp);
    });

    test('does not apply to non-log items', () {
      // Find a non-log item.
      final bronzeSword = testRegistries.items.byName('Bronze Sword');
      final stack = ItemStack(bronzeSword, count: 1);
      final baseSellValue = stack.sellsFor;

      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromLogSales',
          entries: [ModifierEntry(value: 50)],
        ),
      ]);
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testRegistries.items, [stack]),
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: ring},
        ),
      );

      state = state.sellItem(stack);

      // Should earn exactly base sell value (no bonus).
      expect(state.currency(Currency.gp), baseSellValue);
    });
  });

  group('item category for log detection', () {
    test('woodcutting products have Woodcutting category', () {
      for (final tree in testRegistries.woodcutting.actions) {
        final item = testRegistries.items.byId(tree.productId);
        expect(item.category, 'Woodcutting');
      }
    });

    test('non-log items do not have Woodcutting category', () {
      final bronzeSword = testRegistries.items.byName('Bronze Sword');
      expect(bronzeSword.category, isNot('Woodcutting'));
    });
  });

  group('currency modifiers on slayer coins', () {
    test('currencyGainFromCombat increases slayer coins', () {
      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromCombat',
          entries: [ModifierEntry(value: 100)],
        ),
      ]);
      final task = SlayerTask(
        categoryId: const MelvorId('melvorF:Easy'),
        monsterId: plant.id.localId,
        killsRequired: 99999,
        killsCompleted: 0,
      );

      final baseSc = _runCombatForSc(
        _startCombatWithRing(
          _testRing(const []),
          plant,
          Random(42),
          slayerTask: task,
        ),
        Random(42),
      );
      final modSc = _runCombatForSc(
        _startCombatWithRing(ring, plant, Random(42), slayerTask: task),
        Random(42),
      );

      expect(modSc, greaterThan(baseSc));
    });
  });

  group('globalItemDoublingChance', () {
    test('doubles every monster drop at 100%', () {
      // Melvor: CombatManager.getLootDoublingChance. Cows always drop one
      // Bones, which the Amulet of Looting's autoLooting puts in the bank.
      final cow = testRegistries.combatAction('Cow');
      final ring = _testRing(const [
        ModifierData(
          name: 'globalItemDoublingChance',
          entries: [ModifierEntry(value: 100)],
        ),
        ModifierData(name: 'autoLooting', entries: [ModifierEntry(value: 1)]),
      ]);
      final builder = StateUpdateBuilder(
        _startCombatWithRing(ring, cow, Random(42)),
      );
      consumeTicks(builder, 5000, random: Random(42));
      final state = builder.build();

      final kills = state.statistics.monsterKillCount(cow.id.localId);
      expect(kills, greaterThan(0));
      final bones = testRegistries.items.byId(cow.bones!.itemId);
      expect(state.inventory.countOfItem(bones), 2 * kills);
    });
  });

  group('applyPercentBonus', () {
    test('returns base when percent is 0', () {
      expect(applyPercentBonus(100, 0), 100);
    });

    test('applies positive percentage', () {
      expect(applyPercentBonus(100, 50), 150);
    });

    test('applies negative percentage', () {
      expect(applyPercentBonus(100, -25), 75);
    });
  });

  // Player.rewardCurrencyForDamage, rewardCurrencyForKill, onBeingHit and
  // regen (player.js). Each is scoped to a currency, read per currency.
  group('currency-scoped combat rewards', () {
    ModifierData scoped(String name, num value, Currency currency) =>
        ModifierData(
          name: name,
          entries: [
            ModifierEntry(
              value: value,
              scope: ModifierScope(currencyId: currency.id),
            ),
          ],
        );

    int gpWith(List<ModifierData> modifiers, {int ticks = 3000}) =>
        _runCombatForGp(
          _startCombatWithRing(_testRing(modifiers), plant, Random(42)),
          Random(42),
          ticks: ticks,
        );

    test('currencyModifier reads only the asked currency', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.ring: _testRing([
              scoped(
                'currencyGainPerMagicDamageDealtOnSlayerTask',
                40,
                Currency.slayerCoins,
              ),
            ]),
          },
        ),
      );
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      const name = 'currencyGainPerMagicDamageDealtOnSlayerTask';
      // Each read twice: the second comes from the shared values' cache,
      // kept per currency apart from the any-currency and unscoped totals.
      for (var i = 0; i < 2; i++) {
        expect(modifiers.currencyModifier(name, Currency.slayerCoins), 40);
        expect(modifiers.currencyModifier(name, Currency.gp), 0);
        expect(modifiers.anyCurrencyModifier(name), 40);
        expect(modifiers.getModifier(name), 0);
      }
    });

    test('damage dealt pays the attack type modifier only', () {
      final base = gpWith(const []);
      final melee = gpWith([
        scoped('currencyGainPerMeleeDamageDealt', 2500, Currency.gp),
      ]);
      final ranged = gpWith([
        scoped('currencyGainPerRangedDamageDealt', 2500, Currency.gp),
      ]);
      expect(melee, greaterThan(base));
      expect(ranged, base);
    });

    test('kills pay a percent of the monster evasion', () {
      final base = gpWith(const []);
      final withKills = gpWith([
        scoped('currencyGainOnMonsterKillBasedOnEvasion', 15, Currency.gp),
      ]);
      expect(withKills, greaterThan(base));
    });

    test('being hit pays per point of resistance', () {
      const resistance = ModifierData(
        name: 'flatResistance',
        entries: [ModifierEntry(value: 10)],
      );
      final base = gpWith(const [resistance], ticks: 20000);
      final paid = gpWith([
        resistance,
        scoped('flatCurrencyGainWhenHitBasedOnResistance', 30, Currency.gp),
      ], ticks: 20000);
      // 30 GP per point of resistance (10) per hit taken.
      expect(paid - base, greaterThan(0));
      expect((paid - base) % 300, 0);
    });

    test('regeneration pays a percent of the displayed HP restored', () {
      final ring = _testRing([
        scoped('currencyGainOnRegenBasedOnHPGained', 1000, Currency.gp),
      ]);
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: ring},
        ),
        health: const HealthState(lostHp: 500, hpRegenTicksRemaining: 100),
      );
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: Random(1));
      final after = builder.build();
      final healed = 500 - after.health.lostHp;
      // 990 max HP regenerates 9; 0.9 displayed HP at 1000% is 9 GP.
      expect(healed, 9);
      expect(after.currency(Currency.gp), 9);
    });

    // #849: every combat currency payment goes through
    // CombatManager.addCurrency, which adds currencyGain,
    // currencyGainFromCombat and flatCurrencyGain.
    GlobalState regenerating(List<ModifierData> modifiers) => GlobalState.test(
      testRegistries,
      skillStates: const {
        Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
      },
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {
          EquipmentSlot.ring: _testRing([
            scoped('currencyGainOnRegenBasedOnHPGained', 1000, Currency.gp),
            ...modifiers,
          ]),
        },
      ),
      health: const HealthState(lostHp: 500, hpRegenTicksRemaining: 100),
    );

    int regenGp(List<ModifierData> modifiers) {
      final builder = StateUpdateBuilder(regenerating(modifiers));
      consumeTicks(builder, 100, random: Random(1));
      return builder.build().currency(Currency.gp);
    }

    test('regeneration currency takes the combat currency modifiers', () {
      // 9 GP base (see above), doubled by +100%.
      expect(regenGp([scoped('currencyGainFromCombat', 100, Currency.gp)]), 18);
      expect(regenGp([scoped('currencyGain', 50, Currency.gp)]), 13);
      expect(regenGp([scoped('flatCurrencyGain', 5, Currency.gp)]), 14);
    });

    test('being hit pays its currency plus flatCurrencyGain', () {
      const resistance = ModifierData(
        name: 'flatResistance',
        entries: [ModifierEntry(value: 10)],
      );
      final flat = scoped('flatCurrencyGain', 7, Currency.gp);
      final base = gpWith([resistance, flat], ticks: 20000);
      final paid = gpWith([
        resistance,
        flat,
        scoped('flatCurrencyGainWhenHitBasedOnResistance', 30, Currency.gp),
      ], ticks: 20000);
      // 300 GP per hit taken, plus 7 flat.
      expect(paid - base, greaterThan(0));
      expect((paid - base) % 307, 0);
    });

    test('lifesteal pays each currency it is scoped to', () {
      final ring = _testRing([
        const ModifierData(
          name: 'lifesteal',
          entries: [ModifierEntry(value: 100)],
        ),
        scoped('currencyGainFromLifesteal', 100, Currency.slayerCoins),
      ]);
      const highSkill = SkillState(xp: 13034431, masteryPoolXp: 0);
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
        },
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: ring},
        ),
        health: const HealthState(lostHp: 900),
      ).startAction(plant, random: Random(42));
      expect(_runCombatForSc(state, Random(42), ticks: 300), greaterThan(0));
    });
  });

  // #480: currency modifiers apply only to the currency they are scoped to
  // (Melvor queries every currency modifier with `currency.modQuery`).
  group('currency scope', () {
    ModifierData modifier(String name, num value, [Currency? currency]) =>
        ModifierData(
          name: name,
          entries: [
            ModifierEntry(
              value: value,
              scope: currency == null
                  ? null
                  : ModifierScope(currencyId: currency.id),
            ),
          ],
        );

    ModifierProvider providerWith(List<ModifierData> modifiers) =>
        GlobalState.test(
          testRegistries,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.ring: _testRing(modifiers)},
          ),
        ).createCombatModifierProvider(
          conditionContext: ConditionContext.empty,
        );

    const task = SlayerTask(
      categoryId: MelvorId('melvorF:Easy'),
      monsterId: MelvorId('melvorD:Plant'),
      killsRequired: 99999,
      killsCompleted: 0,
    );

    test('CombatManager.addCurrency: GP-only modifiers leave SC alone', () {
      final modifiers = providerWith([
        modifier('currencyGainFromCombat', 100, Currency.gp),
        modifier('flatCurrencyGain', 7, Currency.gp),
      ]);
      expect(combatCurrencyReward(modifiers, Currency.gp, 10), 27);
      expect(combatCurrencyReward(modifiers, Currency.slayerCoins, 10), 10);
    });

    test('SC-scoped currencyGain pays SC only; global reaches combat GP', () {
      final scOnly = providerWith([
        modifier('currencyGain', 50, Currency.slayerCoins),
      ]);
      expect(combatCurrencyReward(scOnly, Currency.slayerCoins, 10), 15);
      expect(combatCurrencyReward(scOnly, Currency.gp, 10), 10);

      final global = providerWith([modifier('currencyGain', 50)]);
      expect(combatCurrencyReward(global, Currency.gp, 10), 15);
      expect(combatCurrencyReward(global, Currency.slayerCoins, 10), 15);
    });

    test('rounds down and never pays below zero', () {
      final modifiers = providerWith([
        modifier('currencyGain', 25),
        modifier('flatCurrencyGain', -100),
      ]);
      expect(combatCurrencyReward(modifiers, Currency.gp, 10), 0);
      final plain = providerWith([modifier('currencyGain', 25)]);
      expect(combatCurrencyReward(plain, Currency.gp, 3), 3);
    });

    test('a task kill pays the category percent of max HP in SC', () {
      // Melvor: rewardSlayerTaskCurrency, Easy pays 10% of max HP.
      final sc = _runCombatForSc(
        _startCombatWithRing(
          _testRing(const []),
          plant,
          Random(42),
          slayerTask: task,
        ),
        Random(42),
        ticks: 3000,
      );
      final perKill = plant.maxHp(10) * 10 ~/ 100;
      expect(sc, greaterThan(0));
      expect(sc % perKill, 0);
    });

    test('GP monster-drop modifiers no longer raise task SC', () {
      final base = _runCombatForSc(
        _startCombatWithRing(
          _testRing(const []),
          plant,
          Random(42),
          slayerTask: task,
        ),
        Random(42),
        ticks: 3000,
      );
      final gpOnly = _runCombatForSc(
        _startCombatWithRing(
          _testRing([
            modifier(
              'currencyGainFromSlayerTaskMonsterDrops',
              200,
              Currency.gp,
            ),
            modifier('currencyGainFromCombat', 200, Currency.gp),
          ]),
          plant,
          Random(42),
          slayerTask: task,
        ),
        Random(42),
        ticks: 3000,
      );
      expect(gpOnly, base);
      final slayerTasks = _runCombatForSc(
        _startCombatWithRing(
          _testRing([modifier('currencyGainFromSlayerTasks', 100)]),
          plant,
          Random(42),
          slayerTask: task,
        ),
        Random(42),
        ticks: 3000,
      );
      expect(slayerTasks, base * 2);
    });
  });

  // CombatManager.dropEnemyCurrency: the drop's percent gains
  // currencyGainFromMonsterDropsBasedOnDebuffs times enemy.debuffCount.
  group('currencyGainFromMonsterDropsBasedOnDebuffs', () {
    ModifierAccessors modifiers(num value) => GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {
          EquipmentSlot.ring: _testRing([
            ModifierData(
              name: 'currencyGainFromMonsterDropsBasedOnDebuffs',
              entries: [ModifierEntry(value: value)],
            ),
          ]),
        },
      ),
    ).createCombatModifierProvider(conditionContext: ConditionContext.empty);

    test('adds its percent per debuff on the monster', () {
      final mods = modifiers(10);
      int drop(int debuffs) => monsterCurrencyDrop(
        mods,
        Currency.gp,
        100,
        isOnSlayerTask: false,
        monsterDebuffs: debuffs,
      );
      expect(drop(0), 100);
      expect(drop(1), 110);
      expect(drop(3), 130);
    });

    test('a cursed monster drops more', () {
      // Fight with Blinding I selected so every monster dies cursed.
      final ring = _testRing(const [
        ModifierData(
          name: 'currencyGainFromMonsterDropsBasedOnDebuffs',
          entries: [ModifierEntry(value: 100)],
        ),
      ]);
      GlobalState cursedFight(Item ring) {
        const magic = SkillState(xp: 1000000, masteryPoolXp: 0);
        MelvorId rune(String name) => MelvorId('melvorD:${name}_Rune');
        return GlobalState.test(
              testRegistries,
              skillStates: const {Skill.magic: magic, Skill.hitpoints: magic},
              attackStyle: AttackStyle.standard,
              inventory: Inventory.fromItems(testItems, [
                for (final name in ['Air', 'Mind', 'Body'])
                  ItemStack(testItems.byId(rune(name)), count: 10000),
              ]),
              equipment: Equipment(
                foodSlots: const [null, null, null],
                selectedFoodSlot: 0,
                gearSlots: {EquipmentSlot.ring: ring},
              ),
            )
            .toggleCurse(
              testRegistries.spells.curse(const MelvorId('melvorF:BlindingI'))!,
            )
            .startAction(plant, random: Random(42));
      }

      final base = _runCombatForGp(
        cursedFight(_testRing(const [])),
        Random(42),
        ticks: 5000,
      );
      final cursed = _runCombatForGp(
        cursedFight(ring),
        Random(42),
        ticks: 5000,
      );
      expect(cursed, greaterThan(base));
    });
  });

  // CombatManager.onEnemyDeath: with doubleSlayerTaskKillChance a task kill
  // is counted and paid for again.
  group('doubleSlayerTaskKillChance', () {
    SlayerTask task(int killsRequired) => SlayerTask(
      categoryId: const MelvorId('melvorF:Easy'),
      monsterId: plant.id.localId,
      killsRequired: killsRequired,
      killsCompleted: 0,
    );
    final doubler = _testRing(const [
      ModifierData(
        name: 'doubleSlayerTaskKillChance',
        entries: [ModifierEntry(value: 100)],
      ),
    ]);

    GlobalState fight(Item ring, int killsRequired) {
      final builder = StateUpdateBuilder(
        _startCombatWithRing(
          ring,
          plant,
          Random(1),
          slayerTask: task(killsRequired),
        ),
      );
      consumeTicks(builder, 3000, random: Random(1));
      return builder.build();
    }

    test('counts each kill twice and pays twice', () {
      final single = fight(_testRing(const []), 99999);
      final doubled = fight(doubler, 99999);
      final kills = doubled.statistics.monsterKillCount(plant.id.localId);
      expect(kills, greaterThan(0));
      expect(doubled.slayerTask!.killsCompleted, 2 * kills);
      expect(
        single.slayerTask!.killsCompleted,
        single.statistics.monsterKillCount(plant.id.localId),
      );
      final scPerKill =
          single.currency(Currency.slayerCoins) /
          single.statistics.monsterKillCount(plant.id.localId);
      expect(
        doubled.currency(Currency.slayerCoins),
        closeTo(2 * kills * scPerKill, 2 * kills),
      );
    });

    test('not past a task the first kill completed', () {
      final doubled = fight(doubler, 3);
      // Two kills finish a 3-kill task (2 + 2 would be 4): the task ends
      // after the second kill without a fourth count.
      expect(doubled.slayerTask, isNull);
      expect(
        doubled.statistics.monsterKillCount(plant.id.localId),
        greaterThan(1),
      );
    });
  });
}
