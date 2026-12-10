import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A random whose doubles are always [value], to force preservation rolls.
class _FixedRandom implements Random {
  _FixedRandom(this.value);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  setUpAll(loadTestRegistries);

  Prayer prayer(String localId) =>
      testRegistries.prayers.byId(MelvorId('melvorF:$localId'));

  GlobalState stateWith({
    int prayerLevel = 99,
    int points = 0,
    Set<MelvorId> active = const {},
    Inventory? inventory,
  }) => GlobalState.test(
    testRegistries,
    skillStates: {
      Skill.prayer: SkillState(
        xp: startXpForLevel(prayerLevel),
        masteryPoolXp: 0,
      ),
    },
    prayer: PrayerState(points: points, active: active),
    inventory: inventory,
  );

  final prayers = PrayerRegistry(const [
    Prayer(
      id: MelvorId('test:Attack'),
      name: 'Attack',
      level: 1,
      pointsPerPlayer: 3,
    ),
    Prayer(
      id: MelvorId('test:Defend'),
      name: 'Defend',
      level: 1,
      pointsPerEnemy: 10,
    ),
    Prayer(
      id: Prayer.protectItemId,
      name: 'Protect Item',
      level: 1,
      pointsPerEnemy: 2,
    ),
  ]);
  const attack = MelvorId('test:Attack');
  const defend = MelvorId('test:Defend');

  group('PrayerState', () {
    test('round-trips through JSON', () {
      final state = PrayerState(
        points: 42,
        active: {attack},
        lastActive: {attack, defend},
      );
      expect(PrayerState.fromJson(state.toJson()), state);
      expect(PrayerState.maybeFromJson(null), isNull);
      expect(
        PrayerState.fromJson(const PrayerState.empty().toJson()),
        const PrayerState.empty(),
      );
    });

    test('remembers the set built by turning prayers on', () {
      final state = const PrayerState()
          .activate(attack)
          .activate(defend)
          .deactivate(attack);
      expect(state.active, {defend});
      expect(state.lastActive, {attack, defend});
      expect(state.canRestore, isTrue);
      expect(state.deactivateAll().active, isEmpty);
      expect(const PrayerState().canRestore, isFalse);
    });

    test('addPoints never goes below zero', () {
      expect(const PrayerState(points: 5).addPoints(-10).points, 0);
      expect(const PrayerState(points: 5).addPoints(3).points, 8);
    });

    test('drain pays each active prayer for its trigger', () {
      final state = PrayerState(points: 100, active: {attack, defend});
      final afterAttack = state.drain(
        PrayerTrigger.playerAttack,
        prayers: prayers,
        costs: PrayerCosts.none,
        random: Random(1),
      );
      expect(afterAttack.points, 97);
      final afterEnemy = state.drain(
        PrayerTrigger.enemyAttack,
        prayers: prayers,
        costs: PrayerCosts.none,
        random: Random(1),
      );
      expect(afterEnemy.points, 90);
      final afterRegen = state.drain(
        PrayerTrigger.regen,
        prayers: prayers,
        costs: PrayerCosts.none,
        random: Random(1),
      );
      expect(afterRegen, state);
    });

    test('drain turns every prayer off once the dearest is unaffordable', () {
      // Player.consumePrayerPoints: points < maxPrayerCost disables all.
      final state = PrayerState(points: 12, active: {attack, defend});
      final after = state.drain(
        PrayerTrigger.playerAttack,
        prayers: prayers,
        costs: PrayerCosts.none,
        random: Random(1),
      );
      expect(after.points, 9);
      expect(after.active, isEmpty);
      expect(after.lastActive, state.lastActive);
    });

    test('a free Protect Item is never paid for and stays on', () {
      final state = PrayerState(points: 3, active: {Prayer.protectItemId});
      const free = PrayerCosts(freeProtectItem: true);
      final after = state.drain(
        PrayerTrigger.enemyAttack,
        prayers: prayers,
        costs: free,
        random: Random(1),
      );
      expect(after, state);

      final withAttack = PrayerState(
        points: 3,
        active: {Prayer.protectItemId, attack},
      );
      final drained = withAttack.drain(
        PrayerTrigger.playerAttack,
        prayers: prayers,
        costs: free,
        random: Random(1),
      );
      expect(drained.points, 0);
      expect(drained.active, {Prayer.protectItemId});
    });

    test('prayers missing from the registry are ignored', () {
      final state = PrayerState(
        points: 10,
        active: {const MelvorId('gone:Prayer'), attack},
      );
      final after = state.drain(
        PrayerTrigger.playerAttack,
        prayers: prayers,
        costs: PrayerCosts.none,
        random: Random(1),
      );
      expect(after.points, 7);
    });

    test('xpForDamage gives a third of the per-attack cost per damage', () {
      // Player.rewardForDamage: prayerRatio = sum(pointsPerPlayer) / 3,
      // divided by numberMultiplier (10) like the other combat XP.
      final state = PrayerState(active: {attack, defend});
      expect(state.xpForDamage(100, prayers, numberMultiplier: 10), 10);
      // Fractional, with no minimum of 1.
      expect(
        state.xpForDamage(5, prayers, numberMultiplier: 10),
        closeTo(0.5, 1e-9),
      );
      expect(state.xpForDamage(0, prayers, numberMultiplier: 10), 0);
      final noXp = PrayerState(active: {defend});
      expect(noXp.xpForDamage(100, prayers, numberMultiplier: 10), 0);
    });
  });

