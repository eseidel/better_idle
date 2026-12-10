import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

/// Fighting [monster] with [player] and [monsterEffects] active.
GlobalState _fighting(
  UiTester t,
  CombatAction monster, {
  List<ActiveEffect> player = const [],
  List<ActiveEffect> monsterEffects = const [],
}) => t.state(
  activeActivity: CombatActivity(
    context: MonsterCombatContext(monsterId: monster.id.localId),
    progress: CombatProgressState(
      monsterHp: monster.maxHp,
      playerAttackTicksRemaining: 24,
      monsterAttackTicksRemaining: 24,
      effects: CombatEffectsState(
        player: CombatantEffects(player),
        monster: CombatantEffects(monsterEffects),
      ),
    ),
    progressTicks: 0,
    totalTicks: 24,
  ),
);

void main() {
  testScreen("the combat screen shows each side's effects and the monster's "
      'passives', (t) async {
    final monster = t.registries.combat.monsters.firstWhere(
      (m) => m.passives.isNotEmpty,
    );
    await t.pumpRoute(
      '/combat',
      _fighting(
        t,
        monster,
        player: const [
          ActiveEffect(
            effectId: MelvorId('melvorD:Burn'),
            source: CombatSide.monster,
            parameters: {'procs': 7},
          ),
        ],
        monsterEffects: const [
          ActiveEffect(
            effectId: MelvorId('melvorD:Stun'),
            source: CombatSide.player,
            parameters: {'turns': 2},
          ),
        ],
      ),
    );

    expect(find.byTooltip('Burn', skipOffstage: false), findsOneWidget);
    expect(find.byTooltip('Stunned', skipOffstage: false), findsOneWidget);
    // The burn shows its procs left and the stun its turns.
    expect(
      find.descendant(
        of: find.byTooltip('Burn', skipOffstage: false),
        matching: find.text('7', skipOffstage: false),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byTooltip('Stunned', skipOffstage: false),
        matching: find.text('2', skipOffstage: false),
      ),
      findsOneWidget,
    );
    expect(
      find.text(monster.passives.first.name, skipOffstage: false),
      findsOneWidget,
    );
  });

  testScreen('no effects, no effect icons', (t) async {
    final monster = t.registries.combat.monsters.first;
    await t.pumpRoute('/combat', _fighting(t, monster));
    expect(find.byTooltip('Burn'), findsNothing);
  });
}
