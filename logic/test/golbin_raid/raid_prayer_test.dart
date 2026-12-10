import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Prayer prayer(String localId) =>
      testRegistries.prayers.byId(MelvorId('melvorF:$localId'));

  /// A raid on easy with the raid shop's prayer purchases bought.
  GlobalState raid({
    bool unlocked = true,
    int prayerLevels = 0,
    int startingPoints = 1,
    int seed = 1,
  }) {
    final counts = {
      if (unlocked) const MelvorId('melvorD:PrayerUnlock'): 1,
      if (prayerLevels > 0) const MelvorId('melvorD:PrayerLevel'): prayerLevels,
      const MelvorId('melvorD:StartingPrayerPoints'): startingPoints,
    };
    return GlobalState.test(
      testRegistries,
      shop: ShopState(purchaseCounts: counts),
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(seed));
  }

  RaidPlayer player(GlobalState state) => state.golbinRaid.run!.player;

  test('a raid starts with the starting prayer points', () {
    // Each Starting Prayer Points purchase adds 20.
    expect(player(raid(startingPoints: 2)).prayer.points, 40);
    expect(player(raid()).prayer.active, isEmpty);
  });

  test('prayers need the raid shop unlock', () {
    final state = raid(unlocked: false);
    expect(state.raidPrayerUnlocked, isFalse);
    expect(
      state.raidPrayerBlocker(prayer('Thick_Skin')),
      PrayerBlocker.raidLocked,
    );
    expect(
      () => state.toggleRaidPrayer(prayer('Thick_Skin')),
      throwsStateError,
    );
  });

  // RaidPlayer.getSkillLevel: Prayer is 1 + golbinRaidPrayerLevel.
  test('the raid prayer level comes from the raid shop', () {
    final base = raid();
    expect(base.raidPrayerLevel, 1);
    expect(base.raidPrayerBlocker(prayer('Thick_Skin')), isNull);
    expect(
      base.raidPrayerBlocker(prayer('Burst_of_Strength')),
      PrayerBlocker.levelTooLow,
    );
    final trained = raid(prayerLevels: 3);
    expect(trained.raidPrayerLevel, 4);
    expect(trained.raidPrayerBlocker(prayer('Burst_of_Strength')), isNull);
  });

  test('an active raid prayer adds its modifiers to the raid player only', () {
    final before = raid();
    final thickSkin = prayer('Thick_Skin');
    final state = before.toggleRaidPrayer(thickSkin);
    expect(player(state).prayer.isActive(thickSkin.id), isTrue);
    expect(
      state.raidModifiers.meleeEvasion,
      before.raidModifiers.meleeEvasion + 10,
    );
    // The main player's prayers are untouched.
    expect(state.prayer.active, isEmpty);

    final off = state.deactivateRaidPrayers();
    expect(player(off).prayer.active, isEmpty);
    expect(off.raidModifiers.meleeEvasion, before.raidModifiers.meleeEvasion);
    final restored = off.restoreRaidPrayers();
    expect(player(restored).prayer.isActive(thickSkin.id), isTrue);
  });

  // Player.consumePrayerPoints: each player attack costs pointsPerPlayer.
  test('raid prayers drain points as the raid player attacks', () {
    final random = Random(3);
    var state = raid().toggleRaidPrayer(prayer('Thick_Skin'));
    expect(player(state).prayer.points, 20);
    var ticks = 0;
    while (player(state).prayer.points == 20 && ticks < 1000) {
      state = state.advanceRaid(1, random);
      ticks++;
    }
    // Thick Skin costs 1 per attack, paid on the first attack.
    expect(state.golbinRaid.run!.wave, 0);
    expect(player(state).prayer.points, 19);
    expect(player(state).prayer.hasActive, isTrue);
  });

  test('raid prayers turn off when their points run out', () {
    final thickSkin = prayer('Thick_Skin');
    final broke = raid(startingPoints: 0);
    expect(broke.raidPrayerBlocker(thickSkin), PrayerBlocker.notEnoughPoints);

    final run = broke.golbinRaid.run!;
    final onePoint = run.copyWith(
      player: run.player.withPrayer(
        PrayerState(points: 1, active: {thickSkin.id}),
      ),
    );
    var state = broke.copyWith(golbinRaid: broke.golbinRaid.withRun(onePoint));
    final random = Random(3);
    var ticks = 0;
    while (player(state).prayer.points == 1 && ticks < 1000) {
      state = state.advanceRaid(1, random);
      ticks++;
    }
    expect(player(state).prayer.points, 0);
    expect(player(state).prayer.hasActive, isFalse);
  });

  test('raid prayers save with the raid', () {
    final state = raid().toggleRaidPrayer(prayer('Thick_Skin'));
    final loaded = GolbinRaidState.fromJson(
      testItems,
      state.golbinRaid.toJson(),
    );
    expect(loaded.run!.player.prayer, player(state).prayer);
  });
}
