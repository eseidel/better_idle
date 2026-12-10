import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/welcome_back_dialog.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('the dialog says why and when the action stopped', (t) async {
    final oak = t.registries.allActions.firstWhere((a) => a.name == 'Oak Tree');
    final welcome = WelcomeBackState();
    addTearDown(welcome.dispose);
    welcome.result.value = TimeAway.test(
      t.registries,
      endTime: DateTime.fromMillisecondsSinceEpoch(
        0,
      ).add(const Duration(hours: 8)),
      activeAction: oak,
      stopReason: ActionStopReason.inventoryFull,
      stoppedAfter: const Duration(hours: 3),
    );
    await t.pump(WelcomeBackDialog(state: welcome), t.state());

    expect(find.text('Stopped after 3 hours: your bank is full.'), findsOne);
  });

  testScreen('an action still running shows no stop line', (t) async {
    final welcome = WelcomeBackState();
    addTearDown(welcome.dispose);
    welcome.result.value = TimeAway.test(
      t.registries,
      endTime: DateTime.fromMillisecondsSinceEpoch(
        0,
      ).add(const Duration(hours: 8)),
    );
    await t.pump(WelcomeBackDialog(state: welcome), t.state());

    expect(find.textContaining('Stopped'), findsNothing);
  });

  testScreen('every stop reason but running has a line', (t) async {
    final oak = t.registries.allActions.firstWhere((a) => a.name == 'Oak Tree');
    TimeAway stopped(ActionStopReason reason) =>
        TimeAway.test(t.registries, activeAction: oak, stopReason: reason);

    expect(
      stopReasonText(stopped(ActionStopReason.outOfInputs)),
      'Stopped: ran out of materials for Oak Tree.',
    );
    expect(
      stopReasonText(stopped(ActionStopReason.sequenceComplete)),
      'Stopped: cleared Oak Tree.',
    );
    for (final reason in ActionStopReason.values) {
      final text = stopReasonText(stopped(reason));
      if (reason == ActionStopReason.stillRunning) {
        expect(text, isNull);
      } else {
        expect(text, startsWith('Stopped: '), reason: reason.name);
      }
    }
  });
}
