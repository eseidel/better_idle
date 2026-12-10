import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor: agility.js `saveBlueprint` and `replaceCourseWithBlueprint`.
  testScreen('saves the course as a blueprint and rebuilds from it', (t) async {
    final obstacle = t.registries.agility.obstacles.firstWhere(
      (o) =>
          o.category == 0 &&
          o.requirements.isEmpty &&
          o.placement.realm == Realm.melvor,
    );
    final items = t.registries.items;
    final state = t
        .state(
          skillStates: {
            Skill.agility: SkillState(
              xp: startXpForLevel(99),
              masteryPoolXp: 0,
            ),
          },
          currencies: const {
            Currency.gp: 100000000,
            Currency.slayerCoins: 1000000,
          },
          inventory: Inventory.fromItems(items, [
            for (final MapEntry(:key, :value) in obstacle.itemCosts.entries)
              ItemStack(items.byId(key), count: value * 10),
          ]),
        )
        .buildAgilityObstacle(0, obstacle.id);
    final store = await t.pumpRoute('/agility', state);

    await t.tap(find.text('Blueprints'));
    await t.tap(find.widgetWithText(TextButton, 'Save').first);
    await t.tester.enterText(find.byType(TextField), 'Main');
    await t.tap(find.widgetWithText(TextButton, 'Save').last);
    expect(store.state.agility.blueprint(Realm.melvor, 0)?.name, 'Main');
    expect(find.text('Main'), findsOneWidget);

    store.dispatch(DestroyAgilityObstacleAction(slot: 0, realm: Realm.melvor));
    await t.settle();
    expect(store.state.agility.course(Realm.melvor).obstacles, isEmpty);

    await t.tap(find.widgetWithText(TextButton, 'Load').first);
    expect(find.text('1. ${obstacle.name}'), findsOneWidget);
    await t.tap(find.widgetWithText(ElevatedButton, 'Build'));
    expect(store.state.agility.course(Realm.melvor).obstacles, {
      0: obstacle.id,
    });
  });
}
