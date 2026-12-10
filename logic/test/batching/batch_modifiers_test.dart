import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/batching/skill_batch.dart';
import 'package:logic/src/thieving_modifiers.dart' show jestersHatId;
import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';
import '../test_helper.dart';
import 'batch_test_helpers.dart';

void main() {
  setUpAll(loadBatchRegistries);

  group('modifiers the batch models', () {
    const tree = BenchCase('woodcutting', 'Normal Tree');

    test('arrow shafts come out as often batched as stepped', () {
      const shafts = MelvorId('melvorF:Arrow_Shafts');
      final state = saveFor(
        tree,
        BenchSave.empty,
      ).copyWith(equipment: ringWithModifier('woodcuttingArrowShaftChance', 5));
      final stepped = resumes(
        state,
        const Duration(hours: 6),
        batch: false,
        runs: 40,
      );
      expect(stepped.any((o) => o.gained(shafts) > 0), isTrue);
      expectSameResumes(state, actionFor(tree), const Duration(hours: 6));
    });

    test('signet halves replace the ring while allowed', () {
      const ring = MelvorId('melvorD:Gold_Topaz_Ring');
      const half = MelvorId('melvorD:Signet_Ring_Half_A');
      final state = saveFor(
        tree,
        BenchSave.empty,
      ).copyWith(equipment: ringWithModifier('allowSignetDrops', 1));
      const away = Duration(hours: 24 * 7);
      final stepped = resumes(state, away, batch: false, runs: 10);
      final batched = resumes(state, away, batch: true, runs: 10);
      for (final o in [...stepped, ...batched]) {
        expect(o.gained(ring), 0);
      }
      expectSameDistribution(
        'signet halves',
        [for (final o in stepped) o.gained(half)],
        [for (final o in batched) o.gained(half)],
      );
    });

    // Each modifier on its own (a test ring), on an action where it shows:
    // arrows come 15 to a craft, so quantity changes are not lost to
    // rounding.
    const shrimp = BenchCase('fishing', 'Raw Shrimp');
    const arrows = BenchCase('fletching', 'Bronze Arrows');
    const copper = BenchCase('mining', 'Copper');
    for (final (name, value, c) in const [
      ('skillPreservationChance', 40, BenchCase('smithing', 'Bronze Bar')),
      ('flatBasePrimaryProductQuantityChance', 30, arrows),
      ('basePrimaryProductQuantity', 50, arrows),
      ('additional3PrimaryProductChance', 20, arrows),
      ('skillItemDoublingChance', 40, shrimp),
      ('fishingCookedChance', 25, shrimp),
      ('cannotFishJunk', 1, shrimp),
      ('fishingSpecialChance', 10, shrimp),
      ('additionalSameAreaFishChance', 30, shrimp),
      ('elementalRuneChance', 30, BenchCase('runecrafting', 'Air Rune')),
      (
        'randomHerblorePotionChance',
        30,
        BenchCase('herblore', 'Melee Accuracy Potion'),
      ),
      // Mining: the rock takes less damage or has more HP, and swings give
      // bars, coal and gems on top of the ore.
      ('noMiningNodeDamageChance', 60, copper),
      ('flatMiningNodeHP', 30, copper),
      ('miningBarChance', 20, copper),
      ('bonusCoalMining', 1, copper),
      ('miningGemChance', 5, copper),
    ]) {
      test(name, () {
        final state = saveFor(
          c,
          BenchSave.empty,
        ).copyWith(equipment: ringWithModifier(name, value));
        expectSameResumes(
          state,
          actionFor(c),
          const Duration(hours: 2),
          // A catch is one of a dozen junk items, each a small count: more
          // runs keep their variance comparisons out of the tails.
          runs: c == shrimp ? 60 : 30,
        );
      });
    }

    // Woodcutting.actionRewards: Firemaking gains that percent of the tree's
    // base XP, after Firemaking's own XP modifiers (Skill.modifyXP).
    test('woodcuttingXPAddedAsFiremakingXP batched matches stepped', () {
      final state = saveFor(tree, BenchSave.empty).copyWith(
        equipment: woodcuttingToFiremakingRing(share: 50, wcXp: 20, fmXp: 10),
      );
      const away = Duration(hours: 2);
      final stepped = resumes(state, away, batch: false, runs: 1).single;
      final refusals = <String>[];
      debugOnBatchRefused = refusals.add;
      addTearDown(() => debugOnBatchRefused = null);
      final batched = resumes(state, away, batch: true, runs: 1).single;
      expect(
        refusals,
        isNot(contains(contains('woodcuttingXPAddedAsFiremakingXP'))),
      );
      final cuts = stepped.after.skillState(Skill.woodcutting).xp / 12;
      expect(
        stepped.after.skillState(Skill.firemaking).xp,
        closeTo(cuts * 5.5, 1e-6),
      );
      expect(
        batched.after.skillState(Skill.firemaking).xp,
        closeTo(
          batched.after.skillState(Skill.woodcutting).xp / 12 * 5.5,
          1e-6,
        ),
      );
    });

    // Woodcutting.actionRewards: Firemaking gains that percent of an
    // abyssal tree's base abyssal XP.
    group('woodcuttingAXPAddedAsFiremakingAXP', () {
      final ring = ringWithModifier('woodcuttingAXPAddedAsFiremakingAXP', 10);

      test('abyssal Firemaking XP batched matches stepped', () {
        final abyssia = batchRegistries.woodcutting.byId(
          const MelvorId('melvorItA:Abyssia'),
        )!;
        final state = GlobalState.test(
          batchRegistries,
          equipment: ring,
          skillStates: {
            Skill.woodcutting: SkillState(
              xp: startXpForLevel(99),
              masteryPoolXp: 0,
            ),
          },
          dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
        ).startAction(abyssia, random: Random(1));
        const away = Duration(hours: 2);
        final stepped = resumes(state, away, batch: false, runs: 30);
        final batched = resumes(state, away, batch: true, runs: 30);
        double fmAbyssalXp(ResumeOutcome o) =>
            o.after.skillState(Skill.firemaking).abyssalXp;
        expect(
          stepped.first.after.skillState(Skill.firemaking).abyssalXp,
          greaterThan(0),
        );
        expectSameDistribution(
          'Firemaking abyssal XP',
          [for (final o in stepped) fmAbyssalXp(o)],
          [for (final o in batched) fmAbyssalXp(o)],
        );
      });

      test('does not stop other skills batching', () {
        const bar = BenchCase('smithing', 'Bronze Bar');
        final state = saveFor(bar, BenchSave.empty).copyWith(equipment: ring);
        final refusals = <String>[];
        debugOnBatchRefused = refusals.add;
        addTearDown(() => debugOnBatchRefused = null);
        resumes(state, const Duration(hours: 1), batch: true, runs: 1);
        expect(
          refusals,
          isNot(contains(contains('woodcuttingAXPAddedAsFiremakingAXP'))),
        );
      });
    });
  });

  group('firemaking', () {
    const logs = BenchCase('firemaking', 'Burn Normal Logs');

    GlobalState withBonfire(BenchSave which) {
      final action = actionFor(logs) as FiremakingAction;
      return saveFor(logs, which).startBonfire(action, Random(1));
    }

    test('a batch ends when the bonfire burns out', () {
      final state = withBonfire(BenchSave.lateGame);
      expect(state.bonfire.isActive, isTrue);
      final builder = StateUpdateBuilder(state, batchCompletions: true);
      final used = batchCompletions(
        builder,
        actionFor(logs),
        ticksFromDuration(const Duration(hours: 10)),
        Random(1),
      );
      expect(used, greaterThan(0));
      expect(used, lessThanOrEqualTo(state.bonfire.ticksRemaining));
    });

    test('bonfires burn and relight as they do stepped', () {
      for (final which in BenchSave.values) {
        expectSameResumes(
          withBonfire(which),
          actionFor(logs),
          const Duration(hours: 2),
        );
      }
    });

    test('the share of the log price is paid every completion', () {
      // Normal Logs sell for too little for half to come to a coin.
      const magic = BenchCase('firemaking', 'Burn Magic Logs');
      final state = saveFor(magic, BenchSave.empty).copyWith(
        equipment: ringWithModifier(
          'firemakingLogCurrencyGain',
          50,
          scope: ModifierScope(currencyId: Currency.gp.id),
        ),
      );
      final stepped = resumes(
        state,
        const Duration(hours: 2),
        batch: false,
        runs: 1,
      );
      expect(stepped.single.after.currency(Currency.gp), greaterThan(0));
      expectSameResumes(state, actionFor(magic), const Duration(hours: 2));
    });
  });

  group('cooking', () {
    const shrimp = BenchCase('cooking', 'Shrimp');
    CookingAction recipe(String name) =>
        findAction(batchRegistries, BenchCase('cooking', name))
            as CookingAction;

    /// The late-game save cooking Shrimp, its food in the food slots, with
    /// [passive] recipes in the other areas and [inputs] of each of their
    /// ingredients.
    GlobalState cookingSave({
      Map<CookingArea, String> passive = const {},
      int inputs = 10000000,
      Equipment? equipment,
    }) {
      var state = withCookedFoodEquipped(
        saveFor(shrimp, BenchSave.lateGame),
        actionFor(shrimp),
      );
      if (equipment != null) state = state.copyWith(equipment: equipment);
      var cooking = state.cooking;
      var inventory = state.inventory;
      for (final MapEntry(key: area, value: name) in passive.entries) {
        final action = recipe(name);
        cooking = cooking.withAreaState(
          area,
          CookingAreaState(recipeId: action.id),
        );
        for (final id in action.recipe.inputs.keys) {
          inventory = inventory.adding(
            ItemStack(batchRegistries.items.byId(id), count: inputs),
          );
        }
      }
      return state
          .copyWith(cooking: cooking, inventory: inventory)
          .startAction(actionFor(shrimp), random: Random(1));
    }

    int batched(GlobalState state) => batchCompletions(
      StateUpdateBuilder(state, batchCompletions: true),
      actionFor(shrimp),
      ticksFromDuration(const Duration(hours: 1)),
      Random(1),
    );

    test('burnt cooks give coal and nothing else, as stepped', () {
      // The late-game mastery bonus makes every cook succeed; take most of
      // it away so some burn.
      final ring = Item(
        id: const MelvorId('test:burning_ring'),
        name: 'burning ring',
        itemType: 'Equipment',
        sellsFor: 1,
        validSlots: const [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          for (final (name, value) in const [
            ('successfulCookChance', -50),
            ('flatCoalGainedOnCookingFailure', 2),
          ])
            ModifierData(
              name: name,
              entries: [ModifierEntry(value: value)],
            ),
        ]),
      );
      final state = cookingSave(
        equipment: withCookedFoodEquipped(
          saveFor(shrimp, BenchSave.lateGame),
          actionFor(shrimp),
        ).equipment.equipGear(ring, EquipmentSlot.ring).$1,
      );
      expect(
        state.cookingSuccessChance(actionFor(shrimp) as CookingAction),
        lessThan(100),
      );
      expect(batched(state), greaterThan(0));
      expectSameResumes(state, actionFor(shrimp), const Duration(hours: 2));
    });

    test('passive areas cook alongside a batch, as stepped', () {
      final state = cookingSave(
        passive: {CookingArea.furnace: 'Bread', CookingArea.pot: 'Basic Soup'},
      );
      expect(batched(state), greaterThan(0));
      expectSameResumes(state, actionFor(shrimp), const Duration(hours: 2));
    });

    test('a passive area running out of ingredients is stepped', () {
      final state = cookingSave(
        passive: {CookingArea.furnace: 'Bread'},
        inputs: 50,
      );
      expect(batched(state), 0);
      expectSameResumes(state, actionFor(shrimp), const Duration(hours: 2));
    });

    test('cooked food goes to its food slot, as stepped', () {
      final state = cookingSave();
      expect(state.settings[GameplaySetting.autoEquipFood], isTrue);
      final cook = actionFor(shrimp) as CookingAction;
      // Late-game cooks are mostly perfect: count both foods.
      final foods = [
        for (final id in [cook.productId, ?cook.perfectCookId])
          batchRegistries.items.byId(id),
      ];
      int inSlot(ResumeOutcome o) {
        var total = 0;
        for (final food in foods) {
          final slot = o.after.equipment.foodSlotWithItem(food);
          if (slot >= 0) total += o.after.equipment.foodSlots[slot]!.count;
        }
        return total;
      }

      final stepped = resumes(
        state,
        const Duration(hours: 2),
        batch: false,
        runs: 30,
      );
      final batchedRuns = resumes(
        state,
        const Duration(hours: 2),
        batch: true,
        runs: 30,
      );
      expect(inSlot(stepped.first), greaterThan(2));
      expectSameDistribution(
        'food in the slot',
        [for (final o in stepped) inSlot(o)],
        [for (final o in batchedRuns) inSlot(o)],
      );
    });
  });

  group('sale-price currency', () {
    // Each asked in the product's sale currency (GP here), on a save that
    // batches.
    for (final (name, value, c) in const [
      ('fishingCurrencyGainChance', 30, BenchCase('fishing', 'Raw Shrimp')),
      (
        'crafting30CurrencyGainChance',
        30,
        BenchCase('crafting', 'Leather Gloves'),
      ),
      ('currencyGainBasedOnProduct', 40, BenchCase('smithing', 'Bronze Bar')),
      (
        'currencyGainBasedOnProduct',
        40,
        BenchCase('herblore', 'Melee Accuracy Potion'),
      ),
      (
        'fletchingItemToCurrencyChance',
        30,
        BenchCase('fletching', 'Bronze Arrows'),
      ),
    ]) {
      test('$name on ${c.actionName}', () {
        final state = saveFor(c, BenchSave.lateGame).copyWith(
          equipment: ringWithModifier(
            name,
            value,
            scope: ModifierScope(currencyId: Currency.gp.id),
          ),
        );
        final refusals = <String>[];
        debugOnBatchRefused = refusals.add;
        addTearDown(() => debugOnBatchRefused = null);
        expect(
          batchCompletions(
            StateUpdateBuilder(state, batchCompletions: true),
            actionFor(c),
            ticksFromDuration(const Duration(hours: 1)),
            Random(1),
          ),
          greaterThan(0),
          reason: '$refusals',
        );
        final stepped = resumes(
          state,
          const Duration(minutes: 30),
          batch: false,
          runs: 1,
        );
        expect(stepped.single.after.currency(Currency.gp), greaterThan(0));
        expectSameResumes(state, actionFor(c), const Duration(hours: 2));
      });
    }

    test('a sold fletched stack is priced after doubleItemsSkill', () {
      const c = BenchCase('fletching', 'Bronze Arrows');
      final ring = Item(
        id: const MelvorId('test:selling_ring'),
        name: 'selling ring',
        itemType: 'Equipment',
        sellsFor: 1,
        validSlots: const [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'fletchingItemToCurrencyChance',
            entries: [
              ModifierEntry(
                value: 30,
                scope: ModifierScope(currencyId: Currency.gp.id),
              ),
            ],
          ),
          const ModifierData(
            name: 'doubleItemsSkill',
            entries: [ModifierEntry(value: 1)],
          ),
        ]),
      );
      final save = saveFor(c, BenchSave.lateGame);
      final state = save.copyWith(
        equipment: save.equipment.equipGear(ring, EquipmentSlot.ring).$1,
      );
      expect(
        batchCompletions(
          StateUpdateBuilder(state, batchCompletions: true),
          actionFor(c),
          ticksFromDuration(const Duration(hours: 1)),
          Random(1),
        ),
        greaterThan(0),
      );
      expectSameResumes(state, actionFor(c), const Duration(hours: 2));
    });
  });

  group('thieving', () {
    const man = BenchCase('thieving', 'Man');

    /// Why a batch of [c] on [state] refused, or empty if it batched.
    List<String> refusals(GlobalState state, BenchCase c) {
      final reasons = <String>[];
      debugOnBatchRefused = reasons.add;
      addTearDown(() => debugOnBatchRefused = null);
      final used = batchCompletions(
        StateUpdateBuilder(state, batchCompletions: true),
        actionFor(c),
        ticksFromDuration(const Duration(hours: 1)),
        Random(1),
      );
      expect(used > 0, reasons.isEmpty, reason: '$reasons');
      return reasons;
    }

    test('a pickpocket that can fail is stepped', () {
      // The late-game thief cannot always fool the Lumberjack.
      const lumberjack = BenchCase('thieving', 'Lumberjack');
      expect(
        refusals(saveFor(lumberjack, BenchSave.lateGame), lumberjack),
        contains('a pickpocket can fail'),
      );
    });

    test("the Jester's Hat is stepped", () {
      final state = saveFor(man, BenchSave.lateGame);
      final hat = batchRegistries.items.byId(jestersHatId);
      final slot = hat.validSlots.first;
      final worn = state.copyWith(
        equipment: state.equipment.equipGear(hat, slot).$1,
      );
      expect(
        refusals(worn, man),
        contains("the Jester's Hat pays for rare finds"),
      );
    });

    test('a Devil synergy is stepped', () {
      final state = saveFor(man, BenchSave.lateGame).copyWith(
        equipment: ringWithModifier('summoningSynergy_Leprechaun_Devil', 1),
      );
      expect(
        refusals(state, man),
        contains('a Devil synergy rolls each pickpocket'),
      );
    });

    // Each on its own (a test ring, which also takes off the late-game
    // gear: the late-game thief still never fails against the Man).
    for (final (name, value, scope) in [
      ('currencyGain', 37, ModifierScope(currencyId: Currency.gp.id)),
      (
        'flatThievingCurrencyGain',
        13,
        ModifierScope(currencyId: Currency.gp.id),
      ),
      (
        'minThievingCurrencyGain',
        60,
        ModifierScope(currencyId: Currency.gp.id),
      ),
      ('thievingAreaUniqueChance', 5, const ModifierScope()),
    ]) {
      test(name, () {
        final state = saveFor(
          man,
          BenchSave.lateGame,
        ).copyWith(equipment: ringWithModifier(name, value, scope: scope));
        expect(refusals(state, man), isEmpty);
        expectSameResumes(state, actionFor(man), const Duration(hours: 2));
      });
    }
  });
}
