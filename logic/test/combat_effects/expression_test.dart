import 'package:logic/src/data/combat_effects/expression.dart';
import 'package:test/test.dart';

/// Scope with fixed reference values, keyed by a readable description.
class _MapScope implements EffectScope {
  _MapScope(this.values);

  final Map<String, num> values;

  @override
  num read(EffectRef ref) {
    final key = switch (ref) {
      ParameterRef(:final name) => 'p.$name',
      StatGroupRef(:final name) => 'statGroup.$name',
      ApplicatorParameterRef(:final name) => 'applicatorParam.$name',
      DamageGroupRef(:final name) => 'd.$name',
      IgnoreChanceRef() => 'ignoreChance',
      NumberMultiplierRef() => 'hpMultiplier',
      CharacterRef(:final character, :final property, :final key) =>
        '${character.name}.${property.name}${key == null ? '' : '.$key'}',
    };
    return values[key] ?? (throw StateError('No value for $key'));
  }

  @override
  double nextDouble() => 0.5;
}

num _eval(String source, [Map<String, num> values = const {}]) =>
    EffectExpression.parse(source).evaluate(_MapScope(values));

void main() {
  group('EffectExpression', () {
    test('arithmetic follows precedence', () {
      expect(_eval('1 + 2 * 3'), 7);
      expect(_eval('(1 + 2) * 3'), 9);
      expect(_eval('10 - 4 - 3'), 3);
      expect(_eval('7 % 3'), 1);
      expect(_eval('-2 * 3'), -6);
      expect(_eval('3 / 2'), 1.5);
    });

    test('comparisons, logic and ternaries yield 1 or 0', () {
      expect(_eval('2 == 2'), 1);
      expect(_eval('2 != 2'), 0);
      expect(_eval('1 < 2 && 2 <= 2'), 1);
      expect(_eval('1 > 2 || 3 >= 4'), 0);
      expect(_eval('0 && 1'), 0);
      expect(_eval('1 || 0'), 1);
      expect(_eval('!0'), 1);
      expect(_eval('1 ? 5 : 6'), 5);
      expect(_eval('0 ? 5 : 6'), 6);
      expect(_eval('true + false'), 1);
    });

    test('built-ins', () {
      expect(_eval('floor(2.7)'), 2);
      expect(_eval('ceil(2.1)'), 3);
      expect(_eval('round(2.5)'), 3);
      expect(_eval('abs(-3)'), 3);
      expect(_eval('min(4, 9)'), 4);
      expect(_eval('max(4, 9)'), 9);
      expect(_eval('clamp(12, 0, 10)'), 10);
      expect(_eval('rand()'), 0.5);
      expect(_eval('roll(60)'), 1);
      expect(_eval('roll(40)'), 0);
      expect(_eval('hpMultiplier', {'hpMultiplier': 100}), 100);
    });

    test('resolves the references effect data uses', () {
      // BleedDOT template.
      expect(
        _eval('max(floor(d.total / p.procs), 1)', {
          'd.total': 95,
          'p.procs': 10,
        }),
        9,
      );
      // StackingModifiers template.
      expect(
        _eval(
          'min(statGroup.stacks + applicatorParam.stacksToAdd, p.maxStacks)',
          {
            'statGroup.stacks': 4,
            'applicatorParam.stacksToAdd': 3,
            'p.maxStacks': 5,
          },
        ),
        5,
      );
      // StunLike template.
      expect(
        _eval(
          'floor((s.modifier.healWhenStunned * s.stats.maxHitpoints) / 100)',
          {'self.modifier.healWhenStunned': 10, 'self.stat.maxHitpoints': 990},
        ),
        99,
      );
      // BigOlRon effect.
      expect(
        _eval(
          'min(floor(t.levels.Hitpoints / 200), p.maxStacks) * '
          '(t.isBoss ? 2 : 1)',
          {
            'target.level.Hitpoints': 1000,
            'p.maxStacks': 5,
            'target.isBoss': 1,
          },
        ),
        10,
      );
      expect(
        _eval('sc.modifier.onHitSlowMagnitude + ignoreChance', {
          'source.modifier.onHitSlowMagnitude': 6,
          'ignoreChance': 1,
        }),
        7,
      );
      expect(
        _eval('param.turns - 1 + self.hitpoints + target.stats.evasion.melee', {
          'p.turns': 3,
          'self.hitpoints': 10,
          'target.stat.evasion.melee': 100,
        }),
        112,
      );
      expect(
        _eval(
          'sourceCharacter.equipStats.attackSpeed + '
          's.abyssalLevels.Attack + s.modifier.melvorD.damageDealt',
          {
            'source.equipStat.attackSpeed': 1,
            'self.abyssalLevel.Attack': 2,
            'self.modifier.damageDealt': 3,
          },
        ),
        6,
      );
    });

    test('lists the references it reads', () {
      final expression = EffectExpression.parse(
        'p.a ? statGroup.b : min(d.c, applicatorParam.e)',
      );
      expect(expression.references.map((r) => r.runtimeType), [
        ParameterRef,
        StatGroupRef,
        DamageGroupRef,
        ApplicatorParameterRef,
      ]);
      expect(EffectExpression.parse('-!p.a').references, hasLength(1));
    });

    test('fromJson accepts numbers and booleans', () {
      expect(EffectExpression.fromJson(3).evaluate(_MapScope({})), 3);
      expect(EffectExpression.fromJson(true).evaluate(_MapScope({})), 1);
      expect(() => EffectExpression.fromJson(const []), throwsFormatException);
    });

    test('rejects malformed or unknown expressions', () {
      for (final source in [
        '1 +',
        '(1',
        'p',
        'p.a.b',
        'nope.x',
        'unknown(1)',
        'min(1)',
        's.bogus',
        's.modifier',
        '1 # 2',
        '1 2',
        ')',
        '1.2.3',
      ]) {
        expect(
          () => EffectExpression.parse(source),
          throwsFormatException,
          reason: source,
        );
      }
    });

    test('a comparison operator parses from a condition', () {
      expect(
        BinaryOperator.comparisonFromJson('<='),
        BinaryOperator.lessOrEqual,
      );
      expect(
        () => BinaryOperator.comparisonFromJson('+'),
        throwsFormatException,
      );
    });
  });
}
