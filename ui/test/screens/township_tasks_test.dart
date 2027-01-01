import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/township.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/style.dart';

import '../helpers/ui_harness.dart';

const _logsTaskId = MelvorId('melvorF:CasualTask0');
const _golbinTaskId = MelvorId('melvorF:CasualTask121');

/// Tall enough that the main task sort header is built.
const _tall = Size(800, 2000);

void main() {
  GlobalState townState(UiTester t, {int gp = 1000}) => GlobalState.test(
    t.registries,
    currencies: {Currency.gp: gp},
    township: TownshipState(
      registry: t.registries.township,
      worshipId: t.registries.township.deities.first.id,
      activeCasualTasks: const [_logsTaskId, _golbinTaskId],
      casualTaskTicksRemaining: ticksPerHour * 2,
    ),
  );

  Future<void> pumpTasksTab(UiTester t, GlobalState state) async {
    await t.pumpRoute('/township', state);
    await t.tap(find.text('Tasks'));
  }

  testScreen('shows assigned casual tasks and when the next arrives', (
    t,
  ) async {
    await pumpTasksTab(t, townState(t));
    expect(find.text('Casual Tasks (2 / 5)'), findsOneWidget);
    expect(find.text('Next task in 2h'), findsOneWidget);
    expect(find.text('Casual Task'), findsNWidgets(2));
    expect(find.text('Skip'), findsNWidgets(2));
    // Each Skip says what it costs.
    expect(
      find.descendant(
        of: find.widgetWithText(OutlinedButton, 'Skip').first,
        matching: find.text('83'),
      ),
      findsOneWidget,
    );
  }, size: _tall);

  testScreen('skipping a casual task asks first, then removes it', (t) async {
    await pumpTasksTab(t, townState(t));
    // Tapped where it is: scrolling to it would push the header off screen.
    await t.tester.tap(find.text('Skip').first);
    await t.settle();
    expect(find.text('Skip this task?'), findsOneWidget);

    await t.tap(find.widgetWithText(TextButton, 'Skip'));
    expect(t.store.state.township.activeCasualTasks, [_golbinTaskId]);
    expect(t.store.state.gp, 1000 - 83);
    expect(find.text('Casual Tasks (1 / 5)'), findsOneWidget);
  }, size: _tall);

  testScreen('cannot skip without enough GP', (t) async {
    await pumpTasksTab(t, townState(t, gp: 0));
    final skip = t.tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Skip').first,
    );
    expect(skip.onPressed, isNull);
  }, size: _tall);

  testScreen('a claimable casual task sorts first, outlined, without Skip', (
    t,
  ) async {
    // The logs task is assigned second; banking its logs makes it claimable.
    final base = townState(t);
    final logs = t.registries.items.byId(const MelvorId('melvorD:Normal_Logs'));
    final state = base.copyWith(
      township: base.township.copyWith(
        activeCasualTasks: const [_golbinTaskId, _logsTaskId],
      ),
      inventory: base.inventory.adding(ItemStack(logs, count: 100)),
    );
    await pumpTasksTab(t, state);

    final firstCard = find.ancestor(
      of: find.text('Casual Task').first,
      matching: find.byType(Card),
    );
    expect(
      find.descendant(
        of: firstCard,
        matching: find.textContaining('Normal Logs', findRichText: true),
      ),
      findsOneWidget,
    );
    final shape = t.tester.widget<Card>(firstCard).shape;
    expect((shape! as RoundedRectangleBorder).side.color, Style.successColor);
    // Only the task not yet done can be skipped.
    expect(find.text('Skip'), findsOneWidget);
  }, size: _tall);

  testScreen('remembers the task sort after leaving the page', (t) async {
    await pumpTasksTab(t, townState(t));
    await t.tap(find.text('Difficulty'));
    await t.tap(find.text('Completion').last);
    expect(find.text('Completion'), findsOneWidget);

    await t.goTo('/bank');
    await t.goTo('/township');
    await t.tap(find.text('Tasks'));
    expect(find.text('Completion'), findsOneWidget);
    expect(find.text('Difficulty'), findsNothing);
  }, size: _tall);

  testScreen(
    'an Atlas of Discovery task shows its points of interest',
    (t) async {
      const melvorMap = MelvorId('melvorAoD:Melvor');
      final registries = t.registries;
      final points = registries.cartography
          .worldMapById(melvorMap)!
          .pointsOfInterest;
      uiPreferences.setEnum(
        TaskSortMode.preferenceKey,
        TaskSortMode.completion,
      );
      await pumpTasksTab(
        t,
        GlobalState.test(
          registries,
          township: TownshipState(
            registry: registries.township,
            worshipId: registries.township.deities.first.id,
          ),
          cartography: CartographyState(
            maps: {
              melvorMap: WorldMapState(
                discoveredPoints: {for (final poi in points.take(20)) poi.id},
              ),
            },
          ),
        ),
      );
      // The finished 20-discovery goal sorts to the top of main tasks.
      expect(
        find.textContaining('Discover 20 / 20 ', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('points of interest in Melvor', findRichText: true),
        findsWidgets,
      );
    },
    size: _tall,
    expansions: {Expansion.atlasOfDiscovery},
  );
}
