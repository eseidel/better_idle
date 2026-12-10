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

  /// A weapon dealing [damageType].
  Item weapon(DamageType damageType) => Item(
    id: MelvorId('melvorD:Weapon_${damageType.name}'),
    name: 'Weapon',
    itemType: 'Weapon',
    sellsFor: 0,
    validSlots: const [EquipmentSlot.weapon],
    damageType: damageType,
  );

  /// A player at 99 Prayer and [abyssalLevel] abyssal Prayer, dealing
  /// [damageType] (Abyssal, as abyssal prayers need).
  GlobalState stateWith({
    int abyssalLevel = 1,
    int points = 0,
    int soulPoints = 0,
    Set<MelvorId> active = const {},
    Inventory? inventory,
    DamageType damageType = DamageType.abyssal,
  }) => GlobalState.test(
    abyss,
    equipment: const Equipment.empty()
        .equipGear(weapon(damageType), EquipmentSlot.weapon)
        .$1,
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
    // Player.togglePrayer rejects a prayer from another book. Pure damage
    // is the one both books allow.
    final state = stateWith(
      points: 100,
      soulPoints: 100,
      damageType: DamageType.pure,
    ).togglePrayer(prayer('melvorF:Thick_Skin'));
    expect(state.prayerBlocker(savagery()), PrayerBlocker.mixedBooks);
  });

  test('abyssal prayers give abyssal Prayer XP, not Prayer XP', () {
    // Player.rewardXPAndPetsForDamage splits prayerRatio by isAbyssal.
    final state = PrayerState(active: {savagery().id});
    expect(state.xpForDamage(300, abyss.prayers, numberMultiplier: 10), 0);
    expect(
      state.abyssalXpForDamage(300, abyss.prayers, numberMultiplier: 10),
      10,
    );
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

  group('damage types (BasePrayer.canUseWithDamageType)', () {
    test('a prayer allows the damage types its data lists', () {
      expect(savagery().allowedDamageTypes, {
        DamageType.abyssal,
        DamageType.eternal,
        DamageType.pure,
      });
      final thickSkin = prayer('melvorF:Thick_Skin');
      expect(thickSkin.canUseWith(DamageType.normal), isTrue);
      expect(thickSkin.canUseWith(DamageType.abyssal), isFalse);
    });

    test('a prayer the weapon damage type does not allow stays off '
        '(Player.canEnablePrayer)', () {
      final normal = stateWith(
        points: 100,
        soulPoints: 100,
        damageType: DamageType.normal,
      );
      expect(normal.prayerBlocker(savagery()), PrayerBlocker.wrongDamageType);
      expect(() => normal.togglePrayer(savagery()), throwsStateError);
      expect(normal.prayerBlocker(prayer('melvorF:Thick_Skin')), isNull);

      final abyssal = stateWith(points: 100, soulPoints: 100);
      expect(
        abyssal.prayerBlocker(prayer('melvorF:Thick_Skin')),
        PrayerBlocker.wrongDamageType,
      );
      expect(abyssal.prayerBlocker(savagery()), isNull);
    });

    test('restoring prayers skips those the damage type forbids', () {
      final thickSkin = prayer('melvorF:Thick_Skin');
      final state = stateWith(points: 100, soulPoints: 100).copyWith(
        prayer: PrayerState(
          points: 100,
          soulPoints: 100,
          lastActive: {thickSkin.id},
        ),
      );
      expect(state.restorePrayers().prayer.active, isEmpty);
    });
  });

  test('soul points round-trip through JSON', () {
    const state = PrayerState(points: 3, soulPoints: 7);
    expect(PrayerState.fromJson(state.toJson()), state);
  });
}
