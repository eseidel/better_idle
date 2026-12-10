import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';

import '../helpers/ui_harness.dart';

void main() {
  GameMode ancientRelics(UiTester t) =>
      t.registries.gameModes.byId(const MelvorId('melvorAoD:AncientRelics'));

  GlobalState afterChickenCoop(UiTester t) {
    final builder =
        StateUpdateBuilder(
          GlobalState.empty(t.registries, gameMode: ancientRelics(t)),
        )..incrementSequenceCompletion(
          SequenceType.dungeon,
          const MelvorId('melvorD:Chicken_Coop'),
        );
    return builder.state;
  }

  testScreen('the relics page lists each set and what is found', (t) async {
    final state = GlobalState.test(
      t.registries,
      gameMode: ancientRelics(t),
      foundRelics: {const MelvorId('melvorAoD:WoodcuttingRelic1')},
    );
    await t.pumpRoute('/ancient_relics', state);
    expect(find.text('Woodcutting'), findsWidgets);
    expect(find.text('1 / 5'), findsOneWidget);
    await t.tap(find.text('1 / 5'));
    expect(
      find.text(
        t.registries.ancientRelics
            .byId(const MelvorId('melvorAoD:WoodcuttingRelic1'))
            .name,
      ),
      findsOneWidget,
    );
  }, expansions: {Expansion.atlasOfDiscovery});

  testScreen('a level cap pick is made from the relics page', (t) async {
    final state = afterChickenCoop(t);
    final options = state.nextLevelCapChoice!.choice.options;
    final store = await t.pumpRoute('/ancient_relics', state);
    expect(find.text('Raise a level cap'), findsOneWidget);
    expect(find.text('5 picks left'), findsOneWidget);
    final skill = options.first;
    await t.tap(find.textContaining('${skill.name}: 10 →'));
    expect(store.state.levelCapFor(skill), greaterThan(10));
    expect(find.text('4 picks left'), findsOneWidget);
  }, expansions: {Expansion.atlasOfDiscovery});

  // Before: open the menu, Ancient Relics, then the skill (3 taps).
  // After: the skill, right on the combat page where the dungeon was won.
  testScreen('a level cap pick is made from the combat page', (t) async {
    final state = afterChickenCoop(t);
    final skill = state.nextLevelCapChoice!.choice.options.first;
    final store = await t.pumpRoute('/combat', state);
    await t.tap(find.textContaining('${skill.name}: 10 →'));
    expect(store.state.levelCapFor(skill), greaterThan(10));
  }, expansions: {Expansion.atlasOfDiscovery});

  testScreen('earning level cap picks is announced', (t) async {
    final messages = <String>[];
    final store = Store<GlobalState>(
      initialState: GlobalState.empty(t.registries, gameMode: ancientRelics(t)),
      wrapReduce: AnnounceLevelCapPicks(onMessage: messages.add),
    )..dispatch(_CompleteChickenCoop());
    expect(messages, [AnnounceLevelCapPicks.message]);

    // Spending a pick is not news.
    final (:increase, :choice) = store.state.nextLevelCapChoice!;
    store.dispatch(
      ChooseLevelCapIncreaseAction(
        increaseId: increase.id,
        skill: choice.options.first,
      ),
    );
    expect(messages, hasLength(1));
  }, expansions: {Expansion.atlasOfDiscovery});

  Future<void> scrollSidebarToEnd(UiTester t) => t.tester.scrollUntilVisible(
    find.text('Debug'),
    300,
    scrollable: find
        .descendant(
          of: find.byType(NavigationContent),
          matching: find.byType(Scrollable),
        )
        .first,
  );

  testScreen(
    'the sidebar links to the relics with a pick waiting',
    (t) async {
      await t.pumpRoute('/bank', afterChickenCoop(t));
      await scrollSidebarToEnd(t);
      expect(find.text('Ancient Relics'), findsOneWidget);
      expect(find.text('Pick a cap'), findsOneWidget);
    },
    size: UiTester.wide,
    expansions: {Expansion.atlasOfDiscovery},
  );

  testScreen(
    'the sidebar has no relics outside the mode',
    (t) async {
      await t.pumpRoute('/bank', GlobalState.test(t.registries));
      await scrollSidebarToEnd(t);
      expect(find.text('Ancient Relics'), findsNothing);
    },
    size: UiTester.wide,
    expansions: {Expansion.atlasOfDiscovery},
  );
}

class _CompleteChickenCoop extends ReduxAction<GlobalState> {
  @override
  GlobalState reduce() =>
      (StateUpdateBuilder(state)..incrementSequenceCompletion(
            SequenceType.dungeon,
            const MelvorId('melvorD:Chicken_Coop'),
          ))
          .state;
}
