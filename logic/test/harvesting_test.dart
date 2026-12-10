import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Harvesting (harvesting.js): veins, intensity and its decay.
void main() {
  late Registries abyss;
  late HarvestingVein abyssalVein;

  const stone = MelvorId('melvorItA:Abyssal_Stone');
  const quartz = MelvorId('melvorItA:Abyssal_Quartz');

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    abyssalVein = abyss.harvesting.byId(
      const MelvorId('melvorItA:Abyssal_Vein'),
    )!;
  });

  /// A player with the Abyssal realm open.
  GlobalState harvester({HarvestingState? harvesting}) => GlobalState.test(
    abyss,
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  ).copyWith(harvesting: harvesting);

  group('data', () {
    test('veins load with Into the Abyss only', () {
      expect(testRegistries.harvesting.veins, isEmpty);
      expect(testRegistries.hasSkill(Skill.harvesting), isFalse);
      expect(abyss.hasSkill(Skill.harvesting), isTrue);
      expect(abyss.harvesting.veins, hasLength(7));
      expect(abyssalVein.placement.realm, Realm.abyssal);
      expect(abyssalVein.placement.abyssalXp, 1546);
      expect(abyssalVein.xp, 0);
      expect(abyssalVein.maxDuration, const Duration(seconds: 3));
      expect(abyssalVein.products.map((p) => p.minIntensityPercent), [
        0,
        40,
        80,
        100,
      ]);
      expect(
        abyss.masteryActionsForSkill(Skill.harvesting, realm: Realm.abyssal),
        isNotEmpty,
      );
    });
  });

  group('rules', () {
    test('quantity rises at 40, 80 and 100 percent intensity', () {
      // Harvesting.getVeinBaseRewardQuantity.
      int at(int intensity) =>
          veinQuantityMultiplier(intensity: intensity, maximum: 100);
      expect(at(0), 1);
      expect(at(39), 1);
      expect(at(40), 2);
      expect(at(80), 3);
      expect(at(100), 4);
    });

    test('maximum intensity follows maxHarvestingIntensity', () {
      // Harvesting.getVeinMaxIntensity.
      expect(maxVeinIntensity(0), baseVeinIntensity);
      expect(maxVeinIntensity(-10), 25920);
      expect(maxVeinIntensity(-100), 1);
    });

    test('unique product chance scales with its modifier', () {
      expect(uniqueProductChance(0), baseUniqueProductChance);
      expect(uniqueProductChance(100), closeTo(0.2, 1e-9));
    });
  });

  group('harvesting', () {
    GlobalState harvestTimes(GlobalState start, int times) {
      final random = Random(1);
      final state = start.startAction(abyssalVein, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(
        builder,
        times * ticksFromDuration(harvestingInterval),
        random: random,
      );
      return builder.build();
    }

    test('builds intensity and yields only what it allows', () {
      final after = harvestTimes(harvester(), 50);
      expect(after.veinIntensity(abyssalVein), 50);
      final counts = {
        for (final stack in after.inventory.items) stack.item.id: stack.count,
      };
      expect(counts[stone], greaterThan(0));
      // Quartz needs 80% intensity.
      expect(counts[quartz], isNull);
      final skill = after.skillState(Skill.harvesting);
      expect(skill.xp, 0, reason: 'veins grant abyssal XP only');
      expect(skill.abyssalXp, greaterThan(0));
      expect(after.actionState(abyssalVein.id).masteryXp, greaterThan(0));
    });

    test('every harvest spends a Harvesters Potion charge', () {
      // harvesting.js actionRewards emits a HarvestingActionEvent on every
      // harvest, empty ones included, and potionManager.js spends a charge
      // of a potion that consumesOn it.
      final potion = abyss.items.byId(
        const MelvorId('melvorItA:Harvesters_Potion_I'),
      );
      final start = harvester()
          .copyWith(
            inventory: Inventory.fromItems(abyss.items, [
              ItemStack(potion, count: 10),
            ]),
          )
          .selectPotion(Skill.harvesting.id, potion.id);
      // Using it drank one bottle; each one-charge bottle runs out on a
      // harvest and the next is drunk.
      final after = harvestTimes(start, 5);
      expect(after.inventory.countOfItem(potion), 4);
    });

    test('a full vein yields four times the base quantity', () {
      final full = harvester(
        harvesting: HarvestingState(
          intensities: {abyssalVein.id.localId: baseVeinIntensity},
        ),
      );
      final after = harvestTimes(full, 20);
      final total = after.inventory.items
          .where((s) => s.item.id != abyssalVein.uniqueProductId)
          .fold(0, (sum, s) => sum + s.count);
      // Every product yields at full intensity; doubling only adds.
      expect(total, greaterThanOrEqualTo(20 * 4));
      // Each mastery level, the first included, takes 0.2% off this vein's
      // maximum, and the intensity stays capped at it.
      final maximum = after.veinMaxIntensity(abyssalVein);
      expect(maximum, lessThan(baseVeinIntensity));
      expect(after.veinIntensity(abyssalVein), maximum);
    });
  });

  group('decay', () {
    test('idle veins lose one intensity every 20 seconds', () {
      final state = harvester(
        harvesting: HarvestingState(intensities: {abyssalVein.id.localId: 10}),
      );
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 5 * harvestingDecayTicks, random: Random(0));
      expect(builder.build().veinIntensity(abyssalVein), 5);
    });

    test('the vein being harvested does not decay', () {
      final state = harvester(
        harvesting: HarvestingState(intensities: {abyssalVein.id.localId: 10}),
      );
      final decayed = decayHarvesting(
        state,
        5 * harvestingDecayTicks,
        activeVein: abyssalVein.id,
      );
      expect(decayed.intensity(abyssalVein.id.localId), 10);
    });

    test('a partial interval carries over', () {
      final state = harvester(
        harvesting: HarvestingState(intensities: {abyssalVein.id.localId: 10}),
      );
      final once = decayHarvesting(state, harvestingDecayTicks ~/ 2);
      expect(once.intensity(abyssalVein.id.localId), 10);
      final twice = decayHarvesting(
        state.copyWith(harvesting: once),
        harvestingDecayTicks ~/ 2,
      );
      expect(twice.intensity(abyssalVein.id.localId), 9);
    });
  });

  test('intensities round trip through a save', () {
    final state = harvester(
      harvesting: HarvestingState(intensities: {abyssalVein.id.localId: 42}),
    );
    final loaded = GlobalState.fromJson(abyss, state.toJson());
    expect(loaded.veinIntensity(abyssalVein), 42);
    expect(harvester().toJson().containsKey('harvesting'), isFalse);
  });
}
