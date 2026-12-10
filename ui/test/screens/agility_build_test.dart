import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor: agility.js `buildObstacleOnClick` checks skillRequirements, and
  // `addSingleObstacleBuildCost` charges every currency.
  testScreen('obstacle picker shows requirements and every currency', (
    t,
  ) async {
    final pipeClimb = t.registries.agility.obstacles.firstWhere(
      (o) => o.name == 'Pipe Climb',
    );
    final state = t.state(
      skillStates: {
        Skill.agility: SkillState(xp: startXpForLevel(20), masteryPoolXp: 0),
      },
      currencies: const {Currency.gp: 1000000, Currency.slayerCoins: 10000},
    );
    expect(state.unmetAgilityRequirements(pipeClimb), hasLength(2));

    // The screen offers the first empty slot; fill the ones before Pipe
    // Climb's.
    var agility = state.agility;
    for (var slot = 0; slot < pipeClimb.category; slot++) {
      final obstacle = t.registries.agility.obstacles.firstWhere(
        (o) => o.category == slot,
      );
      agility = agility.withObstacle(Realm.melvor, slot, obstacle.id);
    }
    await t.pumpRoute('/agility', state.copyWith(agility: agility));
    await t.tap(find.text('Build Obstacle'));

    expect(find.text('Pipe Climb'), findsOneWidget);
    expect(find.text('Requires Strength level 10'), findsOneWidget);
    expect(find.text('Requires Defence level 10'), findsOneWidget);
    expect(find.text('1,000 SC'), findsWidgets);
  });
}
