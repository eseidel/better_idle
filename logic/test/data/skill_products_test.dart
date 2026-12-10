import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// Skill-level products that Melvor scopes to particular actions: each
/// Woodcutting tree lists its nests (`WoodcuttingTree.randomProducts`), and
/// each Thieving general rare may name its NPCs and realms
/// (`Thieving.generalRareItems` in thieving2.js).
void main() {
  late Registries throne;
  late Registries abyss;

  setUpAll(() async {
    await loadTestRegistries();
    throne = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  const birdNest = MelvorId('melvorD:Bird_Nest');
  const ravenNest = MelvorId('melvorTotH:Raven_Nest');
  const bobbysPocket = MelvorId('melvorF:Bobbys_Pocket');
  const thievingShorts = MelvorId('melvorTotH:Thieving_Shorts');

  Map<MelvorId, Drop> nests(Registries registries, String tree) => {
    for (final drop
        in registries.woodcutting.byId(MelvorId(tree))!.randomProducts)
      drop.itemId: drop,
  };

  Set<MelvorId> rares(Registries registries, String npc) => {
    for (final action in registries.thieving.actions)
      if (action.id.localId == MelvorId(npc))
        ...action.generalRareDrops.map((d) => d.itemId),
  };

  group('Woodcutting random products', () {
    test('a base tree drops only the default Bird Nest', () {
      final products = nests(testRegistries, 'melvorD:Normal');
      expect(products.keys, [birdNest]);
      expect(products[birdNest]!.rate, closeTo(0.005, 1e-9));
    });

    test("Raven Nest drops only from Throne of the Herald's trees", () {
      expect(nests(throne, 'melvorD:Normal').keys, [birdNest]);
      final spruce = nests(throne, 'melvorTotH:Spruce');
      expect(spruce.keys, [birdNest, ravenNest]);
      expect(spruce[ravenNest]!.rate, closeTo(0.03, 1e-9));
    });

    test("Into the Abyss's nests don't reach base trees", () {
      expect(nests(abyss, 'melvorD:Normal').keys, [birdNest]);
    });

    test('nests are no longer skill-wide drops', () {
      final skillWide = throne.drops
          .forSkill(Skill.woodcutting)
          .whereType<Drop>()
          .map((d) => d.itemId);
      expect(skillWide, isNot(contains(birdNest)));
      expect(skillWide, isNot(contains(ravenNest)));
    });
  });

  group('Thieving general rares', () {
    test('every base NPC can give the base rares', () {
      expect(rares(testRegistries, 'melvorF:MAN'), containsAll([bobbysPocket]));
    });

    test("the Thieving Shorts drop only from Throne of the Herald's NPCs", () {
      expect(rares(throne, 'melvorF:MAN'), isNot(contains(thievingShorts)));
      expect(rares(throne, 'melvorTotH:EXPLORER'), contains(thievingShorts));
    });

    test("Into the Abyss's abyssal rares don't reach Melvor NPCs", () {
      expect(rares(abyss, 'melvorF:MAN'), rares(testRegistries, 'melvorF:MAN'));
    });
  });
}
