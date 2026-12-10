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
      source: source,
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
  });
}
