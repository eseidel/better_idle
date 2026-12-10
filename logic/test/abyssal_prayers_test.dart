import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Abyssal prayers (Into the Abyss): unlocked by abyssal Prayer level and
/// paid for with soul points, which come from releasing souls.
void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  Prayer prayer(String id) => abyss.prayers.byId(MelvorId(id));
  Item item(String id) => abyss.items.byId(MelvorId(id));

  GlobalState stateWith({
    int abyssalLevel = 1,
    int points = 0,
    int soulPoints = 0,
    Set<MelvorId> active = const {},
    Inventory? inventory,
  }) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.prayer: SkillState(
        xp: startXpForLevel(99),
        abyssalXp: startXpForAbyssalLevel(abyssalLevel),
        masteryPoolXp: 0,
      ),
    },
    prayer: PrayerState(points: points, soulPoints: soulPoints, active: active),
    inventory: inventory,
  );

  // Savagery: abyssal level 1, 1 soul point per attack.
  Prayer savagery() => prayer('melvorItA:Savagery');

  test('an abyssal prayer needs its abyssal Prayer level', () {
    // ActivePrayer.abyssalLevel, checked by the prayer menu.
    final menace = prayer('melvorItA:Menace');
    expect(menace.abyssalLevel, 2);
    expect(
      stateWith(soulPoints: 100).prayerBlocker(menace),
      PrayerBlocker.abyssalLevelTooLow,
    );
    expect(
      stateWith(abyssalLevel: 2, soulPoints: 100).prayerBlocker(menace),
      isNull,
    );
  });

  test('abyssal prayers are paid for with soul points', () {
    // Player.canEnablePrayer: isAbyssal checks computeSoulPointMaxCost
    // against soulPoints, not prayer points.
    expect(
      stateWith(points: 100).prayerBlocker(savagery()),
      PrayerBlocker.notEnoughSoulPoints,
    );
    final on = stateWith(soulPoints: 1).togglePrayer(savagery());
    expect(on.prayer.isActive(savagery().id), isTrue);

    // Player.attack -> consumeSoulPoints(pointsPerPlayer).
    final drained = on.prayer.drain(
      PrayerTrigger.playerAttack,
      prayers: abyss.prayers,
      costs: PrayerCosts.none,
      random: Random(1),
    );
    expect(drained.soulPoints, 0);
    expect(drained.points, 0);
    // consumeSoulPoints: soulPoints < maxSoulPointCost disables them.
    expect(drained.active, isEmpty);
  });

  test('soul point cost modifiers apply only to soul point costs', () {
    // Player.applyCostModifiersToSoulPointCost.
    const costs = PrayerCosts(
      prayerPoints: PointCosts(flat: 5),
      soulPoints: PointCosts(flat: 2),
    );
    expect(costs.maxCost(savagery()), 3);
    final thickSkin = prayer('melvorF:Thick_Skin');
    expect(costs.maxCost(thickSkin), thickSkin.baseMaxCost + 5);
  });

  test('soul point preservation adds the bypass chance', () {
    // Player.applyPreservationToSoulPointCost: soulPointPreservationChance
    // + soulPointPreservationChanceBypass.
    final costs = PrayerCosts.fromModifiers(
      StubModifierProvider({
        'soulPointPreservationChance': 10,
        'soulPointPreservationChanceBypass': 15,
      }),
    );
    expect(costs.soulPoints.preservationChance, 25);
    expect(costs.prayerPoints.preservationChance, 0);
  });

  test('standard and abyssal prayers do not mix', () {
    // Player.togglePrayer rejects a prayer from another book.
    final state = stateWith(
      points: 100,
      soulPoints: 100,
    ).togglePrayer(prayer('melvorF:Thick_Skin'));
    expect(state.prayerBlocker(savagery()), PrayerBlocker.mixedBooks);
  });

  test('abyssal prayers give abyssal Prayer XP, not Prayer XP', () {
    // Player.rewardXPAndPetsForDamage splits prayerRatio by isAbyssal.
    final state = PrayerState(active: {savagery().id});
    expect(state.xpForDamage(300, abyss.prayers), 0);
    expect(state.abyssalXpForDamage(300, abyss.prayers), 10);
  });

  test('releasing souls gives their soul points', () {
    // Bank.releaseSoulItemOnClick, Bank.getSoulPointsPerSoul.
    final weak = item('melvorItA:Weak_Soul');
    expect(weak.isSoul, isTrue);
    expect(weak.soulPoints, 2);
    final state = stateWith(
      inventory: Inventory.fromItems(abyss.items, [ItemStack(weak, count: 5)]),
    );
    final released = state.releaseSouls(weak, 3);
    expect(released.prayer.soulPoints, 6);
    expect(released.inventory.countOfItem(weak), 2);
    // Releases only what is banked.
    expect(released.releaseSouls(weak, 10).prayer.soulPoints, 10);
    expect(
      () => state.releaseSouls(item('melvorD:Bones'), 1),
      throwsArgumentError,
    );
  });

  test('soul points round-trip through JSON', () {
    const state = PrayerState(points: 3, soulPoints: 7);
    expect(PrayerState.fromJson(state.toJson()), state);
  });
}
