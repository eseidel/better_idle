import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  GlobalState newRaid(int seed) => GlobalState.test(
    testRegistries,
  ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(seed));

  RaidRun runOf(GlobalState state) => state.golbinRaid.run!;

  GlobalState withRun(GlobalState state, RaidRun run) =>
      state.copyWith(golbinRaid: state.golbinRaid.withRun(run));

  /// A melee special that hits more than once and can be any weapon's.
  SpecialAttack multiHitMelee() =>
      testRegistries.combatEffects.attacks.firstWhere(
        (attack) =>
            attack.attackCount > 1 &&
            attack.defaultChance > 0 &&
            (attack.attackTypes?.contains(SpecialAttackType.melee) ?? true) &&
            testRegistries.golbinRaid.specialAttackIds.contains(attack.id),
      );

  // RaidManager.specialAttackSelection: every raid item's specials.
  test('alt offers draw from the raid items specials', () {
    final pool = testRegistries.golbinRaid.specialAttackIds;
    expect(pool, isNotEmpty);
    for (var seed = 0; seed < 200; seed++) {
      final state = newRaid(seed);
      final run = runOf(state);
      final choosing = withRun(
        state,
        run.copyWith(phase: const RaidChoosingCategory()),
      ).chooseRaidCategory(RaidItemCategory.weapons, Random(seed));
      final offers = (runOf(choosing).phase as RaidChoosingItem).offers;
      for (final offer in offers.where((offer) => offer.isAlt)) {
        // RaidManager.getItemChoices: only items with specials are alt.
        expect(offer.item.specialAttacks, isNotEmpty);
        expect(pool, containsAll(offer.altAttackIds));
        // The rolled specials save with the offer.
        final loaded = RaidItemOffer.fromJson(
          testRegistries.items,
          offer.toJson(),
        );
        expect(loaded.altAttackIds, offer.altAttackIds);
        return;
      }
    }
    fail('no seed offered an alt weapon');
  });

  // RaidManager.equipItemCallback and RaidPlayer.getSlotAttacks: an alt
  // item attacks with its rolled specials, not its own.
  test('taking an alt offer replaces the slot specials', () {
    final special = multiHitMelee();
    final sword = testRegistries.items.byName('Bronze Sword');
    final state = newRaid(1);
    final run = runOf(state);
    final offered = withRun(
      state,
      run.copyWith(
        phase: RaidChoosingItem(
          category: RaidItemCategory.weapons,
          offers: [
            RaidItemOffer(sword, 1, altAttackIds: [special.id]),
          ],
        ),
      ),
    ).takeRaidOffer(0);
    final player = runOf(offered).player;
    expect(player.altAttacks[EquipmentSlot.weapon], [special.id]);
    final selection = offered.raidAttackSelection(runOf(offered));
    expect(
      selection.attacks.map((entry) => entry.attack.id),
      contains(special.id),
    );
    // Saved with the run.
    final loaded = RaidPlayer.fromJson(testRegistries.items, player.toJson());
    expect(loaded.altAttacks, player.altAttacks);

    // Equipping another weapon drops the alt specials.
    final plain = player.equip(testRegistries.items.byName('Iron Sword'));
    expect(plain.altAttacks, isEmpty);
  });

  // Character.attack: damageTakenPerAttack hurts the attacker as it attacks.
  test('the raid player takes self-damage from its own attack', () {
    final state = newRaid(3);
    final run = runOf(state).copyWith(
      playerModifiers: const [RaidModifier('damageTakenPerAttack', 20)],
    );
    var current = withRun(state, run);
    final random = Random(3);
    while (runOf(current).phase is! RaidFighting) {
      current = runOf(current).isChoosing
          ? current.skipRaidOffer()
          : current.advanceRaid(1, random);
    }
    final fight = runOf(current).phase as RaidFighting;
    // Only the player attacks this tick.
    current = withRun(
      current,
      runOf(
        current,
      ).copyWith(phase: fight.copyWith(playerTicks: 1, golbinTicks: 1000)),
    );
    final before = runOf(current).player.health.lostHp;
    current = current.advanceRaid(1, random);
    expect(runOf(current).player.health.lostHp, greaterThan(before));
  });

  // Character.attack: a multi-hit special's later hits come at its own
  // interval, then the turn ends.
  test('a multi-hit special attack lands hit after hit', () {
    final special = multiHitMelee();
    final state = newRaid(2);
    final run = runOf(state);
    final player = run.player.equip(
      testRegistries.items.byName('Bronze Sword'),
      altAttackIds: [special.id],
    );
    var current = withRun(state, run.copyWith(player: player));
    final random = Random(2);
    for (var i = 0; i < 20000; i++) {
      final now = current.golbinRaid.run;
      if (now == null) break;
      if (now.isChoosing) {
        current = current.skipRaidOffer();
        continue;
      }
      if (now.phase case RaidFighting(
        attacks: CombatAttacksState(player: final progress?),
        :final playerTicks,
      ) when progress.continues) {
        expect(progress.attackId, special.id);
        expect(progress.hitsDone, greaterThan(0));
        expect(playerTicks, lessThanOrEqualTo(hitIntervalTicks(special)));
        return;
      }
      current = current.advanceRaid(1, random);
    }
    fail('the special never fired');
  });
}
