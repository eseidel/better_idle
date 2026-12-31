import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_grid.dart';
import 'package:ui/src/widgets/spend_mastery_dialog.dart';

import '../helpers/ui_harness.dart';

/// Skill lists go by level, whichever expansion an action comes from: Atlas
/// of Discovery's Crystal (level 40) isn't after Dragonite (level 95).
void main() {
  testScreen('Mining lists its rocks by level', (t) async {
    await t.pumpRoute('/mining', t.state());
    final rocks = t.tester
        .widgetList<MiningActionCell>(find.byType(MiningActionCell))
        .map((cell) => cell.action);
    final levels = rocks.map((rock) => rock.unlockLevel).toList();
    expect(rocks.map((rock) => rock.name), contains('Crystal'));
    expect(levels, orderedEquals([...levels]..sort()));
  }, expansions: {Expansion.atlasOfDiscovery});

  testScreen(
    'Spend Mastery lists rocks by level too',
    (t) async {
      await t.pump(const SpendMasteryDialog(skill: Skill.mining), t.state());
      double top(String name) => t.tester.getTopLeft(find.text(name)).dy;
      expect(top('Iron'), greaterThan(top('Copper')));
      expect(find.text('Crystal'), findsOneWidget);
      expect(top('Crystal'), lessThan(top('Mithril')));
    },
    expansions: {Expansion.atlasOfDiscovery},
    size: UiTester.wide,
  );

  testScreen('the ore label is dark on its light background', (t) async {
    await t.pumpRoute('/mining', t.state());
    final label = t.tester.widget<Text>(find.text('Ore').first);
    expect(label.style!.color!.computeLuminance(), lessThan(0.1));
  });
}
