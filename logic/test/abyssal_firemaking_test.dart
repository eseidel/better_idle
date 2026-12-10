// cspell:words Brumia Voidia
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal logs (firemakingTicks.js): realm-scoped, gated
/// on level 99 and an abyssal level, granting abyssal XP, with products
/// that scale with the log's abyssal level and bonfires that raise abyssal
/// XP.
void main() {
  late Registries abyss;
  late FiremakingAction brumia;
  late FiremakingAction voidia;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    FiremakingAction log(String id) =>
        abyss.firemaking.byId(MelvorId('melvorItA:$id'))!;
    brumia = log('Brumia_Logs');
    voidia = log('Voidia');
  });

  /// A level 99 player in Firemaking with the Abyssal realm open.
  GlobalState abyssalBurner() => GlobalState.test(
    abyss,
    skillStates: {
      Skill.firemaking: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
    },
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  test('abyssal logs load with Into the Abyss only', () {
    expect(
      testRegistries.firemaking.actions.where(
        (a) => a.placement.realm != Realm.melvor,
      ),
      isEmpty,
    );
    expect(brumia.placement.realm, Realm.abyssal);
    expect(brumia.placement.abyssalLevel, 10);
    expect(brumia.placement.abyssalXp, 9710);
    expect(brumia.xp, 0);
    expect(brumia.bonfireXPBonus, 0);
    expect(brumia.bonfireAbyssalXPBonus, 9);
    expect(abyssalBurner().realmsForSkill(Skill.firemaking), [
      Realm.melvor,
      Realm.abyssal,
    ]);
  });

  // Firemaking.computeProductInfo: Withered Ash's quantity is
  // floor(1 * 0.1 * the log's abyssal level), at least 1.
  test("Withered Ash scales with the log's abyssal level", () {
    Drop ash(FiremakingAction log) => log.products.firstWhere(
      (d) => d.itemId == const MelvorId('melvorItA:Withered_Ash'),
    );
    expect(ash(brumia).count, 1);
    expect(ash(voidia).count, 5);
    expect(ash(voidia).rate, closeTo(0.2, 1e-9));
  });

  // Firemaking.actionRewards: baseAbyssalExperience * (1 + bonfireBonusAXP
  // / 100), the bonus of whichever bonfire burns.
  test("an abyssal bonfire raises the burn's abyssal XP", () {
    final state = abyssalBurner();
    double abyssalXp(GlobalState state) => xpPerAction(
      state,
      brumia,
      state.createActionModifierProvider(
        brumia,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      ),
    ).abyssalXp;

    final withoutBonfire = abyssalXp(state);
    expect(withoutBonfire, 9710);

    final logs = abyss.items.byId(brumia.logId);
    final lit = state
        .copyWith(inventory: state.inventory.adding(ItemStack(logs, count: 10)))
        .startBonfire(brumia, Random(1));
    expect(lit.bonfire.abyssalXpBonus, 9);
    expect(lit.bonfire.xpBonus, 0);
    expect(abyssalXp(lit), closeTo(9710 * 1.09, 1e-9));
  });

  test('the abyssal XP bonus survives a save', () {
    final bonfire = BonfireState(
      actionId: brumia.id,
      ticksRemaining: 10,
      totalTicks: 10,
      xpBonus: 0,
      abyssalXpBonus: 9,
    );
    expect(BonfireState.fromJson(bonfire.toJson()).abyssalXpBonus, 9);
  });

  // Firemaking.lightBonfire: freeBonfires skips the log cost only when the
  // log has no abyssal bonfire (bonfireAXPBonus unset).
  test('freeBonfires does not make an abyssal bonfire free', () {
    expect(brumia.hasAbyssalBonfire, isTrue);
    // Riftwood sets bonfireAXPBonus to 0, which still counts.
    expect(
      abyss.firemaking
          .byId(const MelvorId('melvorItA:Riftwood_Logs'))!
          .hasAbyssalBonfire,
      isTrue,
    );
    expect(testRegistries.firemaking.actions.first.hasAbyssalBonfire, isFalse);

    final potion = abyss.items.byName('Controlled Heat Potion I');
    final logs = abyss.items.byId(brumia.logId);
    GlobalState withLogs(int count) => GlobalState.test(
      abyss,
      skillStates: {
        Skill.firemaking: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
      inventory: Inventory.fromItems(abyss.items, [
        ItemStack(potion, count: 1),
        if (count > 0) ItemStack(logs, count: count),
      ]),
      selectedPotions: {Skill.firemaking.id: potion.id},
    );

    expect(withLogs(5).canLightBonfire(brumia), isFalse);
    final lit = withLogs(15).startBonfire(brumia, Random(1));
    expect(lit.inventory.countOfItem(logs), 5);
    expect(lit.bonfire.isActive, isTrue);
  });
}
