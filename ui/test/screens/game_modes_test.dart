import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/screens/gravestone.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart';

import '../helpers/ui_harness.dart';

void main() {
  GameMode mode(UiTester t, String id) =>
      t.registries.gameModes.byId(MelvorId(id));

  testScreen('the new game sheet offers the selectable modes', (t) async {
    NewGameChoice? picked;
    await t.pump(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              picked = await showNewGameSheet(context, t.registries.gameModes);
            },
            child: const Text('New'),
          ),
        ),
      ),
      t.state(),
    );
    await t.tap(find.text('New'));
    expect(find.text('Standard Mode'), findsOneWidget);
    expect(find.text('Adventure Mode'), findsOneWidget);
    expect(find.text('CHAOS MODE'), findsNothing);
    expect(find.text('Start Standard'), findsOneWidget);

    await t.tap(find.text('Hardcore Mode'));
    expect(
      find.text('Permadeath: if you die, this character is gone for good.'),
      findsOneWidget,
    );
    await t.tap(find.text('Start Hardcore'));
    expect(picked!.mode, mode(t, 'melvorF:Hardcore'));
    expect(picked!.expansions, isEmpty);
  });

  testScreen('the new game sheet starts with the last expansions chosen', (
    t,
  ) async {
    NewGameChoice? picked;
    await t.pump(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              picked = await showNewGameSheet(
                context,
                t.registries.gameModes,
                expansions: {Expansion.throneOfTheHerald},
              );
            },
            child: const Text('New'),
          ),
        ),
      ),
      t.state(),
    );
    await t.tap(find.text('New'));
    expect(find.text('Expansions'), findsOneWidget);
    final toggle = find.widgetWithText(SwitchListTile, 'Throne of the Herald');
    expect(t.tester.widget<SwitchListTile>(toggle).value, isTrue);
    await t.tap(find.text('Start Standard'));
    expect(picked!.expansions, {Expansion.throneOfTheHerald});

    // Turning it off starts a base game.
    await t.tap(find.text('New'));
    await t.tap(toggle);
    expect(t.tester.widget<SwitchListTile>(toggle).value, isFalse);
    await t.tap(find.text('Start Standard'));
    expect(picked!.expansions, isEmpty);
  });

  testScreen('a fallen character sees the gravestone on every page', (t) async {
    await t.pumpRoute(
      '/bank',
      GlobalState.test(
        t.registries,
        gameMode: mode(t, 'melvorF:Hardcore'),
        gravestone: const Gravestone(killedBy: 'Black Dragon'),
      ),
    );
    expect(find.text('Your character has fallen'), findsOneWidget);
    expect(find.text('Slain by Black Dragon'), findsOneWidget);

    await t.goTo('/woodcutting');
    expect(find.byType(GravestonePage), findsOneWidget);

    await t.goTo('/statistics');
    expect(find.byType(GravestonePage), findsNothing);
  });

  testScreen('Hardcore combat warns about permadeath', (t) async {
    await t.pumpRoute(
      '/combat',
      GlobalState.test(t.registries, gameMode: mode(t, 'melvorF:Hardcore')),
    );
    expect(find.byType(PermadeathBanner), findsOneWidget);
    expect(
      find.text('Permadeath: if you die, this character is gone for good.'),
      findsOneWidget,
    );
  });

  testScreen('a locked skill page offers the unlock in one tap', (t) async {
    final adventure = mode(t, 'melvorF:Adventure');
    await t.pumpRoute(
      '/woodcutting',
      GlobalState.test(t.registries, gameMode: adventure, gp: 20000),
    );
    expect(find.text('Woodcutting is locked'), findsOneWidget);
    expect(find.text('Normal Tree'), findsNothing);

    await t.tap(find.text('Unlock Woodcutting'));
    expect(t.store.state.isSkillUnlocked(Skill.woodcutting), isTrue);
    expect(t.store.state.gp, 10000);
    expect(find.text('Normal Tree'), findsOneWidget);
  });

  testScreen('combat stays open in Adventure', (t) async {
    await t.pumpRoute(
      '/combat',
      GlobalState.test(t.registries, gameMode: mode(t, 'melvorF:Adventure')),
    );
    expect(find.text('Combat Area'), findsOneWidget);
  });

  testScreen('deleting a save needs an explicit acknowledgement', (t) async {
    bool? confirmed;
    await t.pump(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              confirmed = await confirmDeleteSave(context, slot: 0);
            },
            child: const Text('Delete it'),
          ),
        ),
      ),
      t.state(),
    );
    await t.tap(find.text('Delete it'));
    final delete = find.widgetWithText(TextButton, 'Delete');
    expect(t.tester.widget<TextButton>(delete).onPressed, isNull);

    await t.tap(find.text('I understand this cannot be undone'));
    expect(t.tester.widget<TextButton>(delete).onPressed, isNotNull);
    await t.tap(delete);
    expect(confirmed, isTrue);
  });
}
