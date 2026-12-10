import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/production_action_display.dart';

import '../helpers/ui_harness.dart';

/// Every recipe screen opens on the recipe the player last picked, not on the
/// first one again.
void main() {
  final recipeScreens =
      <(String, Skill, List<SkillAction> Function(Registries))>[
        ('smithing', Skill.smithing, (r) => r.smithing.actions),
        ('crafting', Skill.crafting, (r) => r.crafting.actions),
        ('fletching', Skill.fletching, (r) => r.fletching.actions),
        ('herblore', Skill.herblore, (r) => r.herblore.actions),
        ('runecrafting', Skill.runecrafting, (r) => r.runecrafting.actions),
      ];

  for (final (route, skill, actionsOf) in recipeScreens) {
    testScreen('$route remembers the recipe after leaving the page', (t) async {
      final actions = actionsOf(t.registries);
      final state = t.state(
        skillStates: {
          skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
        },
      );
      await t.pumpRoute('/$route', state);

      SkillAction shown() => t.tester
          .widget<ProductionActionDisplay>(find.byType(ProductionActionDisplay))
          .action;
      final first = shown();
      final other = actions.firstWhere(
        (a) => a.id != first.id && a.name != first.name,
      );

      await t.tap(find.text(other.name).first);
      expect(shown().id, other.id);
      expect(t.store.state.selectedSkillAction(skill), other.id.localId);

      await t.goTo('/bank');
      await t.goTo('/$route');
      expect(shown().id, other.id);
    });
  }
}
