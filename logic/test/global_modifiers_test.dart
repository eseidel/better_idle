import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late WoodcuttingTree normalTree;

  setUpAll(() async {
    await loadTestRegistries();

    normalTree =
        testRegistries.woodcuttingAction('Normal Tree') as WoodcuttingTree;
  });

  group('globalItemDoublingChance', () {
    test('stacks with skillItemDoublingChance', () {
      const normalLogsId = MelvorId('melvorD:Normal_Logs');

      // 50% from skill + 50% from global = 100% effective doubling.
      final modifiers = StubModifierProvider({
        'skillItemDoublingChance': 50,
        'globalItemDoublingChance': 50,
      });

      final state = GlobalState.test(testRegistries);
      final builder = StateUpdateBuilder(state);
      final random = Random(42);

      rollAndCollectDrops(
        builder,
        normalTree,
        modifiers,
        random,
        const NoSelectedRecipe(),
      );

      // With 100% combined chance, should always double.
      final count = builder.state.inventory.countById(normalLogsId);
      expect(count, 2, reason: 'Should always double with 100% combined');
    });

    test('works alone without skillItemDoublingChance', () {
      const normalLogsId = MelvorId('melvorD:Normal_Logs');

      // 100% from global alone.
      final modifiers = StubModifierProvider({'globalItemDoublingChance': 100});

      final state = GlobalState.test(testRegistries);
      final builder = StateUpdateBuilder(state);
      final random = Random(42);

      rollAndCollectDrops(
        builder,
        normalTree,
        modifiers,
        random,
        const NoSelectedRecipe(),
      );

      final count = builder.state.inventory.countById(normalLogsId);
      expect(count, 2, reason: 'Should double with 100% global chance');
    });
  });

  // Skill.applyPrimaryProductMultipliers: the doubling roll, then
  // quantity *= 2 ** (doubleItemsSkill + bypassDoubleItemsSkill).
  group('doubleItemsSkill', () {
    const normalLogsId = MelvorId('melvorD:Normal_Logs');

    int logsWith(Map<String, num> values) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        normalTree,
        StubModifierProvider(values),
        Random(42),
        const NoSelectedRecipe(),
      );
      return builder.state.inventory.countById(normalLogsId);
    }

    test('multiplies the primary product by a power of 2', () {
      expect(logsWith({'doubleItemsSkill': 1}), 2);
      expect(logsWith({'doubleItemsSkill': 2}), 4);
    });

    test('multiplies after the doubling roll', () {
      expect(
        logsWith({'doubleItemsSkill': 1, 'skillItemDoublingChance': 100}),
        4,
      );
    });

    test('is not a doubling chance', () {
      expect(
        normalTree.doublingChance(
          StubModifierProvider({'doubleItemsSkill': 1}),
        ),
        0,
      );
    });
  });

  // Melvor doubles only the primary product (modifyPrimaryProductQuantity),
  // plus Thieving's loot, mining gems and Astrology's items on the chance.
  group('what item doubling applies to', () {
    test('a Bird Nest is never doubled', () {
      const birdNestId = MelvorId('melvorD:Bird_Nest');
      const normalLogsId = MelvorId('melvorD:Normal_Logs');
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        normalTree,
        StubModifierProvider({
          'skillItemDoublingChance': 100,
          'randomProductChance': 100,
        }),
        Random(42),
        const NoSelectedRecipe(),
      );
      expect(builder.state.inventory.countById(normalLogsId), 2);
      expect(builder.state.inventory.countById(birdNestId), 1);
    });

    test('each kind of drop', () {
      final drops = testRegistries.drops;
      final rare = drops
          .forSkill(Skill.woodcutting)
          .whereType<RareDrop>()
          .first;
      expect(normalTree.doublingOf(rare), ItemDoubling.none);
      expect(
        normalTree.doublingOf(normalTree.randomProducts.first),
        ItemDoubling.none,
      );
      expect(
        normalTree.doublingOf(const Drop(MelvorId('melvorD:Normal_Logs'))),
        ItemDoubling.primary,
      );

      final copper = testRegistries.miningAction('Copper');
      expect(copper.doublingOf(drops.miningGems), ItemDoubling.chance);

      final man = testRegistries.thievingAction('Man');
      for (final drop in man.rewardsForSelection(const NoSelectedRecipe())) {
        expect(man.doublingOf(drop), ItemDoubling.chance);
      }
      expect(man.doublingOf(rare), ItemDoubling.none);
    });
  });

  group('nonCombatSkillXP', () {
    test('applies XP bonus to non-combat skills', () {
      final state = GlobalState.test(testRegistries);

      // +50% XP bonus for non-combat skills
      final modifiers = StubModifierProvider({'nonCombatSkillXP': 50});
      final base = xpPerAction(state, normalTree, StubModifierProvider());

      final boosted = xpPerAction(state, normalTree, modifiers);

      // 50% increase: boosted should be ~1.5x base.
      expect(boosted.xp, greaterThan(base.xp));
      expect(boosted.xp, base.xp * 1.5);
    });

    // Skill.modifyXP multiplies without rounding, and Skill.addXP adds the
    // fraction: a Normal Tree's 10 XP at +3% is 10.3, not 10.
    test('keeps the fraction a small bonus gives', () {
      final state = GlobalState.test(testRegistries);
      final modifiers = StubModifierProvider({'nonCombatSkillXP': 3});
      final perAction = xpPerAction(state, normalTree, modifiers);
      expect(perAction.xp, closeTo(10.3, 1e-9));

      final builder = StateUpdateBuilder(state)
        ..addActionXp(normalTree, perAction, times: 3);
      expect(
        builder.state.skillState(Skill.woodcutting).xp,
        closeTo(30.9, 1e-9),
      );
    });

    test('stacks with skillXP modifier', () {
      final state = GlobalState.test(testRegistries);

      // +20% from skillXP and +30% from nonCombatSkillXP = +50% total.
      final stacked = StubModifierProvider({
        'skillXP': 20,
        'nonCombatSkillXP': 30,
      });
      final separate50 = StubModifierProvider({'skillXP': 50});

      final stackedXp = xpPerAction(state, normalTree, stacked);
      final separate50Xp = xpPerAction(state, normalTree, separate50);

      expect(stackedXp.xp, separate50Xp.xp);
    });
  });

  group('altMagicSkillXP', () {
    test('applies XP bonus to alt magic actions', () {
      final altMagicActions = testRegistries.altMagic.actions;
      if (altMagicActions.isEmpty) {
        // Skip if no alt magic actions in test data.
        return;
      }
      final altAction = altMagicActions.first;
      final state = GlobalState.test(testRegistries);

      final base = xpPerAction(state, altAction, StubModifierProvider());
      final boosted = xpPerAction(
        state,
        altAction,
        StubModifierProvider({'altMagicSkillXP': 100}),
      );

      // +100% XP: boosted should be 2x base.
      expect(boosted.xp, base.xp * 2);
    });

    test('does not apply to non-alt-magic skills', () {
      final state = GlobalState.test(testRegistries);

      final base = xpPerAction(state, normalTree, StubModifierProvider());
      final withAltMagicMod = xpPerAction(
        state,
        normalTree,
        StubModifierProvider({'altMagicSkillXP': 100}),
      );

      // Alt magic XP mod should not affect woodcutting.
      expect(withAltMagicMod.xp, base.xp);
    });
  });

  group('flatMasteryTokens', () {
    test('masteryTokenOdds drops 1 token normally, more with the bonus', () {
      final odds = masteryTokenOdds(
        testRegistries,
        Skill.woodcutting,
        realm: Realm.melvor,
        unlockedActions: 185,
        modifiers: StubModifierProvider(),
      )!;
      expect(odds.chance, closeTo(0.01, 1e-12));
      expect(odds.count, 1);
      final bonus = masteryTokenOdds(
        testRegistries,
        Skill.woodcutting,
        realm: Realm.melvor,
        unlockedActions: 185,
        modifiers: StubModifierProvider({'flatMasteryTokens': 2}),
      )!;
      expect(bonus.count, 3);
    });

    test('masteryTokenOdds is null outside the Melvor realm', () {
      expect(
        masteryTokenOdds(
          testRegistries,
          Skill.woodcutting,
          realm: Realm.abyssal,
          unlockedActions: 185,
          modifiers: StubModifierProvider(),
        ),
        isNull,
      );
    });

    test('flatMasteryTokens bonus is applied in rollAndCollectDrops', () {
      const wcTokenId = MelvorId('melvorD:Mastery_Token_Woodcutting');

      final modifiers = StubModifierProvider({'flatMasteryTokens': 2});

      // Give max WC level so all actions unlocked for higher drop rate.
      // Use a targeted approach: find a seed that drops a token first.
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.woodcutting: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );

      // First find a seed that produces a token drop.
      late int goodSeed;
      var found = false;
      for (var i = 0; i < 50000; i++) {
        final builder = StateUpdateBuilder(state);
        rollAndCollectDrops(
          builder,
          normalTree,
          StubModifierProvider(),
          Random(i),
          const NoSelectedRecipe(),
        );
        if (builder.state.inventory.countById(wcTokenId) > 0) {
          goodSeed = i;
          found = true;
          break;
        }
      }

      expect(found, isTrue, reason: 'Should find a seed that drops a token');

      // Now use the same seed with flatMasteryTokens modifier.
      final builder = StateUpdateBuilder(state);
      rollAndCollectDrops(
        builder,
        normalTree,
        modifiers,
        Random(goodSeed),
        const NoSelectedRecipe(),
      );
      final count = builder.state.inventory.countById(wcTokenId);
      expect(count, 3, reason: 'Token should be 1 base + 2 flat bonus');
    });

    test('does not add bonus when no token drops', () {
      const wcTokenId = MelvorId('melvorD:Mastery_Token_Woodcutting');

      final modifiers = StubModifierProvider({'flatMasteryTokens': 5});

      // At level 1, drop rate is ~1/18500, so most trials produce no token.
      final state = GlobalState.test(testRegistries);
      final builder = StateUpdateBuilder(state);
      rollAndCollectDrops(
        builder,
        normalTree,
        modifiers,
        Random(42),
        const NoSelectedRecipe(),
      );
      final count = builder.state.inventory.countById(wcTokenId);
      expect(count, 0, reason: 'No bonus without a token drop');
    });
  });

  group('combatLootDoublingChance', () {
    test('modifier accessor returns expected value', () {
      final modifiers = StubModifierProvider({'combatLootDoublingChance': 100});
      expect(modifiers.combatLootDoublingChance, 100);
    });

    test('combat loot also doubles with globalItemDoublingChance', () {
      // Melvor: CombatManager.getLootDoublingChance adds
      // globalItemDoublingChance (Ring of Wealth) to combatLootDoublingChance.
      final modifiers = StubModifierProvider({
        'combatLootDoublingChance': 5,
        'globalItemDoublingChance': 10,
      });
      final cow = testRegistries.combatAction('Cow');
      expect(combatLootDoublingPercent(modifiers, cow), 15);
    });

    test('doubleItemsChanceAgainstDamageType counts for the monster type', () {
      // Melvor: getLootDoublingChance queries it with the monster's
      // damageType.modQuery.
      ModifierProvider providerScopedTo(DamageType type) {
        final ring = Item(
          id: const MelvorId('test:typedDoublingRing'),
          name: 'Typed Doubling Ring',
          itemType: 'Equipment',
          sellsFor: 0,
          validSlots: const [EquipmentSlot.ring],
          modifiers: ModifierDataSet([
            ModifierData(
              name: 'doubleItemsChanceAgainstDamageType',
              entries: [
                ModifierEntry(
                  value: 3,
                  scope: ModifierScope(damageTypeId: type.id),
                ),
              ],
            ),
          ]),
        );
        return GlobalState.test(
          testRegistries,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.ring: ring},
          ),
        ).createCombatModifierProvider(
          conditionContext: ConditionContext.empty,
        );
      }

      final cow = testRegistries.combatAction('Cow');
      expect(cow.damageType, DamageType.normal);
      expect(
        combatLootDoublingPercent(providerScopedTo(DamageType.normal), cow),
        3,
      );
      expect(
        combatLootDoublingPercent(providerScopedTo(DamageType.abyssal), cow),
        0,
      );
    });
  });

  group('doublingChance combines all sources', () {
    test('SkillAction.doublingChance sums the skill and global chances', () {
      // 30% skill + 20% global = 50%; doubleItemsSkill is a multiplier.
      final modifiers = StubModifierProvider({
        'skillItemDoublingChance': 30,
        'globalItemDoublingChance': 20,
        'doubleItemsSkill': 1,
      });

      expect(normalTree.doublingChance(modifiers), closeTo(0.5, 0.001));
      expect(normalTree.itemMultiplier(modifiers), 2);
      expect(normalTree.expectedPrimaryMultiplier(modifiers), closeTo(3, 1e-9));
    });

    test('clamps to 1.0 when total exceeds 100%', () {
      final modifiers = StubModifierProvider({
        'skillItemDoublingChance': 80,
        'globalItemDoublingChance': 80,
      });

      final chance = normalTree.doublingChance(modifiers);
      expect(chance, 1.0);
    });
  });
}