  group('PrayerCosts', () {
    test('applies flat then percent cost modifiers, at least 1', () {
      // Player.applyCostModifiersToPrayerCost.
      expect(const PointCosts(flat: 2).modifiedCost(3), 5);
      expect(const PointCosts(percent: -50).modifiedCost(3), 1);
      expect(const PointCosts(percent: -90).modifiedCost(3), 1);
      expect(const PointCosts(percent: 50).modifiedCost(7), 10);
    });

    test('maxCost is the dearest trigger, zero for a free Protect Item', () {
      final protectItem = prayers.byId(Prayer.protectItemId);
      expect(PrayerCosts.none.maxCost(protectItem), 2);
      expect(const PrayerCosts(freeProtectItem: true).maxCost(protectItem), 0);
    });

    test('preservation waives a cost and is capped at 80%', () {
      // Player.applyPreservationToPrayerCost clamps the chance to 0..80.
      const always = PointCosts(preservationChance: 100);
      expect(always.roll(5, _FixedRandom(0.79)), 0);
      expect(always.roll(5, _FixedRandom(0.81)), 5);
      expect(PointCosts.none.roll(5, _FixedRandom(0)), 5);
    });

    test('preservation per point grows with the modified cost', () {
      // Player.applyPreservationToPrayerCost: prayerPointPreservationChance
      // plus prayerPointPreservationChancePerPoint times the cost after the
      // cost modifiers, capped at 80%.
      const perPoint = PointCosts(
        flat: 1,
        preservationChance: 10,
        preservationChancePerPoint: 5,
      );
      // A cost of 3 + 1 = 4: 10% + 4 * 5% = 30%.
      expect(perPoint.roll(3, _FixedRandom(0.29)), 0);
      expect(perPoint.roll(3, _FixedRandom(0.31)), 4);
      // A cost of 20: 10% + 100% is capped at 80%.
      expect(perPoint.roll(19, _FixedRandom(0.79)), 0);
      expect(perPoint.roll(19, _FixedRandom(0.81)), 20);
    });

    test('per-point preservation reads the Book of Prayers modifier', () {
      final costs = PrayerCosts.fromModifiers(
        StubModifierProvider({'prayerPointPreservationChancePerPoint': 1}),
      );
      expect(costs.prayerPoints.preservationChancePerPoint, 1);
      expect(costs.unholyPrayerPoints.preservationChancePerPoint, 1);
      // Soul points don't take it (Player.applyPreservationToSoulPointCost).
      expect(costs.soulPoints.preservationChancePerPoint, 0);
    });
  });

