import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor: agility.js `buildPillarOnClick` and `forEachActiveObstacle`: the
  // Passive Pillar opens at Agility 99 and is active with 10 obstacles.
  testScreen('builds a passive pillar that waits for 10 obstacles', (t) async {
    final generosity = t.registries.agility.pillars.firstWhere(
      (p) => p.name == 'Pillar of Generosity',
    );
    final state = t.state(
      skillStates: {
        Skill.agility: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      currencies: const {Currency.gp: 100000000},
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(t.registries.items.byName('Gold Bar'), count: 5000),
        ItemStack(t.registries.items.byName('Silver Bar'), count: 5000),
      ]),
    );

    final store = await t.pumpRoute('/agility', state);
    await t.tap(find.text('Build Pillar'));
    expect(find.text('Pillar of Generosity'), findsOneWidget);

    final buildButtons = find.text('Build');
    // Pillars are listed in data order: Combat, Skilling, Generosity.
    await t.tap(buildButtons.at(2));
    expect(store.state.agility.course(Realm.melvor).pillars, {
      0: generosity.id,
    });
    expect(find.text('Passive Pillar: Pillar of Generosity'), findsOneWidget);
    expect(
      find.text('Inactive: needs 10 obstacles built in a row'),
      findsOneWidget,
    );
  });
}
