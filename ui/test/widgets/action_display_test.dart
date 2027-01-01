import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_display_parts.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';

import '../helpers/ui_harness.dart';

/// Both selected-action panels (production recipes, and fishing / alt.
/// magic) are built from the same parts, so they read the same.
void main() {
  GlobalState maxLevel(UiTester t, Skill skill, {Inventory? inventory}) =>
      t.state(
        inventory: inventory,
        skillStates: {
          skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
        },
      );

  for (final route in ['smithing', 'fishing', 'alt_magic']) {
    testScreen('$route shows the duration badge beside Start', (t) async {
      final skill = switch (route) {
        'smithing' => Skill.smithing,
        'fishing' => Skill.fishing,
        _ => Skill.altMagic,
      };
      await t.pumpRoute('/$route', maxLevel(t, skill));
      expect(find.byType(ActionDisplayFrame), findsOneWidget);
      expect(find.byType(ActionStartButton), findsOneWidget);
      // Fishing shows its min-max range instead of one duration.
      expect(
        find.byType(DurationBadgeCell),
        route == 'fishing' ? findsNothing : findsWidgets,
      );
    });
  }

  testScreen('picking an alternative recipe switches the inputs', (t) async {
    final shafts = t.registries.fletching.actions.firstWhere(
      (a) => a.name == 'Arrow Shafts',
    );
    final state = maxLevel(
      t,
      Skill.fletching,
    ).setSelectedSkillAction(Skill.fletching, shafts.id.localId);
    await t.pumpRoute('/fletching', state);
    expect(find.byType(RecipeSelector), findsOneWidget);
    expect(find.text('Recipe:'), findsOneWidget);
    expect(find.text('Requires:'), findsOneWidget);
    expect(find.text('You Have:'), findsOneWidget);

    await t.tap(find.byType(DropdownButton<int>));
    // The button shows the selected option, then the open menu lists them
    // all; tap the menu's second option.
    // The item sits under the menu row's ink, which takes the tap.
    await t.tester.tap(
      find.byType(DropdownMenuItem<int>).at(2),
      warnIfMissed: false,
    );
    await t.settle();
    final selection = t.store.state
        .actionState(shafts.id)
        .recipeSelection(shafts);
    expect(selection, isA<SelectedRecipe>());
    expect((selection as SelectedRecipe).index, 1);
  });

  testScreen('each alternative recipe says how many it can make', (t) async {
    final shafts = t.registries.fletching.actions.firstWhere(
      (a) => a.name == 'Arrow Shafts',
    );
    final logs = shafts.recipe.alternatives!.first.inputs;
    final state = maxLevel(
      t,
      Skill.fletching,
      inventory: Inventory.fromItems(t.registries.items, [
        for (final MapEntry(key: id, value: count) in logs.entries)
          ItemStack(t.registries.items.byId(id), count: count * 2),
      ]),
    ).setSelectedSkillAction(Skill.fletching, shafts.id.localId);
    final canMake = state.maxProducible(shafts, recipeIndex: 0)!;
    expect(canMake, greaterThan(0));

    await t.pumpRoute('/fletching', state);
    await t.tap(find.byType(DropdownButton<int>));
    expect(find.text('Makes $canMake'), findsWidgets);
    expect(find.text('Makes 0'), findsWidgets);
  });

  testScreen('the recipe menu is as wide as its recipes, not the page', (
    t,
  ) async {
    final thief = t.registries.summoning.actions.firstWhere(
      (a) => a.summonId.localId == 'GolbinThief',
    );
    final state = maxLevel(t, Skill.summoning)
        .copyWith(summoning: SummoningState(marks: {thief.productId: 1}))
        .setSelectedSkillAction(Skill.summoning, thief.id.localId);
    await t.pumpRoute('/summoning', state);
    await t.tap(find.text('Tablets'));
    await t.tap(find.byType(DropdownButton<int>));
    final recipes = find.byType(DropdownMenuItem<int>);
    expect(recipes, findsWidgets);
    for (final element in recipes.evaluate()) {
      expect(element.size!.width, lessThan(500));
    }
  }, size: UiTester.wide);

  testScreen('a familiar with one recipe offers no recipe picker', (t) async {
    for (final (name, picker) in [
      ('Occultist', findsNothing),
      ('GolbinThief', findsOneWidget),
    ]) {
      final familiar = t.registries.summoning.actions.firstWhere(
        (a) => a.summonId.localId == name,
      );
      final state = maxLevel(t, Skill.summoning)
          .copyWith(summoning: SummoningState(marks: {familiar.productId: 1}))
          .setSelectedSkillAction(Skill.summoning, familiar.id.localId);
      await t.pumpRoute('/summoning', state);
      await t.tap(find.text('Tablets'));
      expect(find.byType(ActionStartButton), findsOneWidget);
      expect(find.byType(RecipeSelector), picker, reason: name);
    }
  });

  testScreen('a locked action says what level unlocks it', (t) async {
    final locked = t.registries.smithing.actions.firstWhere(
      (a) => a.unlockLevel > 1,
    );
    final state = t.state().setSelectedSkillAction(
      Skill.smithing,
      locked.id.localId,
    );
    await t.pumpRoute('/smithing', state);
    expect(find.byType(LockedActionCard), findsOneWidget);
    expect(find.text(' Level ${locked.unlockLevel}'), findsWidgets);
  });
}
