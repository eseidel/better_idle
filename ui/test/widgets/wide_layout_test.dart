import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/production_action_display.dart';
import 'package:ui/src/widgets/wide_layout.dart';

import '../helpers/ui_harness.dart';

/// Lists and skill pages use the width of a desktop window.
void main() {
  GlobalState smith(UiTester t) => t.state(
    skillStates: {
      Skill.smithing: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
    },
  );

  Offset rowOf(UiTester t, String name) =>
      t.tester.getTopLeft(find.widgetWithText(ListTile, name).first);

  testWidgets('tiles fill rows left to right, one column when narrow', (
    tester,
  ) async {
    Future<void> pump(double width) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: TileColumns(
              children: [
                for (final name in ['a', 'b', 'c'])
                  SizedBox(height: 20, child: Text(name)),
              ],
            ),
          ),
        ),
      ),
    );
    Offset at(String name) => tester.getTopLeft(find.text(name));

    await pump(700);
    expect(at('a'), Offset.zero);
    expect(at('b'), const Offset(350, 0));
    expect(at('c'), const Offset(0, 20));

    await pump(400);
    expect(at('b'), const Offset(0, 20));
    expect(at('c'), const Offset(0, 40));
  });

  testScreen('the shop has columns on a desktop', (t) async {
    await t.pumpRoute('/shop', t.state());
    final first = t.tester.getTopLeft(find.text('Extra Bank Slot'));
    final second = t.tester.getTopLeft(find.text('Auto Eat - Tier I'));
    expect(second.dy, first.dy);
    expect(second.dx, greaterThan(first.dx));
  }, size: UiTester.wide);

  testScreen('a recipe shows beside its list on a desktop', (t) async {
    await t.pumpRoute('/smithing', smith(t));
    final detail = find.byType(ProductionActionDisplay);
    final top = t.tester.getTopLeft(detail);
    expect(top.dx, greaterThan(rowOf(t, 'Bronze Bar').dx));

    // It stays put as the list scrolls.
    await t.tester.drag(
      find.widgetWithText(ListTile, 'Bronze Bar').first,
      const Offset(0, -300),
    );
    await t.settle();
    expect(t.tester.getTopLeft(detail), top);
  }, size: UiTester.wide);

  testScreen('a recipe shows above its list on a phone', (t) async {
    await t.pumpRoute('/smithing', smith(t));
    final detail = t.tester.getBottomLeft(find.byType(ProductionActionDisplay));
    expect(detail.dy, lessThan(rowOf(t, 'Bronze Bar').dy));
  });
}
