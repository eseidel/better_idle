// cspell:words Brumia
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/batching/skill_batch.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's Firemaking oils (firemakingTicks.js): `oilMyLog` spends
/// ten of the chosen oil to coat the logs for its `oilInterval` of burning,
/// `addProvidedStats` gives the oil's modifiers while coated, and
/// `endOilingOfMyLog` oils the logs again while they burn.
void main() {
  late Registries abyss;
  late FiremakingAction brumia;
  late Item logs;
  late Item abyssalOil;
  late Item twistedOil;
  late Item shadowOil;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    brumia = abyss.firemaking.byId(const MelvorId('melvorItA:Brumia_Logs'))!;
    logs = abyss.items.byId(brumia.logId);
    abyssalOil = abyss.items.byName('Abyssal Firemaking Oil');
    twistedOil = abyss.items.byName('Twisted Firemaking Oil');
    shadowOil = abyss.items.byName('Shadow Firemaking Oil');
  });

  /// A level 99 player in Firemaking with the Abyssal realm open, holding
  /// [oil] of [oilItem] (Abyssal Firemaking Oil by default) and plenty of
  /// logs.
  GlobalState burner({int oil = 30, Item? oilItem}) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.firemaking: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(10),
      ),
    },
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    inventory: Inventory.fromItems(abyss.items, [
      ItemStack(logs, count: 100000),
      if (oil > 0) ItemStack(oilItem ?? abyssalOil, count: oil),
    ]),
  );

  ModifierProvider modifiersFor(GlobalState state) =>
      state.createActionModifierProvider(
        brumia,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );

  test('the six oils load with their intervals', () {
    final oils = abyss.items.all.where((i) => i.isFiremakingOil).toList();
    expect(oils, hasLength(6));
    for (final oil in oils) {
      expect(oil.oilInterval, const Duration(seconds: 69));
    }
    expect(logs.isFiremakingOil, isFalse);
  });

  test('oiling spends ten oil and coats the logs for its interval', () {
    final chosen = burner().selectFiremakingOil(abyssalOil);
    expect(chosen.firemakingOil.isOiling, isFalse);
    expect(chosen.canOilLogs, isTrue);

    final oiled = chosen.oilLogs();
    expect(oiled.inventory.countOfItem(abyssalOil), 20);
    expect(oiled.firemakingOil.isOiling, isTrue);
    expect(oiled.firemakingOil.ticksRemaining, 690);
    expect(oiled.activeFiremakingOil, abyssalOil);
  });

  test('oiling needs a chosen oil and ten of it', () {
    expect(burner().canOilLogs, isFalse);
    expect(() => burner().oilLogs(), throwsStateError);
    final short = burner(oil: 9).selectFiremakingOil(abyssalOil);
    expect(short.canOilLogs, isFalse);
    expect(short.oilLogs, throwsStateError);
  });

  test("the coating oil's modifiers apply to Firemaking", () {
    final chosen = burner().selectFiremakingOil(abyssalOil);
    final firemaking = Skill.firemaking.id;
    // Chosen but not coating: nothing yet.
    expect(modifiersFor(chosen).abyssalSkillXP(skillId: firemaking), 0);
    final oiled = chosen.oilLogs();
    expect(modifiersFor(oiled).abyssalSkillXP(skillId: firemaking), 4);
    expect(
      xpPerAction(oiled, brumia, modifiersFor(oiled)).abyssalXp,
      greaterThan(xpPerAction(chosen, brumia, modifiersFor(chosen)).abyssalXp),
    );
    // Stopping takes them away again.
    expect(
      modifiersFor(oiled.stopOilingLogs()).abyssalSkillXP(skillId: firemaking),
      0,
    );
  });

  test('scoped oil modifiers reach the products and random tables', () {
    final twisted = burner(
      oilItem: twistedOil,
    ).selectFiremakingOil(twistedOil).oilLogs();
    expect(
      modifiersFor(twisted).randomProductChance(
        skillId: Skill.firemaking.id,
        itemId: const MelvorId('melvorItA:Withered_Ash'),
      ),
      20,
    );

    final shadow = burner(
      oilItem: shadowOil,
    ).selectFiremakingOil(shadowOil).oilLogs();
    expect(
      modifiersFor(shadow).actionModifier(
        'additionalRandomAbyssalGemChance',
        skillId: Skill.firemaking.id,
        actionId: brumia.id.localId,
        categoryId: brumia.categoryId,
      ),
      5,
    );
  });

  test('choosing another oil stops the coating and keeps the choice', () {
    final oiled = burner().selectFiremakingOil(abyssalOil).oilLogs();
    expect(
      oiled.selectFiremakingOil(abyssalOil).firemakingOil.isOiling,
      isTrue,
    );
    final switched = oiled.selectFiremakingOil(twistedOil);
    expect(switched.firemakingOil.isOiling, isFalse);
    expect(switched.selectedFiremakingOil, twistedOil);
    expect(oiled.stopOilingLogs().selectedFiremakingOil, abyssalOil);
  });

  test('the coating burns only while logs burn and is renewed', () {
    final oiled = burner().selectFiremakingOil(abyssalOil).oilLogs();

    // Idle, the timer does not run.
    final (_, idle) = consumeManyTicks(oiled, 1000, random: Random(1));
    expect(idle.firemakingOil.ticksRemaining, 690);

    var state = oiled.startAction(brumia, random: Random(1));
    // 1000 ticks: the first coating runs out at 690 and the logs are oiled
    // again, 310 ticks into the second.
    final (timeAway, afterFirst) = consumeManyTicks(
      state,
      1000,
      random: Random(1),
    );
    state = afterFirst;
    expect(state.inventory.countOfItem(abyssalOil), 10);
    expect(state.firemakingOil.ticksRemaining, 380);
    expect(timeAway.changes.inventoryChanges.counts[abyssalOil.id], -10);

    // Then the last ten oil coat it again at 380, 620 ticks in.
    (_, state) = consumeManyTicks(state, 1000, random: Random(1));
    expect(state.inventory.countOfItem(abyssalOil), 0);
    expect(state.firemakingOil.ticksRemaining, 70);

    // With no oil left the coating stops when it runs out, keeping the
    // choice.
    (_, state) = consumeManyTicks(state, 100, random: Random(1));
    expect(state.firemakingOil.isOiling, isFalse);
    expect(state.selectedFiremakingOil, abyssalOil);
  });

  // A Firemaking batch ends when the coating runs out (skill_batch.dart),
  // so a batched resume burns and re-oils exactly as a stepped one does.
  test('a batch ends when the coating runs out', () {
    final state = burner(oil: 1000)
        .selectFiremakingOil(abyssalOil)
        .oilLogs()
        .startAction(brumia, random: Random(1));
    final used = batchCompletions(
      StateUpdateBuilder(state, batchCompletions: true),
      brumia,
      ticksFromDuration(const Duration(hours: 1)),
      Random(1),
    );
    expect(used, lessThanOrEqualTo(state.firemakingOil.ticksRemaining));
  });

  test('batched and stepped resumes burn oil alike', () {
    final state = burner()
        .selectFiremakingOil(abyssalOil)
        .oilLogs()
        .startAction(brumia, random: Random(1));
    final (_, stepped) = consumeManyTicks(
      state,
      2000,
      random: Random(3),
      batch: false,
    );
    final (_, batched) = consumeManyTicks(state, 2000, random: Random(3));
    expect(
      batched.firemakingOil.ticksRemaining,
      stepped.firemakingOil.ticksRemaining,
    );
    expect(
      batched.inventory.countOfItem(abyssalOil),
      stepped.inventory.countOfItem(abyssalOil),
    );
  });

  test('the chosen oil and its coating survive a save', () {
    final oiled = burner().selectFiremakingOil(abyssalOil).oilLogs();
    final loaded = GlobalState.fromJson(abyss, oiled.toJson());
    expect(loaded.selectedFiremakingOil, abyssalOil);
    expect(loaded.firemakingOil.ticksRemaining, 690);
    expect(loaded.firemakingOil.totalTicks, 690);

    final chosen = GlobalState.fromJson(abyss, oiled.stopOilingLogs().toJson());
    expect(chosen.selectedFiremakingOil, abyssalOil);
    expect(chosen.firemakingOil.isOiling, isFalse);

    expect(burner().toJson().containsKey('firemakingOil'), isFalse);
  });
}
