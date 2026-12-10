import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor: rockTicking.js shows MENU_TEXT_DRAGON_ORE_REQ until total
  // Mining mastery reaches Dragonite's totalMasteryRequired (270).
  testScreen('Dragonite stays locked at level 99 until 270 total mastery', (
    t,
  ) async {
    final state = t.state(
      skillStates: {
        Skill.mining: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
    );
    await t.pumpRoute('/mining', state);
    expect(find.text('Total Mastery 270'), findsOneWidget);
  });
}
