import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  // Shared test constants and helpers
  const categoryId = MelvorId('test:allotment');
  const plotId = MelvorId('test:plot_1');

  late FarmingCategory category;
  late Item seed;
  late Item product;
  late FarmingCrop crop;

  setUp(() {
    category = const FarmingCategory.test(id: categoryId);
    seed = Item.test('Potato Seed', gp: 5);
    product = Item.test('Potato', gp: 10);
    crop = FarmingCrop(
      id: ActionId.test(Skill.farming, 'Potato'),
      name: 'Potato',
      categoryId: categoryId,
      seedId: seed.id,
      productId: product.id,
      seedCost: 3,
      unlockLevel: 1,
      xp: 8,
      baseInterval: 10000,
      baseQuantity: 5,
      media: '',
    );
  });

  GlobalState createState({Item? modifierItem, int seedCount = 10}) {
    final items = [seed, product];
    if (modifierItem != null) items.add(modifierItem);
    final farming = FarmingRegistry(
      crops: [crop],
      categories: [category],
      plots: const [FarmingPlot(id: plotId, categoryId: categoryId, level: 1)],
    );
    final registries = Registries.test(items: items, farming: farming);
    final inventory = Inventory.empty(
      registries.items,
    ).adding(ItemStack(seed, count: seedCount));
    final equipment = modifierItem != null
        ? Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.ring: modifierItem},
          )
        : const Equipment.empty();
    return GlobalState.test(
      registries,
      inventory: inventory,
      unlockedPlots: {plotId},
      equipment: equipment,
    );
  }

  /// Plants a crop and immediately marks it as ready to harvest.
  GlobalState plantAndGrow(GlobalState state) {
    final s = state.plantCrop(plotId, crop);
    final plotState = s.plotStates[plotId]!;
    final grownPlot = plotState.copyWith(growthTicksRemaining: 0);
    return s.copyWith(plotStates: {plotId: grownPlot});
  }

  group('farmingCropsCannotDie', () {
    // Farming.getPlotGrowthChance: 50% plus compost, 100% under the
    // modifier; Farming.clearDeadPlot gives nothing.
    test('a crop can die without the modifier', () {
      final state = createState().plantCrop(plotId, crop);
      expect(state.plotGrowthChance(state.plotStates[plotId]!, crop), 50);
      final dead = plantAndGrow(createState());
      final deadPlot = dead.plotStates[plotId]!.copyWith(isDead: true);
      final (newState, changes) = dead
          .copyWith(plotStates: {plotId: deadPlot})
          .harvestCrop(plotId, _FixedRandom(0.99));
      expect(newState.plotStates[plotId], isNull);
      expect(changes, equals(const Changes.empty()));
    });

    test('the modifier makes the crop always grow', () {
      const modifierItem = Item(
        id: MelvorId('test:farming_amulet'),
        name: 'Farming Amulet',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'farmingCropsCannotDie',
            entries: [ModifierEntry(value: 1)],
          ),
        ]),
      );

      final planted = createState(
        modifierItem: modifierItem,
      ).plantCrop(plotId, crop);
      expect(planted.plotGrowthChance(planted.plotStates[plotId]!, crop), 100);
      final state = plantAndGrow(createState(modifierItem: modifierItem));
      final failRandom = _FixedRandom(0.99);
      final (newState, changes) = state.harvestCrop(plotId, failRandom);
      // Crop should survive - plot cleared but items gained
      expect(newState.plotStates[plotId], isNull);
      // Should have harvested product
      expect(newState.inventory.countOfItem(product), greaterThan(0));
      expect(changes.inventoryChanges.isNotEmpty, isTrue);
    });
  });

  // Farming.harvestPlot adds mastery through Skill.addMasteryForAction, so
  // the crop's mastery XP gets the same modifiers as any skill action
  // (Skill.getMasteryXPToAddForAction).
  group('crop mastery XP', () {
    Item ring(String name, num value) => Item(
      id: MelvorId('test:${name}_ring'),
      name: '$name ring',
      itemType: 'Equipment',
      sellsFor: 1,
      validSlots: const [EquipmentSlot.ring],
      modifiers: ModifierDataSet([
        ModifierData(
          name: name,
          entries: [ModifierEntry(value: value)],
        ),
      ]),
    );

    double harvestMasteryXp({Item? modifierItem}) {
      final state = plantAndGrow(createState(modifierItem: modifierItem));
      final (harvested, _) = state.harvestCrop(plotId, _FixedRandom(0.01));
      return harvested.actionState(crop.id).masteryXp;
    }

    test('counts a thousandth of the growth time, as Melvor does', () {
      // Farming.harvestPlot passes the growth time in seconds to a formula
      // that reads milliseconds; the 10s crop harvests 5 items.
      final state = createState();
      final expected = state.masteryXpPerAction(
        crop,
        actionTime: 10 / 1000 * 5,
      );
      expect(harvestMasteryXp(), closeTo(expected, 1e-9));
    });

    test('masteryXP raises it', () {
      final plain = harvestMasteryXp();
      final doubled = harvestMasteryXp(modifierItem: ring('masteryXP', 100));
      expect(doubled, closeTo(plain * 2, 1e-9));
    });

    test('halveMasteryXP halves it', () {
      final plain = harvestMasteryXp();
      final halved = harvestMasteryXp(modifierItem: ring('halveMasteryXP', 1));
      expect(halved, closeTo(plain / 2, 1e-9));
    });
  });

  // Harvest and planting XP go through Skill.modifyXP like any other XP.
  group('farming XP modifiers', () {
    Item xpRing() => Item(
      id: const MelvorId('test:xp_ring'),
      name: 'XP ring',
      itemType: 'Equipment',
      sellsFor: 1,
      validSlots: const [EquipmentSlot.ring],
      modifiers: ModifierDataSet([
        ModifierData(
          name: 'skillXP',
          entries: [
            ModifierEntry(
              value: 30,
              scope: ModifierScope(skillId: Skill.farming.id),
            ),
          ],
        ),
        const ModifierData(
          name: 'nonCombatSkillXP',
          entries: [ModifierEntry(value: 20)],
        ),
      ]),
    );

    double harvestXp({Item? modifierItem}) {
      final state = plantAndGrow(createState(modifierItem: modifierItem));
      final (harvested, _) = state.harvestCrop(plotId, _FixedRandom(0.01));
      return harvested.skillState(Skill.farming).xp -
          state.skillState(Skill.farming).xp;
    }

    test('harvest XP gets skillXP and nonCombatSkillXP', () {
      // 8 XP per item, 5 items.
      expect(harvestXp(), 40);
      expect(harvestXp(modifierItem: xpRing()), closeTo(60, 1e-9));
    });

    test('planting XP gets them too', () {
      category = const FarmingCategory.test(
        id: categoryId,
        giveXPOnPlant: true,
      );
      double plantXp({Item? modifierItem}) {
        final state = createState(modifierItem: modifierItem);
        return state.plantCrop(plotId, crop).skillState(Skill.farming).xp;
      }

      expect(plantXp(), 8);
      expect(plantXp(modifierItem: xpRing()), closeTo(12, 1e-9));
    });
  });

  // Farming.harvestPlot grants XP through rewards.addXP and Farming.plant
  // through this.addXP, so Skill.modifyXP applies Farming's skillXP and
  // nonCombatSkillXP to both.
  group('Farming XP modifiers', () {
    Item ring(String name, num value) => Item(
      id: MelvorId('test:${name}_xp_ring'),
      name: '$name ring',
      itemType: 'Equipment',
      sellsFor: 1,
      validSlots: const [EquipmentSlot.ring],
      modifiers: ModifierDataSet([
        ModifierData(
          name: name,
          entries: [
            ModifierEntry(
              value: value,
              scope: name == 'skillXP'
                  ? ModifierScope(skillId: Skill.farming.id)
                  : const ModifierScope(),
            ),
          ],
        ),
      ]),
    );

    test('raise the harvest XP', () {
      for (final (name, value) in const [
        ('skillXP', 25),
        ('nonCombatSkillXP', 25),
      ]) {
        final state = plantAndGrow(
          createState(modifierItem: ring(name, value)),
        );
        final (harvested, changes) = state.harvestCrop(
          plotId,
          _FixedRandom(0.01),
        );
        final quantity = harvested.inventory.countOfItem(product);
        expect(quantity, greaterThan(0));
        // 8 base XP per Potato, +25%: 10 each.
        expect(
          harvested.skillState(Skill.farming).xp,
          closeTo(10.0 * quantity, 1e-9),
          reason: name,
        );
        expect(changes.skillXpChanges.counts[Skill.farming], 10 * quantity);
      }
    });

    test('raise the XP for planting', () {
      category = const FarmingCategory.test(
        id: categoryId,
        giveXPOnPlant: true,
      );
      final planted = createState(
        modifierItem: ring('skillXP', 25),
      ).plantCrop(plotId, crop);
      expect(planted.skillState(Skill.farming).xp, closeTo(10, 1e-9));
    });
  });

  // Farming.getRecipeSeedCost: floor(cost * (1 + farmingSeedCost / 100))
  // + flatFarmingSeedCost, at least 1.
  group('farmingSeedCost', () {
    Item ring(Map<String, num> modifiers) => Item(
      id: const MelvorId('test:seed_ring'),
      name: 'Seed ring',
      itemType: 'Equipment',
      sellsFor: 1,
      validSlots: const [EquipmentSlot.ring],
      modifiers: ModifierDataSet([
        for (final entry in modifiers.entries)
          ModifierData(
            name: entry.key,
            entries: [ModifierEntry(value: entry.value)],
          ),
      ]),
    );

    int seedCost(Map<String, num> modifiers) =>
        createState(modifierItem: ring(modifiers)).cropSeedCost(crop);

    test('scales the seed cost and rounds down', () {
      expect(seedCost({}), 3);
      expect(seedCost({'farmingSeedCost': 100}), 6);
      expect(seedCost({'farmingSeedCost': -50}), 1); // floor(1.5)
    });

    test('applies before the flat cost and never drops below 1', () {
      expect(seedCost({'farmingSeedCost': 100, 'flatFarmingSeedCost': -2}), 4);
      expect(seedCost({'farmingSeedCost': -50, 'flatFarmingSeedCost': -2}), 1);
    });

    test('planting spends the modified cost', () {
      final state = createState(
        modifierItem: ring({'farmingSeedCost': 100}),
      ).plantCrop(plotId, crop);
      expect(state.inventory.countOfItem(seed), 10 - 6);
    });
  });

  // Farming.resetPlot: a harvested (or dead) plot keeps its compost for the
  // next crop with compostPreservationChance + bypassCompostPreservationChance.
  group('compost preservation at harvest', () {
    final compost = Item.test('Compost', gp: 10, compostValue: 10);

    Item ring(Map<String, num> modifiers) => Item(
      id: const MelvorId('test:compost_ring'),
      name: 'Compost ring',
      itemType: 'Equipment',
      sellsFor: 1,
      validSlots: const [EquipmentSlot.ring],
      modifiers: ModifierDataSet([
        for (final entry in modifiers.entries)
          ModifierData(
            name: entry.key,
            entries: [ModifierEntry(value: entry.value)],
          ),
      ]),
    );

    /// A ready-to-harvest plot holding [compost], harvested with [roll].
    PlotState? harvestWith(Map<String, num> modifiers, double roll) {
      final state = plantAndGrow(createState(modifierItem: ring(modifiers)));
      final plot = state.plotStates[plotId]!.copyWith(compostItems: [compost]);
      final (after, _) = state
          .copyWith(plotStates: {plotId: plot})
          .harvestCrop(plotId, _FixedRandom(roll));
      return after.plotStates[plotId];
    }

    test('compost is lost without a preservation chance', () {
      expect(harvestWith({}, 0.01), isNull);
    });

    test('compostPreservationChance keeps it on the empty plot', () {
      final plot = harvestWith({'compostPreservationChance': 50}, 0.01);
      expect(plot, isNotNull);
      expect(plot!.isEmpty, isTrue);
      expect(plot.compostItems, [compost]);
    });

    test('a failed roll loses it', () {
      expect(harvestWith({'compostPreservationChance': 50}, 0.6), isNull);
    });

    test('bypassCompostPreservationChance adds to the chance', () {
      final modifiers = {
        'compostPreservationChance': 30,
        'bypassCompostPreservationChance': 30,
      };
      // 0.5 * 100 < 60 keeps it, but would not at 30 alone.
      expect(harvestWith(modifiers, 0.5)?.compostItems, [compost]);
    });

    test('preservation is capped at 80% but bypass is not', () {
      expect(harvestWith({'compostPreservationChance': 200}, 0.85), isNull);
      expect(
        harvestWith({
          'compostPreservationChance': 200,
          'bypassCompostPreservationChance': 20,
        }, 0.85),
        isNotNull,
      );
    });
  });

  group('farmingSeedReturn', () {
    test('farmingSeedReturn modifier increases seed return chance', () {
      // Create item with 70% farmingSeedReturn bonus
      const modifierItem = Item(
        id: MelvorId('test:seed_return_ring'),
        name: 'Seed Return Ring',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'farmingSeedReturn',
            entries: [ModifierEntry(value: 70)],
          ),
        ]),
      );

      final state = plantAndGrow(createState(modifierItem: modifierItem));
      // Use a random that succeeds for harvest (< 0.5) but is near the edge
      // for seed return. Base chance is 30%, + 70% modifier = 100%.
      // So every seed roll should succeed.
      final random = _FixedRandom(0.01); // succeeds for both harvest and seeds
      final (newState, _) = state.harvestCrop(plotId, random);

      // With 100% seed return chance, should get seeds back equal to quantity
      // Quantity = baseQuantity(5) * harvestMultiplier(1) = 5 (approx)
      final seedsInInventory = newState.inventory.countOfItem(seed);
      // Started with 10, used 3 for planting, should get some back
      expect(seedsInInventory, greaterThan(10 - 3));
    });
  });

  group('flatFarmingSeedCost', () {
    test('reduces seed cost when planting', () {
      const modifierItem = Item(
        id: MelvorId('test:seed_saver_ring'),
        name: 'Seed Saver Ring',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'flatFarmingSeedCost',
            entries: [
              ModifierEntry(
                value: -2,
                scope: ModifierScope(categoryId: categoryId),
              ),
            ],
          ),
        ]),
      );

      // Crop needs 3 seeds normally, with -2 reduction needs 1
      final state = createState(modifierItem: modifierItem, seedCount: 2);
      final newState = state.plantCrop(plotId, crop);

      // Should have consumed only 1 seed (3 + (-2) = 1)
      expect(newState.inventory.countOfItem(seed), equals(1));
    });

    test('seed cost cannot go below 1', () {
      const modifierItem = Item(
        id: MelvorId('test:seed_saver_ring_big'),
        name: 'Big Seed Saver Ring',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'flatFarmingSeedCost',
            entries: [
              ModifierEntry(
                value: -100,
                scope: ModifierScope(categoryId: categoryId),
              ),
            ],
          ),
        ]),
      );

      // Even with huge reduction, should still cost 1 seed
      final state = createState(modifierItem: modifierItem, seedCount: 5);
      final newState = state.plantCrop(plotId, crop);

      // Should have consumed exactly 1 seed (min)
      expect(newState.inventory.countOfItem(seed), equals(4));
    });

    test('no reduction without modifier', () {
      final state = createState();
      final newState = state.plantCrop(plotId, crop);

      // Should have consumed 3 seeds (normal cost)
      expect(newState.inventory.countOfItem(seed), equals(7));
    });
  });
}

/// A Random implementation that returns a fixed value for nextDouble().
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}