  group('GlobalState prayers', () {
    test('round-trips prayer state through JSON', () {
      final state = stateWith(points: 30, active: {prayer('Thick_Skin').id});
      final restored = GlobalState.fromJson(testRegistries, state.toJson());
      expect(restored.prayer, state.prayer);
      expect(restored.prayerPoints, 30);
    });

    test('a prayer needs the level and the points to turn on', () {
      final piety = prayer('Piety');
      expect(
        stateWith(prayerLevel: 82, points: 100).prayerBlocker(piety),
        PrayerBlocker.levelTooLow,
      );
      expect(
        stateWith(points: 6).prayerBlocker(piety),
        PrayerBlocker.notEnoughPoints,
      );
      expect(stateWith(points: 7).prayerBlocker(piety), isNull);
    });

    test('at most two prayers can be on', () {
      final state = stateWith(points: 100)
          .togglePrayer(prayer('Thick_Skin'))
          .togglePrayer(prayer('Burst_of_Strength'));
      expect(
        state.prayerBlocker(prayer('Clarity_of_Thought')),
        PrayerBlocker.tooManyActive,
      );
      expect(
        () => state.togglePrayer(prayer('Clarity_of_Thought')),
        throwsStateError,
      );
      // An active prayer can always be turned off.
      expect(state.prayerBlocker(prayer('Thick_Skin')), isNull);
      final off = state.togglePrayer(prayer('Thick_Skin'));
      expect(off.prayer.active, {prayer('Burst_of_Strength').id});
    });

    test('unholy prayers need unholy gear', () {
      const unholy = Prayer(
        id: MelvorId('test:Unholy'),
        name: 'Unholy',
        level: 1,
        book: PrayerBook.unholy,
      );
      expect(
        stateWith(points: 100).prayerBlocker(unholy),
        PrayerBlocker.needsUnholyGear,
      );
    });

    test('restorePrayers turns the last set back on', () {
      final thickSkin = prayer('Thick_Skin');
      final burst = prayer('Burst_of_Strength');
      final chosen = stateWith(
        points: 100,
      ).togglePrayer(thickSkin).togglePrayer(burst).deactivatePrayers();
      expect(chosen.prayer.active, isEmpty);
      final restored = chosen.restorePrayers();
      expect(restored.prayer.active, {thickSkin.id, burst.id});

      // Only what is affordable comes back, but the whole set is remembered.
      final poor = chosen.copyWith(prayer: chosen.prayer.copyWith(points: 0));
      final partly = poor.restorePrayers();
      expect(partly.prayer.active, isEmpty);
      expect(partly.prayer.lastActive, {thickSkin.id, burst.id});
    });

    test('active prayers add their modifiers to combat, not skilling', () {
      final piety = prayer('Piety');
      final state = stateWith(points: 100);
      final on = state.togglePrayer(piety);
      int combatMaxHit(GlobalState s) => s
          .createCombatModifierProvider(
            conditionContext: ConditionContext.empty,
          )
          .meleeMaxHit;
      expect(combatMaxHit(on) - combatMaxHit(state), 25);
      expect(
        on
            .createGlobalModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .meleeMaxHit,
        25,
      );
      final action = testRegistries.woodcutting.actions.first;
      expect(
        on
            .createActionModifierProvider(
              action,
              conditionContext: ConditionContext.empty,
              consumesOnType: null,
            )
            .meleeMaxHit,
        0,
      );
    });

    test('burying bones gives their prayer points', () {
      final bones = testRegistries.items.byId(const MelvorId('melvorD:Bones'));
      final dragon = testRegistries.items.byId(
        const MelvorId('melvorD:Dragon_Bones'),
      );
      final state = stateWith(
        inventory: Inventory.fromItems(testRegistries.items, [
          ItemStack(bones, count: 10),
          ItemStack(dragon, count: 2),
        ]),
      );
      final buried = state.buryBones(bones, 4).buryBones(dragon, 5);
      expect(buried.prayerPoints, 4 * 1 + 2 * 5);
      expect(buried.inventory.countOfItem(bones), 6);
      expect(buried.inventory.countOfItem(dragon), 0);
      expect(buried.buryBones(dragon, 1), same(buried));
    });

    test('only bones can be buried', () {
      final logs = testRegistries.items.byId(
        const MelvorId('melvorD:Normal_Logs'),
      );
      expect(() => stateWith().buryBones(logs, 1), throwsArgumentError);
    });
  });
}
