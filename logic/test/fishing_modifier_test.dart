import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late FishingAction actionWithJunkAndSpecial;
  late FishingAction actionNoJunk;

  setUpAll(() async {
    await loadTestRegistries();

    // Find a fishing action in an area with both junk and special chances.
    actionWithJunkAndSpecial = testRegistries.fishing.actions.firstWhere(
      (a) => a.area.junkChance > 0 && a.area.specialChance > 0,
    );

    // Find a fishing action in an area with no junk chance.
    actionNoJunk = testRegistries.fishing.actions.firstWhere(
      (a) => a.area.junkChance == 0,
    );
  });

  // Fishing.getAreaChances: bonusFishingSpecialChance takes from junk, then
  // fish (FishingAreaChances.addBonusSpecialChance); fishingSpecialChance
  // moves fish to special (shiftFishToSpecial); cannotFishJunk moves all
  // junk to fish (shiftJunkToFish).
  group('FishingCatchChances.withModifiers', () {
    const trench = FishingCatchChances(fish: 0.7, junk: 0.28, special: 0.02);

    void expectChances(
      FishingCatchChances actual, {
      required double fish,
      required double junk,
      required double special,
    }) {
      expect(actual.fish, closeTo(fish, 1e-9), reason: 'fish');
      expect(actual.junk, closeTo(junk, 1e-9), reason: 'junk');
      expect(actual.special, closeTo(special, 1e-9), reason: 'special');
    }

    test('the area chances are the base', () {
      final area = testRegistries.fishing.areas.firstWhere(
        (a) => a.name == 'Trench of Despair',
      );
      expect(FishingCatchChances.ofArea(area), trench);
      expect(
        trench.withModifiers(bonusSpecial: 0, fishToSpecial: 0, noJunk: false),
        trench,
      );
    });

    test('bonusFishingSpecialChance takes from junk first, then fish', () {
      expectChances(
        trench.withModifiers(bonusSpecial: 10, fishToSpecial: 0, noJunk: false),
        fish: 0.7,
        junk: 0.18,
        special: 0.12,
      );
      expectChances(
        trench.withModifiers(bonusSpecial: 40, fishToSpecial: 0, noJunk: false),
        fish: 0.58,
        junk: 0,
        special: 0.42,
      );
      // Never past all of it.
      expectChances(
        trench.withModifiers(
          bonusSpecial: 200,
          fishToSpecial: 0,
          noJunk: false,
        ),
        fish: 0,
        junk: 0,
        special: 1,
      );
    });

    test('fishingSpecialChance moves fish to special', () {
      expectChances(
        trench.withModifiers(bonusSpecial: 0, fishToSpecial: 5, noJunk: false),
        fish: 0.65,
        junk: 0.28,
        special: 0.07,
      );
    });

    test('cannotFishJunk turns all junk into fish', () {
      expectChances(
        trench.withModifiers(bonusSpecial: 0, fishToSpecial: 0, noJunk: true),
        fish: 0.98,
        junk: 0,
        special: 0.02,
      );
    });

    test('the chances always sum to 1', () {
      final modified = trench.withModifiers(
        bonusSpecial: 15,
        fishToSpecial: 3,
        noJunk: true,
      );
      expect(
        modified.fish + modified.junk + modified.special,
        closeTo(1, 1e-9),
      );
    });
  });

  // Fishing.actionRewards rolls the catch once (rollForRewardType): a catch
  // is the fish, a junk item or a special item, never more than one.
  group('one exclusive catch', () {
    Set<MelvorId> idsOf(DropTable table) =>
        table.entries.map((e) => e.itemID).toSet();

    const runs = 2000;

    /// Counts of fish, junk and special catches over [runs] completions.
    ({int fish, int junk, int special}) catches(
      FishingAction action,
      Map<String, num> modifiers,
    ) {
      final junkIds = idsOf(testDrops.fishingJunk!);
      final specialIds = idsOf(testDrops.fishingSpecial!);
      var fish = 0;
      var junk = 0;
      var special = 0;
      for (var i = 0; i < runs; i++) {
        final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
        rollAndCollectDrops(
          builder,
          action,
          StubModifierProvider(modifiers),
          Random(i),
          const NoSelectedRecipe(),
        );
        final inventory = builder.state.inventory;
        final gotFish = inventory.countById(action.productId) > 0;
        final gotJunk = junkIds.any((id) => inventory.countById(id) > 0);
        final gotSpecial = specialIds.any((id) => inventory.countById(id) > 0);
        expect(
          [gotFish, gotJunk, gotSpecial].where((got) => got),
          hasLength(1),
          reason: 'seed $i: exactly one catch',
        );
        if (gotFish) fish++;
        if (gotJunk) junk++;
        if (gotSpecial) special++;
      }
      return (fish: fish, junk: junk, special: special);
    }

    test('catches follow the area chances', () {
      // Trench of Despair: 70% fish, 28% junk, 2% special.
      final result = catches(actionWithJunkAndSpecial, const {});
      expect(result.fish / runs, closeTo(0.70, 0.04));
      expect(result.junk / runs, closeTo(0.28, 0.04));
      expect(result.special / runs, closeTo(0.02, 0.01));
    });

    test('cannotFishJunk catches fish instead of junk', () {
      final result = catches(actionWithJunkAndSpecial, const {
        'cannotFishJunk': 1,
      });
      expect(result.junk, 0);
      expect(result.fish / runs, closeTo(0.98, 0.02));
    });

    test('fishingSpecialChance turns fish into specials', () {
      final result = catches(actionWithJunkAndSpecial, const {
        'fishingSpecialChance': 20,
      });
      expect(result.fish / runs, closeTo(0.50, 0.04));
      expect(result.junk / runs, closeTo(0.28, 0.04));
      expect(result.special / runs, closeTo(0.22, 0.04));
    });

    test('bonusFishingSpecialChance turns junk into specials', () {
      final result = catches(actionWithJunkAndSpecial, const {
        'bonusFishingSpecialChance': 20,
      });
      expect(result.fish / runs, closeTo(0.70, 0.04));
      expect(result.junk / runs, closeTo(0.08, 0.03));
      expect(result.special / runs, closeTo(0.22, 0.04));
    });
  });

  // Fishing.actionRewards: fishingAdditionalSpecialItemChance gives one
  // more special item with a special catch; it does not raise the chance of
  // a special catch.
  group('fishingAdditionalSpecialItemChance', () {
    int specialItems(Map<String, num> modifiers, int seed) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        actionWithJunkAndSpecial,
        StubModifierProvider(modifiers),
        Random(seed),
        const NoSelectedRecipe(),
        fishingCatch: FishingCatch.special,
      );
      final specialIds = testDrops.fishingSpecial!.entries
          .map((e) => e.itemID)
          .toSet();
      return builder.state.inventory.items
          .where((stack) => specialIds.contains(stack.item.id))
          .fold(0, (sum, stack) => sum + stack.count);
    }

    test('a special catch brings one more special item', () {
      for (var seed = 0; seed < 20; seed++) {
        final without = specialItems(const {}, seed);
        final withExtra = specialItems(const {
          'fishingAdditionalSpecialItemChance': 100,
        }, seed);
        expect(withExtra, without + 1, reason: 'seed $seed');
      }
    });

    test('does not change what is caught', () {
      expect(
        fishingCatchChances(
          actionWithJunkAndSpecial,
          StubModifierProvider({'fishingAdditionalSpecialItemChance': 100}),
        ),
        FishingCatchChances.ofArea(actionWithJunkAndSpecial.area),
      );
    });
  });

  // Fishing.actionRewards: a junk catch gives 1 XP and no Strength XP
  // (`rewards.addXP(this, 1, fish)`); fish and special catches give the
  // fish's full XP.
  group('catch XP', () {
    test('a junk catch is worth 1 XP and full mastery XP', () {
      const full = XpPerAction(xp: 40, masteryXp: 3.5, masteryPoolXp: 0.9);
      final junk = junkCatchXp(full, StubModifierProvider());
      expect(junk.xp, 1);
      expect(junk.masteryXp, 3.5);
      expect(junk.masteryPoolXp, 0.9);
      expect(junk.abyssalXp, 0);
    });

    test('a junk catch gives no Strength XP; a fish gives both', () {
      final barbarian = testRegistries.fishing.actions.firstWhere(
        (a) => a.strengthXP > 0 && a.area.junkChance > 0,
      );
      // The state after the first seed's completion that catches [wanted].
      GlobalState after({required bool fish}) {
        for (var seed = 0; seed < 500; seed++) {
          final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
          completeAction(builder, barbarian, random: Random(seed));
          final gotFish =
              builder.state.inventory.countById(barbarian.productId) > 0;
          if (gotFish == fish) return builder.build();
        }
        throw StateError('no catch with fish: $fish');
      }

      final junk = after(fish: false);
      expect(junk.skillState(Skill.fishing).xp, 1);
      expect(junk.skillState(Skill.strength).xp, 0);
      final fish = after(fish: true);
      expect(fish.skillState(Skill.fishing).xp, barbarian.xp);
      expect(fish.skillState(Skill.strength).xp, barbarian.strengthXP);
    });
  });

  // Fishing.actionRewards: when the special item is a gem, Mole + Octopus
  // (summoningSynergy_4_5) rolls its percent for one more from the random
  // gem table.
  group('Mole + Octopus synergy', () {
    /// Gems in the inventory after one catch with [modifiers], for each
    /// of 100 seeds.
    List<int> gemsPerCatch(Map<String, num> modifiers) => [
      for (var seed = 0; seed < 100; seed++)
        () {
          final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
          rollAndCollectDrops(
            builder,
            actionWithJunkAndSpecial,
            StubModifierProvider({'fishingSpecialChance': 100, ...modifiers}),
            Random(seed),
            const NoSelectedRecipe(),
          );
          return builder.state.inventory.items
              .where((stack) => stack.item.type == 'Gem')
              .fold(0, (sum, stack) => sum + stack.count);
        }(),
    ];

    test('a fished gem brings another', () {
      final without = gemsPerCatch(const {});
      final withSynergy = gemsPerCatch(const {'summoningSynergy_4_5': 100});
      expect(without.toSet(), {0, 1});
      expect(withSynergy.toSet(), {0, 2});
    });
  });

  group('fishingCookedChance modifier', () {
    test('a cooked fish is added on top of the raw catch', () {
      final rawFishId = actionWithJunkAndSpecial.productId;
      final cookedId = testRegistries.cooking.cookedForRaw(rawFishId);

      // Skip if no cooking recipe exists for this fish.
      if (cookedId == null) {
        // Try another action that has a cooking counterpart.
        final actionWithCooking = testRegistries.fishing.actions.firstWhere(
          (a) => testRegistries.cooking.cookedForRaw(a.productId) != null,
          orElse: () => throw StateError(
            'No fishing action has a matching cooking recipe',
          ),
        );
        _testCookedChance(actionWithCooking);
        return;
      }

      _testCookedChance(actionWithJunkAndSpecial);
    });

    test('rollFishingCookedExtra adds exactly one cooked fish', () {
      final action = testRegistries.fishing.actions.firstWhere(
        (a) => testRegistries.cooking.cookedForRaw(a.productId) != null,
      );
      final cookedId = testRegistries.cooking.cookedForRaw(action.productId)!;
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      final ok = rollFishingCookedExtra(
        builder,
        testRegistries.items.byId(action.productId),
        StubModifierProvider({'fishingCookedChance': 100}),
        Random(1),
      );
      expect(ok, isTrue);
      expect(builder.state.inventory.countById(cookedId), 1);
      expect(builder.state.inventory.countById(action.productId), 0);
    });

    test('raw fish drops normally when fishingCookedChance is 0', () {
      final action = testRegistries.fishing.actions.firstWhere(
        (a) => testRegistries.cooking.cookedForRaw(a.productId) != null,
        orElse: () =>
            throw StateError('No fishing action has a matching cooking recipe'),
      );
      final rawFishId = action.productId;
      final cookedId = testRegistries.cooking.cookedForRaw(rawFishId)!;

      final state = GlobalState.test(testRegistries);
      final builder = StateUpdateBuilder(state);
      final modifiers = StubModifierProvider();

      // Run enough iterations to get drops.
      for (var i = 0; i < 100; i++) {
        final random = Random(i);
        rollAndCollectDrops(
          builder,
          action,
          modifiers,
          random,
          const NoSelectedRecipe(),
        );
      }

      // Should have raw fish and no cooked fish.
      expect(
        builder.state.inventory.countById(rawFishId),
        greaterThan(0),
        reason: 'Should get raw fish',
      );
      expect(
        builder.state.inventory.countById(cookedId),
        equals(0),
        reason: 'Should not get cooked fish without modifier',
      );
    });
  });

  group('FishingCatchDrop', () {
    test('allDropsForAction has one catch in place of the fish', () {
      final drops = testDrops.allDropsForAction(
        actionWithJunkAndSpecial,
        const NoSelectedRecipe(),
      );
      final catchDrop = drops.whereType<FishingCatchDrop>().single;
      expect(catchDrop.fish.itemId, actionWithJunkAndSpecial.productId);
      expect(catchDrop.junk, isNotNull);
      expect(catchDrop.special, isNotNull);
      expect(
        drops.whereType<Drop>().where(
          (d) => d.itemId == actionWithJunkAndSpecial.productId,
        ),
        isEmpty,
      );
    });

    test('expected items split one catch by the area chances', () {
      final catchDrop = testDrops
          .allDropsForAction(actionNoJunk, const NoSelectedRecipe())
          .whereType<FishingCatchDrop>()
          .single;
      final expected = catchDrop.expectedItems;
      expect(expected[actionNoJunk.productId], actionNoJunk.area.fishChance);
      expect(
        expected.values.fold<double>(0, (a, b) => a + b),
        closeTo(1, 1e-9),
      );
    });
  });

  group('CookingRegistry.cookedForRaw', () {
    test('returns cooked item for raw fish', () {
      // Raw Shrimp -> Shrimp (cooked)
      const rawShrimpId = MelvorId('melvorD:Raw_Shrimp');
      final cookedId = testRegistries.cooking.cookedForRaw(rawShrimpId);
      expect(cookedId, isNotNull);
      expect(cookedId!.name, equals('Shrimp'));
    });

    test('returns null for non-cookable item', () {
      const normalLogsId = MelvorId('melvorD:Normal_Logs');
      final cookedId = testRegistries.cooking.cookedForRaw(normalLogsId);
      expect(cookedId, isNull);
    });
  });
}

/// Helper to test the fishingCookedChance modifier with a given action.
void _testCookedChance(FishingAction action) {
  final rawFishId = action.productId;
  final cookedId = testRegistries.cooking.cookedForRaw(rawFishId)!;

  // Use 100% cooked chance to guarantee replacement.
  final state = GlobalState.test(testRegistries);
  final builder = StateUpdateBuilder(state);
  final modifiers = StubModifierProvider({'fishingCookedChance': 100});

  for (var i = 0; i < 100; i++) {
    final random = Random(i);
    rollAndCollectDrops(
      builder,
      action,
      modifiers,
      random,
      const NoSelectedRecipe(),
    );
  }

  // One cooked fish on top of every raw catch (Fishing.actionRewards).
  final cooked = builder.state.inventory.countById(cookedId);
  final raw = builder.state.inventory.countById(rawFishId);
  expect(cooked, greaterThan(0));
  expect(raw, greaterThanOrEqualTo(cooked));
}
