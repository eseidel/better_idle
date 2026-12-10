import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  const coalOreId = MelvorId('melvorD:Coal_Ore');
  const ironOreId = MelvorId('melvorD:Iron_Ore');
  const ironBarId = MelvorId('melvorD:Iron_Bar');

  group('Recipe', () {
    test('none has no inputs, outputs or alternatives', () {
      expect(Recipe.none.isEmpty, isTrue);
      expect(Recipe.none.hasAlternatives, isFalse);
      expect(Recipe.none.inputsFor(const NoSelectedRecipe()), isEmpty);
    });

    test('a recipe with only outputs is not empty', () {
      final recipe = Recipe(outputs: {ironBarId: 1});
      expect(recipe.isEmpty, isFalse);
      expect(recipe.hasAlternatives, isFalse);
    });

    test('an empty alternatives list is no alternatives', () {
      final recipe = Recipe(inputs: {coalOreId: 1}, alternatives: const []);
      expect(recipe.hasAlternatives, isFalse);
    });
  });

  group('Recipe.inputsFor', () {
    final recipe = Recipe(
      inputs: {ironOreId: 1},
      outputs: {ironBarId: 1},
      alternatives: [
        AlternativeRecipe(inputs: {coalOreId: 1}, quantityMultiplier: 1),
        AlternativeRecipe(inputs: {coalOreId: 2}, quantityMultiplier: 2),
      ],
    );

    test('returns base inputs for NoSelectedRecipe', () {
      expect(recipe.inputsFor(const NoSelectedRecipe()), {ironOreId: 1});
    });

    test('returns the selected alternative, clamped to range', () {
      expect(recipe.inputsFor(const SelectedRecipe(index: 1)), {coalOreId: 2});
      expect(recipe.inputsFor(const SelectedRecipe(index: 9)), {coalOreId: 2});
      expect(recipe.inputsFor(const SelectedRecipe(index: -1)), {coalOreId: 1});
    });
  });

  group('PotionRecipe', () {
    const tiers = [
      MelvorId('melvorF:Potion_I'),
      MelvorId('melvorF:Potion_II'),
      MelvorId('melvorF:Potion_III'),
      MelvorId('melvorF:Potion_IV'),
    ];
    final recipe = PotionRecipe(inputs: {coalOreId: 1}, potionIds: tiers);

    test('base outputs are one tier I potion', () {
      expect(recipe.outputs, {tiers.first: 1});
    });

    test('outputsFor picks the tier from mastery level', () {
      for (final (level, tier) in [(1, 0), (20, 1), (50, 2), (90, 3)]) {
        expect(
          recipe.outputsFor(const NoSelectedRecipe(), masteryLevel: level),
          {tiers[tier]: 1},
          reason: 'mastery $level',
        );
      }
    });
  });

  group('Recipe.outputsFor', () {
    test('returns base outputs for NoSelectedRecipe', () {
      final recipe = Recipe(
        outputs: {ironBarId: 1},
        alternatives: [
          AlternativeRecipe(
            inputs: {coalOreId: 1, ironOreId: 1},
            quantityMultiplier: 1,
          ),
          AlternativeRecipe(
            inputs: {coalOreId: 2, ironOreId: 2},
            quantityMultiplier: 2,
          ),
        ],
      );

      final outputs = recipe.outputsFor(
        masteryLevel: 1,
        const NoSelectedRecipe(),
      );

      expect(outputs, {ironBarId: 1});
    });

    test('applies quantityMultiplier from selected recipe', () {
      final recipe = Recipe(
        outputs: {ironBarId: 1},
        alternatives: [
          AlternativeRecipe(
            inputs: {coalOreId: 1, ironOreId: 1},
            quantityMultiplier: 1,
          ),
          AlternativeRecipe(
            inputs: {coalOreId: 2, ironOreId: 2},
            quantityMultiplier: 2,
          ),
          AlternativeRecipe(
            inputs: {coalOreId: 3, ironOreId: 3},
            quantityMultiplier: 3,
          ),
        ],
      );

      // Select recipe at index 0 (multiplier = 1)
      final outputs0 = recipe.outputsFor(
        masteryLevel: 1,
        const SelectedRecipe(index: 0),
      );
      expect(outputs0, {ironBarId: 1});

      // Select recipe at index 1 (multiplier = 2)
      final outputs1 = recipe.outputsFor(
        masteryLevel: 1,
        const SelectedRecipe(index: 1),
      );
      expect(outputs1, {ironBarId: 2});

      // Select recipe at index 2 (multiplier = 3)
      final outputs2 = recipe.outputsFor(
        masteryLevel: 1,
        const SelectedRecipe(index: 2),
      );
      expect(outputs2, {ironBarId: 3});
    });

    test('clamps out-of-bounds recipe index', () {
      final recipe = Recipe(
        outputs: {ironBarId: 1},
        alternatives: [
          AlternativeRecipe(inputs: {coalOreId: 1}, quantityMultiplier: 1),
          AlternativeRecipe(inputs: {coalOreId: 2}, quantityMultiplier: 5),
        ],
      );

      // Index -1 should clamp to 0 (multiplier = 1)
      final outputsNegative = recipe.outputsFor(
        masteryLevel: 1,
        const SelectedRecipe(index: -1),
      );
      expect(outputsNegative, {ironBarId: 1});

      // Index 10 should clamp to last index (1, multiplier = 5)
      final outputsOverflow = recipe.outputsFor(
        masteryLevel: 1,
        const SelectedRecipe(index: 10),
      );
      expect(outputsOverflow, {ironBarId: 5});
    });

    test('applies multiplier to multiple output items', () {
      const steelBarId = MelvorId('melvorD:Steel_Bar');

      final recipe = Recipe(
        outputs: {ironBarId: 2, steelBarId: 3},
        alternatives: [
          AlternativeRecipe(inputs: {coalOreId: 1}, quantityMultiplier: 1),
          AlternativeRecipe(inputs: {coalOreId: 4}, quantityMultiplier: 4),
        ],
      );

      // Select recipe with multiplier = 4
      final outputs = recipe.outputsFor(
        masteryLevel: 1,
        const SelectedRecipe(index: 1),
      );
      expect(outputs, {ironBarId: 8, steelBarId: 12});
    });
  });
}
