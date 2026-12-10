import 'package:test/test.dart';

import '../../tool/modifier_audit.dart';

void main() {
  group('accessorsByModifier', () {
    test('finds getters and scoped accessors', () {
      const source = '''
  int get ablazeLifesteal => getModifier('ablazeLifesteal').toInt();
  double abyssalSkillXP({required MelvorId? skillId}) =>
      getModifier('abyssalSkillXP', skillId: skillId).toDouble();
  int get hPRegen =>
      getModifier('HPRegen').toInt();
''';
      expect(accessorsByModifier(source), {
        'ablazeLifesteal': 'ablazeLifesteal',
        'abyssalSkillXP': 'abyssalSkillXP',
        'HPRegen': 'hPRegen',
      });
    });
  });

  group('isModifierRead', () {
    bool read(String source) => isModifierRead(
      name: 'gemVeinChance',
      accessor: 'gemVeinChance',
      source: ReaderSource(source),
    );

    test('an accessor call reads it', () {
      expect(read('final c = modifiers.gemVeinChance / 100;'), isTrue);
    });

    test('a string literal reads it', () {
      expect(read("modifiers.actionModifier('gemVeinChance', ...)"), isTrue);
    });

    test('a longer name or a bare word does not', () {
      expect(read('modifiers.gemVeinChanceIncrease'), isFalse);
      expect(read('double gemVeinChance(ModifierAccessors m)'), isFalse);
    });

    test('an interpolated string that builds the name reads it', () {
      expect(read(r"modifier('${type}VeinChance')"), isTrue);
      expect(read(r"modifier('gem${kind}Chance')"), isTrue);
      expect(read(r"modifier('${a[0]}${a.substring(1)}VeinChance')"), isTrue);
      // A different ending, or too little literal text, does not.
      expect(read(r"modifier('${type}VeinChances')"), isFalse);
      expect(read(r"'$a$b'"), isFalse);
      expect(read(r"'${name}.json'"), isFalse);
    });

    test('a bare accessor inside an extension on the accessors reads it', () {
      expect(
        read('''
extension Gems on ModifierAccessors {
  int veins() {
    if (true) { return 1; }
    return gemVeinChance + 1;
  }
}
'''),
        isTrue,
      );
      // Outside such an extension it does not.
      expect(read('int veins() => gemVeinChance + 1;'), isFalse);
    });
  });

  group('modifiersInExpressions', () {
    test('finds the modifiers a combat effect expression reads', () {
      expect(
        modifiersInExpressions(
          'floor((s.modifier.healWhenStunned * s.stats.maxHitpoints) / 100)',
        ),
        ['healWhenStunned'],
      );
      expect(
        modifiersInExpressions('t.modifier.melvorD:decreaseEnemyEvasionOnStun'),
        ['decreaseEnemyEvasionOnStun'],
      );
      expect(modifiersInExpressions('s.stats.maxHitpoints'), isEmpty);
    });
  });

  group('modifierNameTemplates', () {
    test('a leading interpolation is a lowercase word, later ones capital', () {
      final [template] = modifierNameTemplates(r"modifier('${style}MaxHit')");
      expect(template.hasMatch('meleeMaxHit'), isTrue);
      expect(template.hasMatch('MeleeMaxHit'), isFalse);
      final [flat] = modifierNameTemplates(r"modifier('flat${Style}MaxHit')");
      expect(flat.hasMatch('flatMeleeMaxHit'), isTrue);
      expect(flat.hasMatch('flat2MaxHit'), isFalse);
    });
  });
}
