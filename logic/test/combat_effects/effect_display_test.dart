import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

ActiveEffect _active(
  String id, {
  Map<String, num> parameters = const {},
  Map<String, num> statGroups = const {},
}) => ActiveEffect(
  effectId: MelvorId(id),
  source: CombatSide.player,
  parameters: parameters,
  statGroups: statGroups,
);

void main() {
  setUpAll(loadTestRegistries);

  List<EffectDisplay> displays(List<ActiveEffect> effects) =>
      EffectDisplay.of(CombatantEffects(effects), testRegistries.combatEffects);

  test("counts come from the effect's turnText", () {
    final shown = displays([
      // p.turns + p.applyTurns
      _active(
        'melvorF:RandomEvasion',
        parameters: {'turns': 2, 'applyTurns': 3},
      ),
      // p.turns
      _active('melvorD:Stun', parameters: {'turns': 1}),
      // statGroup.stacks
      _active('melvorD:DecreasedEvasionStacking', statGroups: {'stacks': 3}),
      // p.procs
      _active('melvorD:Burn', parameters: {'procs': 7}),
    ]);
    expect(shown.map((d) => d.count), [5, 1, 3, 7]);
    expect(shown[1].effect.name, 'Stunned');
  });

  test('an effect without turnText shows no count', () {
    expect(displays([_active('melvorF:ImpairingShot0')]).single.count, isNull);
  });

  test('effects without an icon are left out', () {
    expect(displays([_active('melvorF:DisableDamageForAttack')]), isEmpty);
  });

  group('describePassive', () {
    List<String> describe(String id) => describePassive(
      testRegistries.combatEffects.passive(MelvorId(id)),
      modifierMetadata: testRegistries.modifierMetadata,
      effects: testRegistries.combatEffects,
      numberMultiplier: 10,
    );

    test("uses the passive's own description when it has one", () {
      expect(describe('melvorF:EventPassive12'), [
        'Slayer Area Effects are +5% Stronger',
      ]);
    });

    test('otherwise lists its modifiers, then what it applies', () {
      final poison = testRegistries.combatEffects
          .effect(const MelvorId('melvorD:Poison'))
          .name;
      final lines = describe('melvorF:EventPassive10');
      expect(lines, hasLength(2));
      expect(lines.first, contains('10%'));
      expect(lines.last, '50% chance to apply $poison');
    });
  });
}
