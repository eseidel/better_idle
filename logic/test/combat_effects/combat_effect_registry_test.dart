import 'package:logic/logic.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_effects/expression.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

CombatEffectRegistry get _effects => testRegistries.combatEffects;

CombatEffect _effect(String id) => _effects.effect(MelvorId(id));

Map<String, dynamic> _file(String namespace, Map<String, dynamic> data) => {
  'namespace': namespace,
  'data': data,
};

void main() {
  setUpAll(loadTestRegistries);

  group('base game data', () {
    test('loads every effect, group, table and passive', () {
      // melvorDemo + melvorFull.
      expect(_effects.effects, hasLength(98));
      expect(_effects.groups, hasLength(26));
      expect(_effects.tables, hasLength(4));
      expect(_effects.passives, hasLength(80));
    });

    test('Burn merges the DOT, Proccing and Intervaled templates', () {
      final burn = _effect('melvorD:Burn');
      expect(burn.name, 'Burn');
      expect(burn.target, EffectTarget.target);
      expect(burn.parameters, {
        'damagePerProc': 0,
        'procs': 10,
        'interval': 250,
      });
      expect(burn.timers, ['proc']);
      expect(
        burn.effectGroups,
        containsAll([
          const MelvorId('melvorD:DamageOverTime'),
          const MelvorId('melvorD:BurnDOT'),
        ]),
      );
      expect(burn.exclusiveGroups, {const MelvorId('melvorD:BurnDOT')});
      final damage = burn.damageGroups['total']!;
      expect(damage.dotType, 'Burn');
      expect(damage.applyResistance, isTrue);
      expect(damage.damageCap, 1000);
      expect(damage.damage.single.maxRoll, DamageRollType.currentHP);
      expect(damage.damage.single.character, DamageRollCharacter.target);
      expect(
        burn.behaviors.whereType<DamageCharacter>().single.damageType,
        'Burn',
      );
      expect(
        burn.behaviors.whereType<StartTimer>().single.triggers.map(
          (t) => t.event,
        ),
        [EffectEvent.effectApplied, EffectEvent.timerFired],
      );
    });

    test('Stun merges StunLike and SelfTurnCounting', () {
      final stun = _effect('melvorD:Stun');
      expect(stun.parameters, {'turns': 1});
      final debuff = stun.statGroups['debuff']!;
      final names = debuff.modifiers.modifiers.map((m) => m.name);
      expect(names, containsAll(['cantAttack', 'cantEvade', 'damageTaken']));
      expect(stun.behaviors.whereType<InterruptTurn>(), hasLength(1));
      expect(
        stun.exclusiveGroups,
        containsAll([
          EffectGroupIds.stunLike,
          const MelvorId('melvorD:StunImmune'),
        ]),
      );
      // Stun applies stun immunity when it lands.
      final immunity = stun.behaviors
          .whereType<ProcessApplicator>()
          .map((b) => b.applicator.selection)
          .whereType<SingleEffect>()
          .map((s) => s.effectId);
      expect(immunity, contains(const MelvorId('melvorD:StunImmunity')));
    });

    test('an effect with custom behaviors keeps its template behaviors', () {
      final frostburn = _effect('melvorD:Frostburn');
      expect(frostburn.target, EffectTarget.target);
      expect(frostburn.behaviors.whereType<DamageCharacter>(), hasLength(1));
      expect(frostburn.behaviors.whereType<RemoveEffect>(), isNotEmpty);
      expect(frostburn.turnText, isNotNull);
    });

    test('behaviors are ordered by priority, highest first', () {
      final healing = _effect('melvorD:EndOfTurnCurrentHealing');
      final priorities = healing.behaviors.map((b) => b.priority).toList();
      final sorted = [...priorities]..sort((a, b) => b.compareTo(a));
      expect(priorities, sorted);
      expect(priorities.last, -1);
    });

    test('tables and passives resolve', () {
      final table = _effects.table(const MelvorId('melvorF:ElementalEffect'));
      expect(table.rows, hasLength(3));
      expect(table.totalWeight, 3);

      final passive = _effects.passive(const MelvorId('melvorF:BurningII'));
      final applicator = passive.applicators.single;
      expect(applicator.appliesWhen, ApplicatorTrigger.hitWithAttack);
      expect(applicator.chance, 100);
      expect(
        (applicator.selection as SingleEffect).effectId,
        const MelvorId('melvorD:Burn'),
      );

      final elementalist = _effects.passive(
        const MelvorId('melvorF:ElementalistI'),
      );
      expect(elementalist.applicators.single.selection, isA<EffectTableRoll>());
      expect(elementalist.applicators.single.condition, isNotNull);
    });

    test('every applicator names a known effect or table', () {
      final applicators = [
        for (final passive in _effects.passives) ...passive.applicators,
        for (final effect in _effects.effects) ...[
          for (final group in effect.statGroups.values) ...group.applicators,
          for (final behavior
              in effect.behaviors.whereType<ProcessApplicator>())
            behavior.applicator,
        ],
      ];
      for (final applicator in applicators) {
        switch (applicator.selection) {
          case SingleEffect(:final effectId):
            expect(() => _effects.effect(effectId), returnsNormally);
          case EffectTableRoll(:final tableId):
            expect(() => _effects.table(tableId), returnsNormally);
        }
      }
      for (final table in _effects.tables) {
        for (final row in table.rows) {
          expect(() => _effects.effect(row.effect.effectId), returnsNormally);
        }
      }
    });

    test('lookups of unknown ids throw', () {
      const missing = MelvorId('melvorD:Missing');
      expect(() => _effects.effect(missing), throwsArgumentError);
      expect(() => _effects.table(missing), throwsArgumentError);
      expect(() => _effects.passive(missing), throwsArgumentError);
      expect(_effects.group(missing), isNull);
      expect(_effects.group(EffectGroupIds.sleep)?.adjective, 'Sleeping');
    });
  });

  test('every expansion effect parses', () async {
    final registries = await loadCachedRegistries(
      expansions: Expansion.values.toSet(),
    );
    final effects = registries.combatEffects;
    // ~390 effects across the base game and all three expansions.
    expect(effects.effects.length, greaterThan(380));
    expect(
      effects.effects
          .expand((e) => e.behaviors)
          .whereType<UnsupportedBehavior>()
          .map((b) => b.type)
          .toSet(),
      {'UpdatePrayerModifiers', 'ApplyCorruption'},
    );
  });

  group('parseCombatEffects', () {
    Map<String, dynamic> template(
      String id,
      Map<String, dynamic> data, [
      List<String> bases = const [],
    ]) => {'id': id, 'baseTemplates': bases, 'baseEffectData': data};

    test('later data overrides parameters and stat groups by name', () {
      final registry = parseCombatEffects([
        _file('test', {
          'combatEffectTemplates': [
            template('Base', {
              'target': 'Target',
              'parameters': [
                {'name': 'turns', 'initialValue': 1},
                {'name': 'other', 'initialValue': 5},
              ],
              'statGroups': [
                {
                  'name': 'stacks',
                  'modifiers': {'evasion': 1},
                },
              ],
              'damageGroups': [
                {
                  'name': 'total',
                  'damage': <dynamic>[],
                  'applyResistance': true,
                },
              ],
              'timers': [
                {'name': 'proc'},
              ],
              'behaviours': [
                {
                  'type': 'RemoveEffect',
                  'triggersOn': [
                    {'type': 'EndOfFight'},
                  ],
                },
              ],
              'effectGroups': ['test:A'],
            }),
            template(
              'Child',
              {
                'timers': [
                  {'name': 'proc'},
                ],
                'effectGroups': ['test:B'],
              },
              ['test:Base'],
            ),
          ],
          'combatEffects': [
            {
              'id': 'Thing',
              'templateID': 'test:Child',
              'name': 'Thing',
              'parameters': [
                {'name': 'turns', 'initialValue': 3},
              ],
              'statGroups': [
                {
                  'name': 'stacks',
                  'combatEffects': [
                    {'effectID': 'test:Thing', 'appliesWhen': 'PostAttack'},
                  ],
                },
              ],
              'damageGroups': [
                {'name': 'total', 'damage': <dynamic>[]},
              ],
              'behaviours': [
                {
                  'type': 'ModifyParameter',
                  'paramName': 'turns',
                  'newValue': 'p.turns - 1',
                  'priority': 2,
                  'triggersOn': [
                    {
                      'type': 'EndOfTurn',
                      'target': 'Target',
                      'condition': {
                        'operator': '>',
                        'lhValue': 'p.turns',
                        'rhValue': 0,
                      },
                    },
                  ],
                },
              ],
            },
          ],
        }),
      ]);
      final effect = registry.effect(const MelvorId('test:Thing'));
      expect(effect.target, EffectTarget.target);
      expect(effect.parameters, {'turns': 3, 'other': 5});
      expect(effect.timers, ['proc']);
      expect(effect.effectGroups, {
        const MelvorId('test:A'),
        const MelvorId('test:B'),
      });
      // The child's stat group replaced the modifiers with applicators.
      final stacks = effect.statGroups['stacks']!;
      expect(stacks.modifiers.modifiers, isEmpty);
      expect(
        stacks.applicators.single.appliesWhen,
        ApplicatorTrigger.postAttack,
      );
      expect(effect.damageGroups['total']!.applyResistance, isFalse);
      // The effect's own higher-priority behavior runs first.
      expect(effect.behaviors.first, isA<ModifyParameter>());
      final trigger = effect.behaviors.first.triggers.single;
      expect(trigger.event, EffectEvent.targetEndOfTurn);
      expect(trigger.condition!.operator, BinaryOperator.greater);
    });

    test('an expression naming an unknown parameter fails at load', () {
      expect(
        () => parseCombatEffects([
          _file('test', {
            'combatEffects': [
              {
                'id': 'Bad',
                'target': 'Self',
                'behaviours': [
                  {
                    'type': 'HealCharacter',
                    'value': 'p.missing',
                    'triggersOn': [
                      {'type': 'EffectApplied'},
                    ],
                  },
                ],
              },
            ],
          }),
        ]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('test:Bad'),
          ),
        ),
      );
    });

    test('unknown names are rejected', () {
      Map<String, dynamic> effect(Map<String, dynamic> behavior) => {
        'id': 'Bad',
        'target': 'Self',
        'parameters': [
          {'name': 'turns', 'initialValue': 1},
        ],
        'behaviours': [behavior],
      };
      final applied = [
        {'type': 'EffectApplied'},
      ];
      for (final behavior in [
        {'type': 'ModifyParameter', 'paramName': 'x', 'newValue': 1},
        {'type': 'ModifyStats', 'statGroupName': 'x', 'newValue': 1},
        {'type': 'StartTimer', 'timerName': 'x', 'value': 1},
        {'type': 'HealCharacter', 'value': 'statGroup.x'},
        {'type': 'HealCharacter', 'value': 'd.x'},
        {'type': 'Explode'},
      ]) {
        expect(
          () => parseCombatEffects([
            _file('test', {
              'combatEffects': [
                effect({...behavior, 'triggersOn': applied}),
              ],
            }),
          ]),
          throwsFormatException,
          reason: '$behavior',
        );
      }
      expect(
        () => parseCombatEffects([
          _file('test', {
            'combatEffects': [
              {'id': 'Bad', 'templateID': 'test:Missing', 'target': 'Self'},
            ],
          }),
        ]),
        throwsFormatException,
      );
    });
  });

  test('enum parsers reject unknown values', () {
    expect(() => EffectTarget.fromJson('Both'), throwsFormatException);
    expect(() => DamageRollType.fromJson('Huge'), throwsFormatException);
    expect(() => DamageRollCharacter.fromJson('Pet'), throwsFormatException);
    expect(() => ApplicatorTrigger.fromJson('Never'), throwsFormatException);
    expect(
      () => EffectTrigger.fromJson(const {'type': 'Never'}, namespace: 'x'),
      throwsFormatException,
    );
  });
}
