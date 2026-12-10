import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/onboarding.dart';

import '../helpers/ui_harness.dart';

void main() {
  final woodcuttingTip = pageTipFor('/woodcutting')!;

  testScreen('a screen shows its tip until dismissed', tips: true, (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    expect(find.text(woodcuttingTip.text), findsOneWidget);

    await t.tap(find.text('Got it'));
    expect(find.text(woodcuttingTip.text), findsNothing);

    // Dismissed for good: leaving and coming back doesn't bring it back.
    await t.goTo('/fishing');
    expect(find.text(pageTipFor('/fishing')!.text), findsOneWidget);
    await t.goTo('/woodcutting');
    expect(find.text(woodcuttingTip.text), findsNothing);
  });

  testScreen('skipping all tips hides every tip and the path', tips: true, (
    t,
  ) async {
    await t.pumpRoute('/shop', t.state());
    expect(find.text(pageTipFor('/shop')!.text), findsOneWidget);

    await t.tap(find.text('Skip all tips'));
    expect(find.text(pageTipFor('/shop')!.text), findsNothing);

    await t.goTo('/bank');
    expect(find.text(pageTipFor('/bank')!.text), findsNothing);
    expect(find.text('Getting started'), findsNothing);
  });

  testScreen(
    'a tip is gone once the player has done what it teaches',
    tips: true,
    (t) async {
      await t.pumpRoute(
        '/woodcutting',
        t.state(
          skillStates: {
            Skill.woodcutting: const SkillState(xp: 10, masteryPoolXp: 0),
          },
        ),
      );
      expect(find.text(woodcuttingTip.text), findsNothing);
    },
  );

  testScreen('the path shows the next step and goes to it', tips: true, (
    t,
  ) async {
    await t.pumpRoute(
      '/bank',
      t.state(
        skillStates: {
          Skill.woodcutting: const SkillState(xp: 10, masteryPoolXp: 0),
        },
      ),
    );
    await t.tap(find.text('Got it')); // The bank's own tip.

    expect(find.text('Getting started'), findsOneWidget);
    expect(
      find.text('1 of ${gettingStartedSteps.length} done'),
      findsOneWidget,
    );
    expect(find.text('Burn some logs'), findsOneWidget);

    await t.tap(find.text('Go'));
    expect(find.text(pageTipFor('/firemaking')!.text), findsOneWidget);
  });

  testScreen('hiding the path is remembered', tips: true, (t) async {
    await t.pumpRoute('/bank', t.state());
    await t.tap(find.byTooltip('Hide getting started'));
    expect(find.text('Getting started'), findsNothing);

    await t.goTo('/shop');
    await t.goTo('/bank');
    expect(find.text('Getting started'), findsNothing);
  });

  testScreen('settings bring dismissed tips back', tips: true, (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    await t.tap(find.text('Skip all tips'));

    await t.goTo('/settings');
    await t.tap(find.text('Show tips'));
    await t.goTo('/woodcutting');
    expect(find.text(woodcuttingTip.text), findsOneWidget);
  });

  testScreen('a save that has done every step shows no path', tips: true, (
    t,
  ) async {
    const trained = SkillState(xp: 10, masteryPoolXp: 0);
    final dagger = t.registries.items.byName('Bronze Dagger');
    final state = GlobalState.test(
      t.registries,
      skillStates: {
        for (final skill in [
          Skill.woodcutting,
          Skill.firemaking,
          Skill.fishing,
          Skill.cooking,
          Skill.mining,
          Skill.smithing,
        ])
          skill: trained,
      },
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: dagger},
      ),
      statistics: const Statistics.empty().recordingMonsterKill(
        const MelvorId('melvorD:Plant'),
      ),
    );
    expect(nextGettingStartedStep(state), isNull);
    await t.pumpRoute('/bank', state);
    expect(find.text('Getting started'), findsNothing);
  });
}
