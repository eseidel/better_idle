import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/action_inputs_row.dart';
import 'package:ui/src/widgets/item_image.dart';

import '../helpers/ui_harness.dart';

/// Arrow Shafts take any log, so its row shows the picked log, not nothing.
void main() {
  testScreen('an action with alternatives shows the picked inputs', (t) async {
    final shafts = t.registries.fletching.actions.firstWhere(
      (a) => a.name == 'Arrow Shafts',
    );
    final alternatives = shafts.recipe.alternatives!;
    final picked = alternatives[1].inputs.keys.single;
    final state = GlobalState.test(
      t.registries,
      actionStates: {
        shafts.id: ActionState.empty.copyWith(selectedRecipeIndex: 1),
      },
    );
    await t.pump(ActionInputsRow(action: shafts), state);

    expect(find.text('No inputs'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is ItemImage && w.item.id == picked),
      findsOneWidget,
    );
    expect(find.text('+${alternatives.length - 1} more'), findsOneWidget);
  });
}
