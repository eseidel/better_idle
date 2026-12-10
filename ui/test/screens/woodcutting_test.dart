import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/style.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('the tree being cut is outlined in green', (t) async {
    await t.pumpRoute('/woodcutting', t.state());

    Color? borderOf(String tree) {
      final box = t.tester.widget<Container>(
        find
            .ancestor(of: find.text(tree), matching: find.byType(Container))
            .first,
      );
      final border = (box.decoration as BoxDecoration?)?.border as Border?;
      return border?.top.color;
    }

    expect(borderOf('Normal Tree'), isNot(Style.successColor));
    await t.tap(find.text('Normal Tree'));
    expect(borderOf('Normal Tree'), Style.successColor);
  });
}
