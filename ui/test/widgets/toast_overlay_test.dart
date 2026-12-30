import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/widgets/gain_popup.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Mining.rollForRandomGemVein notifies the player of the vein and its HP.
  testScreen('a located vein is announced', (t) async {
    await t.pumpRoute('/mining', t.state());
    toastService.showToast(
      const Changes.empty().copyWith(
        veinHpFound: const Counts<MelvorId>.empty().addCount(
          const MelvorId('melvorTotH:Onyx'),
          25,
        ),
      ),
    );
    await t.tester.pump();
    expect(find.text('Vein located: Onyx (+25 HP)'), findsOneWidget);
  }, expansions: {Expansion.throneOfTheHerald});

  testScreen('gear out of charges is announced', (t) async {
    await t.pumpRoute('/mining', t.state());
    toastService.showToast(
      const Changes.empty().copyWith(
        outOfCharges: {t.registries.items.byName('Mining Gloves').id},
      ),
    );
    await t.tester.pump();
    expect(find.text('Mining Gloves ran out of charges'), findsOneWidget);
  });

  // Skill.rollForAncientRelics and unlockAncientRelicsOnLevelUp notify.
  testScreen('a found Ancient Relic is announced', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    const relicId = MelvorId('melvorAoD:WoodcuttingRelic1');
    toastService.showToast(
      const Changes.empty().recordingRelicsFound({relicId}),
    );
    await t.tester.pump();
    final relic = t.registries.ancientRelics.byId(relicId);
    expect(find.text('Ancient Relic found: ${relic.name}'), findsOneWidget);
  }, expansions: {Expansion.atlasOfDiscovery});

  testScreen('a plain message is shown once and then hides', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    toastService
      ..showMessage('Level cap increase earned: pick a skill')
      ..showMessage('Level cap increase earned: pick a skill');
    await t.tester.pump();
    expect(
      find.text('Level cap increase earned: pick a skill'),
      findsOneWidget,
    );
    await t.tester.pump(const Duration(seconds: 2));
    await t.tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Level cap increase earned: pick a skill'), findsNothing);
  });

  testScreen('a running action shows a gain once, then only new ones', (
    t,
  ) async {
    await t.pumpRoute('/woodcutting', t.state());
    Future<void> chop({Counts<MelvorId>? finds}) async {
      toastService.showActionGain(
        const Changes.empty().copyWith(
          inventoryChanges: finds,
          skillXpChanges: const Counts<Skill>.empty().addCount(
            Skill.woodcutting,
            7,
          ),
        ),
      );
      await t.tester.pump();
    }

    // Quick actions keep gaining, but the strip still goes away.
    await chop();
    expect(find.text('+7 XP'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await t.tester.pump(const Duration(milliseconds: 500));
      await chop();
    }
    await t.tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining(RegExp(r'^\+\d+ XP')), findsNothing);

    // A new item shows, without the XP that was already seen.
    final nest = t.registries.items.byName('Bird Nest');
    await chop(finds: const Counts<MelvorId>.empty().addCount(nest.id, 1));
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('+7 XP'), findsNothing);

    // After a break, the XP shows again.
    await t.tester.pump(GainPopup.quietPeriod);
    await t.settle();
    await chop();
    expect(find.text('+7 XP'), findsOneWidget);
  });

  testScreen('what the player does by hand always shows', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    final gain = const Changes.empty().copyWith(
      skillXpChanges: const Counts<Skill>.empty().addCount(Skill.farming, 9),
    );
    for (var i = 0; i < 2; i++) {
      toastService.showToast(gain);
      await t.tester.pump();
      expect(find.text('+9 XP'), findsOneWidget);
      await t.tester.pump(GainPopup.showFor);
      await t.settle();
      expect(find.text('+9 XP'), findsNothing);
    }
  });

  Changes logsAndXp(Item logs) => const Changes.empty().copyWith(
    inventoryChanges: const Counts<MelvorId>.empty().addCount(logs.id, 3),
    skillXpChanges: const Counts<Skill>.empty().addCount(Skill.woodcutting, 7),
  );

  testScreen('item and XP pop-ups follow the display settings', (t) async {
    final logs = t.registries.items.byName('Normal Logs');
    final inventory = Inventory.fromItems(t.registries.items, [
      ItemStack(logs, count: 40),
    ]);
    await t.pumpRoute('/woodcutting', t.state(inventory: inventory));
    // The strip hides after a moment, then fades out.
    Future<void> hideToast() async {
      await t.tester.pump(const Duration(seconds: 2));
      await t.tester.pump(const Duration(milliseconds: 400));
    }

    toastService.showToast(logsAndXp(logs));
    await t.tester.pump();
    expect(find.text('+3'), findsOneWidget);
    expect(find.text('+7 XP'), findsOneWidget);
    await hideToast();

    DisplaySetting.xpNotifications.set(value: false);
    DisplaySetting.itemQuantityInNotifications.set(value: true);
    toastService.showToast(logsAndXp(logs));
    await t.tester.pump();
    expect(find.text('+3 (40)'), findsOneWidget);
    expect(find.text('+7 XP'), findsNothing);
    await hideToast();

    DisplaySetting.itemNotifications.set(value: false);
    toastService.showToast(logsAndXp(logs));
    await t.tester.pump();
    expect(find.textContaining('+3'), findsNothing);
  });
}
