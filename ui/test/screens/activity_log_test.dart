import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/skill_image.dart';

import '../helpers/ui_harness.dart';

void main() {
  Finder image(String? media) =>
      find.byWidgetPredicate((w) => w is CachedImage && w.assetPath == media);

  testScreen('buying says how many and what it cost', (t) async {
    final shard = t.registries.items.byName('Summoning Shard (Silver)');
    final purchase = t.registries.shop.purchasesContainingItem(shard.id).first;
    final state = GlobalState.test(
      t.registries,
      gp: 100000000,
      skillStates: {
        Skill.summoning: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
    );
    await t.pumpRoute('/activity_log', state);
    await t.store.dispatchAndWait(
      PurchaseShopItemAction(purchaseId: purchase.id, count: 1000),
    );
    await t.settle();

    final bought = t.store.state.inventory.countOfItem(shard);
    final spent = state.gp - t.store.state.gp;
    expect(spent, greaterThan(0));
    expect(
      find.text('Bought ${preciseNumberString(bought)} ${shard.name}'),
      findsOneWidget,
    );
    expect(image(shard.media), findsWidgets);
    expect(image(Currency.gp.assetPath), findsWidgets);
    expect(t.store.state.activityLog.entries.single.amounts, [
      ActivityLogAmount(-spent, media: Currency.gp.assetPath),
    ]);
  });

  testScreen('equipping says how many went on', (t) async {
    final tablet = t.registries.items.byName('Ent');
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(tablet, count: 1500),
      ]),
      skillStates: {
        Skill.summoning: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
    );
    await t.pumpRoute('/activity_log', state);
    await t.store.dispatchAndWait(
      EquipGearAction(item: tablet, slot: EquipmentSlot.summon1),
    );
    await t.settle();
    expect(find.text('Equipped 1,500 ${tablet.name}'), findsOneWidget);
    expect(image(tablet.media), findsWidgets);
  });

  testScreen('a stop shows its skill and why', (t) async {
    await t.pumpRoute(
      '/activity_log',
      t.state().logActivity(
        'Stopped Summoning – Ent',
        at: DateTime.timestamp(),
        kind: ActivityLogKind.stopped,
        skill: Skill.summoning,
        reason: ActionStopReason.outOfInputs,
      ),
    );
    expect(find.text('Stopped Summoning – Ent'), findsOneWidget);
    expect(find.text('out of inputs'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillImage && w.skill == Skill.summoning && w.size == 24,
      ),
      findsWidgets,
    );
  });
}
