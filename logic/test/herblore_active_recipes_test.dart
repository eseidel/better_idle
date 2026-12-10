import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('HerbloreRegistry.activeRecipeIds', () {
    test('maps selected potions to their recipes', () {
      final herblore = testRegistries.herblore;
      final recipe = herblore.actions.first;
      final potionId = recipe.potionIds.first;
      final ids = herblore.activeRecipeIds({Skill.woodcutting.id: potionId});
      expect(ids, {recipe.id.localId});
    });

    test('reuses the answer for the same map, not for a new one', () {
      final herblore = testRegistries.herblore;
      final recipe = herblore.actions.first;
      final selection = {Skill.woodcutting.id: recipe.potionIds.first};
      final first = herblore.activeRecipeIds(selection);
      expect(identical(herblore.activeRecipeIds(selection), first), isTrue);

      final other = herblore.activeRecipeIds(const {});
      expect(other, isEmpty);
      expect(herblore.activeRecipeIds(selection), first);
    });

    test('is unmodifiable', () {
      final herblore = testRegistries.herblore;
      final ids = herblore.activeRecipeIds({
        Skill.woodcutting.id: herblore.actions.first.potionIds.first,
      });
      expect(
        () => ids.add(const MelvorId('melvorD:X')),
        throwsUnsupportedError,
      );
    });
  });
}
