import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ui/src/logic/raid_actions.dart';
import 'package:ui/src/widgets/pet_found_dialog.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('remembers the difficulty and starts a raid', (t) async {
    final store = await t.pumpRoute('/golbin_raid', t.state());

    await t.tap(find.text('Hard'));
    expect(store.state.golbinRaid.selectedDifficulty, RaidDifficulty.hard);

    await t.tap(find.text('Start raid'));
    final run = store.state.golbinRaid.run;
    expect(run?.difficulty, RaidDifficulty.hard);
    // Hard opens with a positive modifier pick.
    expect(find.text('Pick a blessing'), findsOneWidget);
  });

  testScreen('a modifier pick is one tap', (t) async {
    final state = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.medium).startRaid(Random(1));
    final store = await t.pumpRoute('/golbin_raid', state);

    await t.tap(find.textContaining(RegExp('^(You|Golbins): ')).first);
    expect(find.text('Pick a curse'), findsOneWidget);
    await t.tap(find.textContaining(RegExp('^(You|Golbins): ')).first);
    expect(store.state.golbinRaid.run?.phase, isA<RaidSpawning>());
  });

  // RaidManager.getItemChoices: an alt offer shows its random specials.
  testScreen('an alt offer names its special attacks', (t) async {
    final started = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(2));
    final special = t.registries.combatEffects.attack(
      t.registries.golbinRaid.specialAttackIds.first,
    );
    final sword = t.registries.items.byName('Bronze Sword');
    final run = started.golbinRaid.run!.copyWith(
      phase: RaidChoosingItem(
        category: RaidItemCategory.weapons,
        offers: [
          RaidItemOffer(sword, 1, altAttackIds: [special.id]),
        ],
      ),
    );
    final state = started.copyWith(golbinRaid: started.golbinRaid.withRun(run));
    final store = await t.pumpRoute('/golbin_raid', state);

    expect(find.text('Special: ${special.name}'), findsOneWidget);
    await t.tap(find.text('Bronze Sword'));
    expect(
      store.state.golbinRaid.run!.player.altAttacks[EquipmentSlot.weapon],
      [special.id],
    );
  });

  testScreen('between waves: category, then item, in two taps', (t) async {
    final started = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(2));
    final run = started.golbinRaid.run!.copyWith(
      wave: 1,
      phase: const RaidChoosingCategory(),
    );
    final state = started.copyWith(golbinRaid: started.golbinRaid.withRun(run));
    final store = await t.pumpRoute('/golbin_raid', state);

    expect(find.text('Wave 2'), findsOneWidget);
    await t.tap(find.text('Weapons'));
    final phase = store.state.golbinRaid.run!.phase as RaidChoosingItem;
    expect(phase.offers, hasLength(3));

    // Tap the first offer's card: its name can also show elsewhere (gear
    // worn), or on another offer.
    final offered = phase.offers.first.item;
    await t.tap(find.byKey(const ValueKey('raid-offer-0')));
    final after = store.state.golbinRaid.run!;
    // Weapon offers include thrown weapons, which go in the quiver.
    expect(after.player.gear.values, contains(offered));
    expect(after.phase, isA<RaidSpawning>());
  });

  testScreen('raid prayers toggle in one tap once unlocked', (t) async {
    final state = GlobalState.test(
      t.registries,
      shop: ShopState(
        purchaseCounts: {
          const MelvorId('melvorD:PrayerUnlock'): 1,
          const MelvorId('melvorD:StartingPrayerPoints'): 1,
        },
      ),
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(5));
    final store = await t.pumpRoute('/golbin_raid', state);

    await t.tap(find.byTooltip(RegExp('^Thick Skin')));
    final prayer = store.state.golbinRaid.run!.player.prayer;
    expect(prayer.active, {const MelvorId('melvorF:Thick_Skin')});
    // The main player's prayers are separate.
    expect(store.state.prayer.active, isEmpty);
  });

  testScreen('no prayer card until the raid shop unlocks it', (t) async {
    final state = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(5));
    await t.pumpRoute('/golbin_raid', state);
    expect(find.text('Prayer'), findsNothing);
  });

  testScreen('a magic raid player picks its spell in one tap', (t) async {
    final started = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(4));
    final staff = t.registries.items.byName('Staff of Air');
    final run = started.golbinRaid.run!;
    // Wave 10: magic level 11 casts Wind Strike, Water Strike and Earth
    // Strike.
    final magic = run.copyWith(wave: 10, player: run.player.equip(staff));
    final state = started.copyWith(
      golbinRaid: started.golbinRaid.withRun(magic),
    );
    final store = await t.pumpRoute('/golbin_raid', state);

    expect(find.widgetWithText(ChoiceChip, 'Wind Strike'), findsOneWidget);
    await t.tap(find.widgetWithText(ChoiceChip, 'Water Strike'));
    expect(store.state.golbinRaid.attackSpellId?.localId, 'WaterStrike');
    final chip = t.tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Water Strike'),
    );
    expect(chip.selected, isTrue);
  });

  testScreen('fleeing asks first, then pays out', (t) async {
    final state = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(3));
    final store = await t.pumpRoute('/golbin_raid', state);

    await t.tap(find.widgetWithText(OutlinedButton, 'Flee'));
    await t.tap(find.widgetWithText(FilledButton, 'Flee'));
    expect(store.state.golbinRaid.run, isNull);
    expect(store.state.golbinRaid.history, hasLength(1));
    expect(find.text('Start raid'), findsOneWidget);
  });

  testScreen('a pet unlocked mid-raid shows the pet dialog', (t) async {
    const golbinId = Statistics.golbinMonsterId;
    final pet = t.registries.combat.monsterById(golbinId).killPet!;
    // One golbin short of the Golden Golbin.
    var statistics = const Statistics.empty();
    for (var i = 0; i < pet.kills - 1; i++) {
      statistics = statistics.recordingMonsterKill(golbinId);
    }
    final state = GlobalState.test(
      t.registries,
      statistics: statistics,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(0));
    final store = await t.pumpRoute('/golbin_raid', state);

    final random = Random(0);
    for (var i = 0; i < 20000; i++) {
      final run = store.state.golbinRaid.run;
      if (run == null || store.state.unlockedPets.contains(pet.petId)) break;
      store.dispatchSync(
        run.isChoosing
            ? SkipRaidOfferAction()
            : AdvanceRaidAction(1, random: random),
      );
    }
    expect(store.state.unlockedPets, contains(pet.petId));
    await t.tester.pumpAndSettle();
    expect(find.byType(PetFoundDialog), findsOneWidget);
  });
}
