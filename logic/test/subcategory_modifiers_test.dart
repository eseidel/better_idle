// cspell:ignore Arrowtips
import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Set<MelvorId> subcategories(SkillAction action) =>
      testRegistries.subcategoriesOf(action.id);

  SkillAction first(Skill skill, bool Function(SkillAction) test) =>
      testRegistries.allActions
          .whereType<SkillAction>()
          .where((a) => a.skill == skill)
          .firstWhere(test);

  const tipsSubcategory = MelvorId('melvorD:Arrowtips');
  const arrows = MelvorId('melvorF:Arrows');
  const jewelry = MelvorId('melvorF:Jewelry');
  const staves = MelvorId('melvorF:Staves');
  const fish = MelvorId('melvorD:Fish');

  // Melvor gives a recipe subcategories from its data and from what it makes
  // (`getRecipeAutoSubcategory`).
  group('subcategoriesOf', () {
    test("takes the data's subcategories", () {
      final tips = first(
        Skill.smithing,
        (a) => subcategories(a).contains(tipsSubcategory),
      );
      expect(subcategories(tips), {tipsSubcategory});
      final cooked = first(Skill.cooking, (a) => subcategories(a).isNotEmpty);
      expect(subcategories(cooked), contains(fish));
    });

    test('derives ammunition, jewelry and staves from the product', () {
      expect(
        first(Skill.fletching, (a) => subcategories(a).contains(arrows)),
        isA<FletchingAction>(),
      );
      expect(
        first(Skill.crafting, (a) => subcategories(a).contains(jewelry)),
        isA<CraftingAction>(),
      );
      expect(
        first(Skill.runecrafting, (a) => subcategories(a).contains(staves)),
        isA<RunecraftingAction>(),
      );
    });

    test('is empty for actions without one', () {
      final bar = testRegistries.smithingAction('Bronze Bar');
      expect(subcategories(bar), isEmpty);
    });
  });

  // A modifier scoped to a subcategory applies only to actions in it, as in
  // Melvor's `ModifierQuery` (`scope.subcategory`).
  group('subcategory-scoped modifiers', () {
    num bonusFor(SkillAction action, Equipment equipment) =>
        GlobalState.test(testRegistries, equipment: equipment)
            .createActionModifierProvider(
              action,
              conditionContext: ConditionContext.empty,
              consumesOnType: null,
            )
            .actionModifier(
              'flatAdditionalPrimaryProductQuantity',
              skillId: action.skill.id,
              actionId: action.id.localId,
              categoryId: action.categoryId,
            );

    test('apply to actions in the subcategory only', () {
      final tips = first(
        Skill.smithing,
        (a) => subcategories(a).contains(tipsSubcategory),
      );
      final bar = testRegistries.smithingAction('Bronze Bar');
      final ring = ringWithModifier(
        'flatAdditionalPrimaryProductQuantity',
        2,
        scope: const ModifierScope(
          skillId: MelvorId('melvorD:Smithing'),
          subcategoryId: tipsSubcategory,
        ),
      );
      expect(bonusFor(tips, ring), 2);
      expect(bonusFor(bar, ring), 0);
    });
  });
}
