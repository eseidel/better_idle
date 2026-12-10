import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/batching/skill_batch.dart';
import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';
import '../test_helper.dart';
import 'batch_test_helpers.dart';

void main() {
  setUpAll(loadBatchRegistries);

  test('every batched case batches on a late-game save', () {
    // Guards against a batch that silently always steps (as one did on the
    // web, where `1 << 52` is 0). A fresh save levels up too often to batch
    // at the start.
    for (final c in batchedCases) {
      for (final which in [BenchSave.lateGame]) {
        final builder = StateUpdateBuilder(
          withCookedFoodEquipped(saveFor(c, which), actionFor(c)),
          batchCompletions: true,
        );
        final refusals = <String>[];
        debugOnBatchRefused = refusals.add;
        addTearDown(() => debugOnBatchRefused = null);
        expect(
          batchCompletions(
            builder,
            actionFor(c),
            ticksFromDuration(const Duration(hours: 1)),
            Random(1),
          ),
          greaterThan(0),
          reason:
              '${c.skill}:${c.actionName} on the ${which.name} save: '
              '$refusals',
        );
      }
    }
  });

  test('a stepped completion reads only modifiers the batch knows', () {
    final known = {...batchedModifiers, ...zeroOnlyModifiers};
    for (final c in batchedCases) {
      for (final which in BenchSave.values) {
        final names = <String>{};
        ModifierProvider.debugOnLookup = (name, _) => names.add(name);
        try {
          final builder = StateUpdateBuilder(saveFor(c, which));
          final action = actionFor(c);
          if (action is CookingAction) {
            completeCookingAction(builder, action, Random(1), isPassive: false);
          } else {
            completeAction(builder, action, random: Random(1));
          }
        } finally {
          ModifierProvider.debugOnLookup = null;
        }
        expect(
          names.difference(known).toList()..sort(),
          isEmpty,
          reason:
              'A ${c.skill} completion reads modifiers the batch does not '
              'know: model them in skill_batch.dart or list them as '
              'zero-only.',
        );
      }
    }
  });

  test('a sale-price currency chance steps the completions', () {
    // The batch does not model these sale-price payments yet.
    for (final (name, c) in const [
      ('fishingCurrencyGainChance', BenchCase('fishing', 'Raw Shrimp')),
      ('crafting30CurrencyGainChance', BenchCase('crafting', 'Leather Gloves')),
    ]) {
      final builder = StateUpdateBuilder(
        saveFor(
          c,
          BenchSave.lateGame,
        ).copyWith(equipment: ringWithModifier(name, 10)),
        batchCompletions: true,
      );
      final refusals = <String>[];
      debugOnBatchRefused = refusals.add;
      addTearDown(() => debugOnBatchRefused = null);
      expect(
        batchCompletions(
          builder,
          actionFor(c),
          ticksFromDuration(const Duration(hours: 1)),
          Random(1),
        ),
        0,
        reason: name,
      );
      expect(refusals, contains('a sale-price currency chance is not zero'));
    }
  });

  test('batches stop before a level up and step it', () {
    // A fresh save levels up within minutes: the level-ups still happen at
    // exactly the XP stepping would reach.
    const c = BenchCase('woodcutting', 'Normal Tree');
    final state = saveFor(c, BenchSave.empty);
    final (_, stepped) = consumeManyTicks(
      state,
      ticksFromDuration(const Duration(hours: 2)),
      random: Random(1),
      batch: false,
    );
    final (_, batched) = consumeManyTicks(
      state,
      ticksFromDuration(const Duration(hours: 2)),
      random: Random(1),
    );
    expect(
      batched.skillState(Skill.woodcutting).xp,
      stepped.skillState(Skill.woodcutting).xp,
    );
  });

  test('a short stretch is stepped, not batched', () {
    const c = BenchCase('woodcutting', 'Normal Tree');
    final builder = StateUpdateBuilder(
      saveFor(c, BenchSave.empty),
      batchCompletions: true,
    );
    // Fewer ticks than minBatchCompletions completions.
    expect(batchCompletions(builder, actionFor(c), 100, Random(1)), 0);
  });

  test('an action that could not restart is stepped, not batched', () {
    // Without its familiar's mark a tablet cannot be crafted again: stepping
    // stops after the completion in progress, so batching must too.
    const c = BenchCase('summoning', 'Summoning Familiar Golbin Thief');
    final state = saveFor(c, BenchSave.empty);
    final unmarked = state.copyWith(summoning: const SummoningState.empty());
    final builder = StateUpdateBuilder(unmarked, batchCompletions: true);
    final ticks = ticksFromDuration(const Duration(hours: 2));
    expect(batchCompletions(builder, actionFor(c), ticks, Random(1)), 0);
  });

  test('a batch ends at the next background event', () {
    const c = BenchCase('woodcutting', 'Normal Tree');
    final state = saveFor(c, BenchSave.empty);
    final builder = StateUpdateBuilder(state, batchCompletions: true);
    final background = builder.ticksUntilNextBackgroundEvent();
    final used = batchCompletions(
      builder,
      actionFor(c),
      ticksFromDuration(const Duration(hours: 10)),
      Random(1),
    );
    if (background != null) expect(used, lessThanOrEqualTo(background));
  });

  group('an equipped consumable', () {
    // The Woodcutting Scroll of XP is spent by every WoodcuttingAction
    // (Player.consumeItemQuantities).
    GlobalState withScrolls(int count) {
      const c = BenchCase('woodcutting', 'Normal Tree');
      final state = saveFor(c, BenchSave.lateGame);
      final scroll = batchRegistries.items.byId(
        const MelvorId('melvorF:Woodcutting_Scroll_Of_XP'),
      );
      final (equipment, _) = state.equipment.equipStackedItem(
        scroll,
        EquipmentSlot.consumable,
        count,
      );
      return state.copyWith(equipment: equipment);
    }

    int scrollsLeft(GlobalState state) =>
        state.equipment.stackCountInSlot(EquipmentSlot.consumable);

    int chops(GlobalState state) =>
        state.statistics.skillStat(Skill.woodcutting, SkillStat.actions);

    test('is spent once per batched completion', () {
      final state = withScrolls(100000);
      final builder = StateUpdateBuilder(state, batchCompletions: true);
      final used = batchCompletions(
        builder,
        actionFor(const BenchCase('woodcutting', 'Normal Tree')),
        ticksFromDuration(const Duration(hours: 1)),
        Random(1),
      );
      expect(used, greaterThan(0));
      final after = builder.build();
      final completions = chops(after) - chops(state);
      expect(completions, greaterThan(1));
      expect(scrollsLeft(state) - scrollsLeft(after), completions);
    });

    test('running out ends the batch, as stepping would', () {
      final state = withScrolls(5);
      final (_, batched) = consumeManyTicks(
        state,
        ticksFromDuration(const Duration(hours: 1)),
        random: Random(1),
      );
      expect(batched.equipment.gearInSlot(EquipmentSlot.consumable), isNull);
    });
  });
}
