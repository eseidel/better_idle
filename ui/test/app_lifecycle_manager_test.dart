import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/main.dart';
import 'package:ui/src/logic/game_loop.dart';
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/welcome_back_dialog.dart';

import 'helpers/ui_harness.dart';

void main() {
  testScreen('a long absence at startup is caught up in chunks', (t) async {
    const away = Duration(days: 2);
    final start = DateTime.timestamp().subtract(away);
    final state = t
        .state()
        .startAction(
          t.registries.allActions.firstWhere(
            (a) => a.skill == Skill.woodcutting && a.name == 'Normal Tree',
          ),
          random: Random(0),
        )
        .copyWith(updatedAt: start);
    final store = createGameStore(initialState: state);
    final gameLoop = GameLoop(store);
    addTearDown(gameLoop.dispose);

    await t.pumpApp(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: AppLifecycleManager(
          store: store,
          gameLoop: gameLoop,
          child: const SizedBox.shrink(),
        ),
      ),
      store,
    );
    // The first frame's callback starts the catch-up and shows progress,
    // but has not done it all in one go.
    await t.tester.pump();
    expect(find.byType(WelcomeBackDialog), findsOneWidget);
    expect(gameLoop.isSuspended, isTrue);
    expect(store.state.updatedAt, start);
    final progress = t.tester
        .widget<WelcomeBackDialog>(find.byType(WelcomeBackDialog))
        .state
        .progress;
    expect(progress.value, lessThan(1));
    final reported = <double>[];
    progress.addListener(() => reported.add(progress.value));

    await t.tester.pump(const Duration(milliseconds: 16));
    // It yielded between many chunks, reporting progress after each.
    expect(reported.where((p) => p > 0 && p < 1).length, greaterThan(10));
    expect(store.state.updatedAt.difference(start), greaterThanOrEqualTo(away));
    expect(store.state.timeAway, isNotNull);
    expect(gameLoop.isSuspended, isFalse);
  });
}
