import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Finds an item whose modifiers contain the given modifier name.
Item _itemWithModifier(String modName) {
  return testRegistries.items.all.firstWhere(
    (item) => item.modifiers.modifiers.any((m) => m.name == modName),
    orElse: () => throw StateError('No item with modifier $modName found'),
  );
}

void main() {
  setUpAll(loadTestRegistries);

  /// High combat/agility skills.
  const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
  const highCombatSkills = {
    Skill.hitpoints: highSkill,
    Skill.attack: highSkill,
    Skill.strength: highSkill,
    Skill.defence: highSkill,
    Skill.slayer: highSkill,
  };

  SlayerTaskCategory easyCategory() {
    return testRegistries.slayer.taskCategories.all.firstWhere(
      (c) => c.name == 'Easy',
      orElse: () => testRegistries.slayer.taskCategories.all.first,
    );
  }

  group('slayerTaskLength modifier', () {
    test('obstacle with slayerTaskLength modifier increases kills', () {
      // The Cliff Climb obstacle has slayerTaskLength: 10 (adds 10%).
      final cliffClimb = testRegistries.agility.obstacles.firstWhere(
        (o) => o.modifiers.modifiers.any((m) => m.name == 'slayerTaskLength'),
        orElse: () =>
            throw StateError('No agility obstacle with slayerTaskLength found'),
      );

      final category = easyCategory();

      // Roll without the modifier.
      final stateWithout = GlobalState.test(
        testRegistries,
        skillStates: const {...highCombatSkills, Skill.agility: highSkill},
      );
      final taskWithout = stateWithout.rollSlayerTask(
        category: category,
        random: Random(42),
      );

      // Build the obstacle to activate its modifiers.
      var stateWith = GlobalState.test(
        testRegistries,
        skillStates: const {...highCombatSkills, Skill.agility: highSkill},
        currencies: const {Currency.gp: 10000000},
      );
      // Add items needed to build the obstacle.
      for (final entry in cliffClimb.recipe.inputs.entries) {
        final item = testRegistries.items.byId(entry.key);
        stateWith = stateWith.copyWith(
          inventory: stateWith.inventory.adding(
            ItemStack(item, count: entry.value * 2),
          ),
        );
      }
      stateWith = stateWith.withObstacleBuilt(cliffClimb);

      final taskWith = stateWith.rollSlayerTask(
        category: category,
        random: Random(42),
      );

      expect(taskWithout, isNotNull);
      expect(taskWith, isNotNull);
      // slayerTaskLength is positive, so killsRequired should increase.
      expect(
        taskWith!.killsRequired,
        greaterThan(taskWithout!.killsRequired),
        reason:
            'slayerTaskLength modifier should increase task kills '
            '(was ${taskWithout.killsRequired}, '
            'got ${taskWith.killsRequired})',
      );
    });

    // SlayerTask.getTaskLength: baseTaskLength + 4 * floor(random * level
    // + 1), then slayerTaskLength, rounded down.
    test('task length grows with the Slayer level', () {
      final category = easyCategory();
      final base = category.baseTaskLength;
      GlobalState atSlayer(int level, [Map<String, num> ring = const {}]) =>
          GlobalState.test(
            testRegistries,
            skillStates: {
              Skill.slayer: SkillState(
                xp: startXpForLevel(level),
                masteryPoolXp: 0,
              ),
            },
            equipment: ring.isEmpty
                ? const Equipment.empty()
                : ringWithModifier(ring.keys.single, ring.values.single),
          );

      // The lowest roll is one step of 4.
      expect(atSlayer(99).slayerTaskLength(category, FixedRandom(0)), base + 4);
      // The highest roll at level 99 is 99 steps.
      expect(
        atSlayer(99).slayerTaskLength(category, FixedRandom(0.999)),
        base + 4 * 99,
      );
      // At level 1 every roll is one step.
      expect(
        atSlayer(1).slayerTaskLength(category, FixedRandom(0.999)),
        base + 4,
      );
      // At level 50, a 0.5 roll is floor(25 + 1) = 26 steps.
      expect(
        atSlayer(50).slayerTaskLength(category, FixedRandom(0.5)),
        base + 4 * 26,
      );
      // +25% task length, rounded down.
      expect(
        atSlayer(50, const {
          'slayerTaskLength': 25,
        }).slayerTaskLength(category, FixedRandom(0.5)),
        ((base + 4 * 26) * 1.25).floor(),
      );
    });

    test('a rolled task uses the task length', () {
      final category = easyCategory();
      final state = GlobalState.test(
        testRegistries,
        skillStates: highCombatSkills,
      );
      final task = state.rollSlayerTask(category: category, random: Random(42));
      final level = state.skillState(Skill.slayer).skillLevel;
      expect(
        task!.killsRequired,
        inInclusiveRange(
          category.baseTaskLength + 4,
          category.baseTaskLength + 4 * level,
        ),
      );
    });
  });

  // Slayer.checkRequirements: with Auto Slayer off, a task can ask for a
  // monster whose area needs a slayer item once the item (or a skillcape
  // that bypasses it) has been found; it needn't be worn.
  group('slayer task monsters and slayer items', () {
    late CombatAction griffin;
    late SlayerTaskCategory category;

    setUp(() {
      griffin = testRegistries.combatAction('Griffin');
      category = testRegistries.slayer.taskCategories.all.firstWhere(
        (c) => switch (c.monsterSelection) {
          final CombatLevelSelection levels => levels.contains(
            griffin.combatLevel,
          ),
          _ => false,
        },
      );
    });

    GlobalState withFound(List<String> found, {Equipment? equipment}) {
      var inventory = Inventory.empty(testItems);
      for (final name in found) {
        inventory = inventory.adding(
          ItemStack(testItems.byName(name), count: 1),
        );
      }
      return GlobalState.test(
        testRegistries,
        skillStates: const {Skill.slayer: highSkill},
        equipment: equipment ?? const Equipment.empty(),
        inventory: inventory,
      );
    }

    test('needs the area item found', () {
      expect(
        withFound(const []).slayerTaskMonsters(category),
        isNot(contains(griffin)),
      );
      expect(
        withFound(const ['Magical Ring']).slayerTaskMonsters(category),
        contains(griffin),
      );
      expect(
        withFound(const ['Slayer Skillcape']).slayerTaskMonsters(category),
        contains(griffin),
      );
    });

    test('Auto Slayer needs the item worn', () {
      final state = withFound(
        const ['Magical Ring'],
        equipment: ringWithModifier('autoSlayerUnlocked', 1),
      ).withGameplaySetting(GameplaySetting.autoSlayer, value: true);
      expect(state.autoSlayerEnabled, isTrue);
      expect(state.slayerTaskMonsters(category), isNot(contains(griffin)));
    });
  });

  group('bypassSlayerItems modifier', () {
    test('without modifier, item requirement is unmet', () {
      final area = testRegistries.slayer.areas.all.firstWhere(
        (a) => a.entryRequirements.any((r) => r is SlayerItemRequirement),
        orElse: () => throw StateError('No area with item requirement'),
      );
      final state = GlobalState.test(
        testRegistries,
        skillStates: highCombatSkills,
      );
      final itemReqs = state
          .unmetEntryRequirements(area)
          .whereType<SlayerItemRequirement>();
      expect(itemReqs, isNotEmpty);
    });

    test('with bypassSlayerItems equipment, item requirement is bypassed', () {
      final area = testRegistries.slayer.areas.all.firstWhere(
        (a) => a.entryRequirements.any((r) => r is SlayerItemRequirement),
        orElse: () => throw StateError('No area with item requirement'),
      );

      // Find an item providing bypassSlayerItems (e.g., Slayer Skillcape).
      final cape = _itemWithModifier('bypassSlayerItems');
      final slot = cape.validSlots.first;

      final state = GlobalState.test(
        testRegistries,
        skillStates: highCombatSkills,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {slot: cape},
        ),
      );

      // Item requirements should all be satisfied (bypassed).
      final itemReqs = state
          .unmetEntryRequirements(area)
          .whereType<SlayerItemRequirement>();
      expect(
        itemReqs,
        isEmpty,
        reason: 'bypassSlayerItems should satisfy item requirements',
      );
    });

    test('level requirements are NOT bypassed', () {
      // Find an area with a slayer level requirement above 1.
      final area = testRegistries.slayer.areas.all.firstWhere(
        (a) => a.entryRequirements.any(
          (r) => r is SkillLevelRequirement && r.level > 1,
        ),
      );

      final cape = _itemWithModifier('bypassSlayerItems');
      final slot = cape.validSlots.first;

      // Low-level player with the bypass modifier.
      final state = GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {slot: cape},
        ),
      );

      // Level requirements should still be unmet.
      final levelReqs = state
          .unmetEntryRequirements(area)
          .whereType<SkillLevelRequirement>();
      expect(
        levelReqs,
        isNotEmpty,
        reason: 'bypassSlayerItems should not affect level requirements',
      );
    });
  });

  group('agilityObstacleCost modifier', () {
    test('equipment modifier reduces GP cost when building an obstacle', () {
      // Find an obstacle with a GP cost and no item costs (simpler).
      final obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) => o.currencyCosts.gpCost > 0 && o.recipe.inputs.isEmpty,
      );
      final gpCost = obstacle.currencyCosts.gpCost;

      // Find an item providing agilityObstacleCost.
      final cape = _itemWithModifier('agilityObstacleCost');
      final slot = cape.validSlots.first;

      // Without modifier: build at full price.
      var stateWithout = GlobalState.test(
        testRegistries,
        currencies: {Currency.gp: gpCost * 2},
        skillStates: const {Skill.agility: highSkill},
      );
      stateWithout = stateWithout.buildAgilityObstacle(
        obstacle.category,
        obstacle.id,
      );
      final gpSpentWithout = gpCost * 2 - stateWithout.currency(Currency.gp);

      // With modifier: build at reduced price.
      var stateWith = GlobalState.test(
        testRegistries,
        currencies: {Currency.gp: gpCost * 2},
        skillStates: const {Skill.agility: highSkill},
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {slot: cape},
        ),
      );
      stateWith = stateWith.buildAgilityObstacle(
        obstacle.category,
        obstacle.id,
      );
      final gpSpentWith = gpCost * 2 - stateWith.currency(Currency.gp);

      expect(
        gpSpentWith,
        lessThan(gpSpentWithout),
        reason:
            'agilityObstacleCost modifier should reduce GP cost '
            '(without: $gpSpentWithout, with: $gpSpentWith)',
      );
    });
  });

  group('agilityObstacleCost applied to item costs', () {
    // Melvor: Agility.getObstacleItemCostModifier starts from
    // getObstacleCostModifier, so agilityObstacleCost also discounts items.
    test('equipment modifier reduces item costs when building', () {
      final obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) =>
            o.requirements.isEmpty &&
            o.recipe.inputs.values.any((q) => q >= 20),
      );
      final cape = _itemWithModifier('agilityObstacleCost');
      final slot = cape.validSlots.first;

      int itemsSpent({required bool equipped}) {
        final inventory = Inventory.fromItems(testItems, [
          for (final entry in obstacle.recipe.inputs.entries)
            ItemStack(testItems.byId(entry.key), count: entry.value * 2),
        ]);
        var state = GlobalState.test(
          testRegistries,
          inventory: inventory,
          currencies: {Currency.gp: obstacle.currencyCosts.gpCost * 2},
          skillStates: const {Skill.agility: highSkill},
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: equipped ? {slot: cape} : const {},
          ),
        );
        final countBefore = obstacle.recipe.inputs.keys
            .map((id) => state.inventory.countById(id))
            .reduce((a, b) => a + b);
        state = state.buildAgilityObstacle(obstacle.category, obstacle.id);
        final countAfter = obstacle.recipe.inputs.keys
            .map((id) => state.inventory.countById(id))
            .reduce((a, b) => a + b);
        return countBefore - countAfter;
      }

      expect(itemsSpent(equipped: true), lessThan(itemsSpent(equipped: false)));
    });
  });

  group('agilityItemCostReductionCanReach100 modifier', () {
    test('shop purchase is found in registry', () {
      // Verify the shop purchase exists and provides the modifier.
      final purchase = testRegistries.shop.all.firstWhere(
        (p) => p.contains.modifiers.modifiers.any(
          (m) => m.name == 'agilityItemCostReductionCanReach100',
        ),
        orElse: () => throw StateError(
          'No shop purchase with agilityItemCostReductionCanReach100',
        ),
      );
      expect(purchase.id, isNotNull);
    });

    test('modifier is accessible through provider', () {
      final purchase = testRegistries.shop.all.firstWhere(
        (p) => p.contains.modifiers.modifiers.any(
          (m) => m.name == 'agilityItemCostReductionCanReach100',
        ),
      );
      final state = GlobalState.test(
        testRegistries,
        shop: ShopState(purchaseCounts: {purchase.id: 1}),
      );
      final modifiers = state.createGlobalModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      expect(modifiers.agilityItemCostReductionCanReach100, greaterThan(0));
    });
  });

  group('halveAgilityObstacleNegatives modifier', () {
    // Melvor (agility.js, obstacle negative multiplier): halves an obstacle's negative
    // modifiers once the mastery bonus "halveAgilityObstacleNegatives" is
    // active for that obstacle (mastery level 99, per the agility data).
    late AgilityObstacle obstacle;
    late ModifierData negMod;
    late ModifierEntry negEntry;

    // Melvor halves the entries that hurt the player (`isNegative`), not
    // the ones below zero: skillInterval -4 helps.
    // A modifier with one entry, so its total is that entry.
    bool harmful(ModifierData m, ModifierEntry e) =>
        m.entries.length == 1 &&
        (testRegistries.modifierMetadata.byId(m.name)?.isHarmful(e.value) ??
            false);

    setUpAll(() {
      obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) => o.modifiers.modifiers.any(
          (m) => m.entries.any((e) => harmful(m, e)),
        ),
        orElse: () =>
            throw StateError('No obstacle with negative modifiers found'),
      );
      negMod = obstacle.modifiers.modifiers.firstWhere(
        (m) => m.entries.any((e) => harmful(m, e)),
      );
      negEntry = negMod.entries.firstWhere((e) => harmful(negMod, e));
    });

    /// Builds [obstacle] at [obstacleMasteryLevel] mastery and returns the
    /// resolved value of its negative modifier.
    num negativeModifierWith({required int obstacleMasteryLevel}) {
      var state = GlobalState.test(
        testRegistries,
        currencies: {Currency.gp: obstacle.currencyCosts.gpCost * 2},
        skillStates: const {Skill.agility: highSkill},
        actionStates: {
          obstacle.id: ActionState(
            masteryXp: startXpForLevel(obstacleMasteryLevel),
          ),
        },
      );
      for (final entry in obstacle.recipe.inputs.entries) {
        final item = testRegistries.items.byId(entry.key);
        state = state.copyWith(
          inventory: state.inventory.adding(
            ItemStack(item, count: entry.value * 2),
          ),
        );
      }
      state = state.withObstacleBuilt(obstacle);
      return state
          .createGlobalModifierProvider(
            conditionContext: ConditionContext.empty,
          )
          .getModifier(
            negMod.name,
            skillId: negEntry.scope?.skillId,
            actionId: negEntry.scope?.actionId,
          );
    }

    test('negative modifiers are not halved below mastery 99', () {
      expect(
        negativeModifierWith(obstacleMasteryLevel: 98),
        equals(negEntry.value),
      );
    });

    test('negative modifiers are halved at mastery 99', () {
      expect(
        negativeModifierWith(obstacleMasteryLevel: 99),
        equals(negEntry.value / 2),
      );
    });

    test('a helpful entry below zero is not halved', () {
      // Monkey Bars: skillInterval -4 for Firemaking.
      final monkeyBars = testRegistries.agility.byId(
        const MelvorId('melvorF:MonkeyBars'),
      )!;
      var state = GlobalState.test(
        testRegistries,
        actionStates: {
          monkeyBars.id: ActionState(masteryXp: startXpForLevel(99)),
        },
      );
      state = state.withObstacleBuilt(monkeyBars);
      final value = state
          .createGlobalModifierProvider(
            conditionContext: ConditionContext.empty,
          )
          .skillInterval(skillId: Skill.firemaking.id, actionId: null);
      expect(value, -4);
    });
  });

  group('flatSlayerAreaEffectNegation modifier', () {
    test('reduces slayer area effect magnitude', () {
      // Find a slayer area with a player-targeting effect.
      final area = testRegistries.slayer.areas.all.firstWhere(
        (a) =>
            a.areaEffect != null &&
            a.areaEffect!.target == AreaEffectTarget.player,
      );
      final effect = area.areaEffect!;
      expect(effect.magnitude, greaterThan(0));

      // Find an item providing flatSlayerAreaEffectNegation.
      final negationItem = _itemWithModifier('flatSlayerAreaEffectNegation');
      final slot = negationItem.validSlots.first;

      final monsterId = area.monsterIds.first;
      final monster = testRegistries.allActions
          .whereType<CombatAction>()
          .firstWhere((a) => a.id.localId == monsterId);

      // Start combat in the slayer area without the modifier.
      var stateWithout = GlobalState.test(
        testRegistries,
        skillStates: highCombatSkills,
      );
      stateWithout = stateWithout.startSlayerAreaCombat(
        area: area,
        monster: monster,
        random: Random(42),
      );

      // Start combat with the negation modifier.
      var stateWith = GlobalState.test(
        testRegistries,
        skillStates: highCombatSkills,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {slot: negationItem},
        ),
      );
      stateWith = stateWith.startSlayerAreaCombat(
        area: area,
        monster: monster,
        random: Random(42),
      );

      // Check one of the area effect modifier names.
      final effectModName = effect.modifiers.modifiers.first.name;

      final contextWithout = stateWithout.buildCombatConditionContext(
        enemyAction: monster,
        enemyCurrentHp: monster.maxHp,
      );
      final contextWith = stateWith.buildCombatConditionContext(
        enemyAction: monster,
        enemyCurrentHp: monster.maxHp,
      );

      final modsWithout = stateWithout.createCombatModifierProvider(
        conditionContext: contextWithout,
      );
      final modsWith = stateWith.createCombatModifierProvider(
        conditionContext: contextWith,
      );

      final withoutVal = modsWithout.getModifier(effectModName);
      final withVal = modsWith.getModifier(effectModName);

      // The effect should be reduced (absolute value closer to zero).
      expect(
        withVal.abs(),
        lessThan(withoutVal.abs()),
        reason:
            'flatSlayerAreaEffectNegation should reduce area effect '
            'for $effectModName: $withVal vs $withoutVal',
      );
    });
  });

  group('slayer area effects reach auto-eat', () {
    // Melvor adds the area's modifiers to player.modifiers (baseManager.js),
    // so Arid Plains' -30% autoEatEfficiency applies to every auto-eat.
    const aridPlains = MelvorId('melvorF:Arid_Plains');

    /// HP one auto-eaten Shrimp heals in the first monster attack, fighting
    /// an Arid Plains monster in the area or (with [inArea] false) on its
    /// own. The ring makes the player eat at any HP and take no damage.
    int healFromOneShrimp({required bool inArea}) {
      final area = testRegistries.slayer.areas.byId(aridPlains)!;
      final monster = testRegistries.allActions
          .whereType<CombatAction>()
          .firstWhere((a) => a.id.localId == area.monsterIds.first);
      const ring = Item(
        id: MelvorId('test:autoEatRing'),
        name: 'Test Ring',
        itemType: 'Equipment',
        sellsFor: 0,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'autoEatThreshold',
            entries: [ModifierEntry(value: 100)],
          ),
          ModifierData(
            name: 'autoEatHPLimit',
            entries: [ModifierEntry(value: 100)],
          ),
          ModifierData(
            name: 'autoEatEfficiency',
            entries: [ModifierEntry(value: 100)],
          ),
          ModifierData(
            name: 'damageTaken',
            entries: [ModifierEntry(value: -100)],
          ),
        ]),
      );
      final shrimp = testRegistries.items.byName('Shrimp');
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.slayer: highSkill,
        },
        equipment: Equipment(
          foodSlots: [ItemStack(shrimp, count: 1), null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.ring: ring,
            // Arid Plains' entry requirement.
            EquipmentSlot.helmet: testRegistries.items.byId(
              const MelvorId('melvorF:Desert_Hat'),
            ),
          },
        ),
        health: const HealthState(lostHp: 980),
      ).startAction(monster, random: Random(0));
      // startAction fights an area monster in its area; take it out of the
      // area for the baseline.
      final activity = state.activeActivity! as CombatActivity;
      state = state.copyWith(
        activeActivity: activity.copyWith(
          context: inArea
              ? SlayerAreaCombatContext(
                  slayerAreaId: area.id,
                  monsterId: monster.id.localId,
                )
              : MonsterCombatContext(monsterId: monster.id.localId),
        ),
      );

      final random = Random(0);
      for (var tick = 0; tick < 1000; tick++) {
        final before = state.playerHp;
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 1, random: random);
        state = builder.build();
        if (state.equipment.selectedFood == null) {
          return state.playerHp - before;
        }
      }
      fail('The shrimp was never eaten');
    }

    test("Arid Plains' -30% autoEatEfficiency cuts the heal", () {
      final heal = healFromOneShrimp(inArea: false);
      expect(heal, greaterThan(0));
      expect(healFromOneShrimp(inArea: true), (heal * 0.7).ceil());
    });
  });
}
