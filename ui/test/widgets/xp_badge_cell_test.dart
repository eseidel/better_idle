import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/xp_badge_cell.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('a wide XP amount shrinks to fit rather than being cut off', (
    t,
  ) async {
    await t.pump(const Center(child: XpBadgeCell(xp: 1234567)), t.state());

    final text = find.text('1,234,567');
    expect(text, findsOneWidget);
    final paragraph = t.tester.renderObject<RenderParagraph>(text);
    expect(paragraph.didExceedMaxLines, isFalse);
    // Drawn, after scaling, no wider than the cell.
    expect(
      t.tester.getRect(text).width,
      lessThanOrEqualTo(TextBadgeCell.defaultInradius),
    );
  });
}
