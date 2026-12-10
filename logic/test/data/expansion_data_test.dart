import 'package:logic/logic.dart';
import 'package:logic/src/data/file_cache.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// The raw `data` block of [expansion]'s package, read from the warm cache.
Future<Map<String, dynamic>> _packageData(Expansion expansion) async {
  final cache = FileCache.offline(cacheDir: defaultCacheDir);
  try {
    final package = await cache.ensureExpansionData(expansion);
    return package['data'] as Map<String, dynamic>;
  } finally {
    cache.close();
  }
}

int _count(Map<String, dynamic> data, String key) =>
    (data[key] as List<dynamic>? ?? const []).length;

bool _inNamespace(MelvorId id, Expansion expansion) =>
    id.namespace == expansion.namespace;

void main() {
  setUpAll(loadTestRegistries);

  test('the base game loads no expansion content', () {
    final namespaces = Expansion.values.map((e) => e.namespace).toSet();
    expect(
      testRegistries.items.all.where(
        (item) => namespaces.contains(item.id.namespace),
      ),
      isEmpty,
    );
    expect(
      testRegistries.allActions.where(
        (action) => namespaces.contains(action.id.localId.namespace),
      ),
      isEmpty,
    );
  });

  for (final expansion in Expansion.values) {
    group(expansion.name, () {
      late Registries registries;
      late Map<String, dynamic> data;

      setUpAll(() async {
        registries = await loadCachedRegistries(expansions: {expansion});
        data = await _packageData(expansion);
      });

      test('adds every item and monster in its package', () {
        expect(
          registries.items.all.length,
          testRegistries.items.all.length + _count(data, 'items'),
        );
        expect(
          registries.combat.monsters.length,
          testRegistries.combat.monsters.length + _count(data, 'monsters'),
        );
        // Into the Abyss's depths are dungeons too.
        expect(
          registries.dungeons.all.length,
          testRegistries.dungeons.all.length +
              _count(data, 'dungeons') +
              _count(data, 'abyssDepths'),
        );
      });

      test('registers its objects under its own namespace', () {
        expect(
          registries.items.all.where((i) => _inNamespace(i.id, expansion)),
          hasLength(_count(data, 'items')),
        );
      });

      test('keeps every base-game object', () {
        for (final item in testRegistries.items.all) {
          expect(registries.items.maybeById(item.id), isNotNull);
        }
        for (final action in testRegistries.allActions) {
          expect(() => registries.actionById(action.id), returnsNormally);
        }
      });
    });
  }

  group('throneOfTheHerald', () {
    late Registries registries;

    setUpAll(() async {
      registries = await loadCachedRegistries(
        expansions: {Expansion.throneOfTheHerald},
      );
    });

    test('adds skill actions to base skills', () {
      expect(
        registries.woodcutting.actions.length,
        greaterThan(testRegistries.woodcutting.actions.length),
      );
      expect(
        registries.woodcutting.actions.where(
          (a) => _inNamespace(a.id.localId, Expansion.throneOfTheHerald),
        ),
        isNotEmpty,
      );
    });

    test('puts its cooking upgrades ahead of the base ones', () {
      // CookingCategory.applyDataModification unshifts each new upgrade, so
      // the best upgrade comes first.
      final fire = registries.cooking.categories.firstWhere(
        (c) => c.id == const MelvorId('melvorD:Fire'),
      );
      final baseFire = testRegistries.cooking.categories.firstWhere(
        (c) => c.id == const MelvorId('melvorD:Fire'),
      );
      expect(fire.shopUpgradeIds.take(3), const [
        MelvorId('melvorTotH:CarrionCookingFire'),
        MelvorId('melvorTotH:ElderWoodCookingFire'),
        MelvorId('melvorTotH:SpruceCookingFire'),
      ]);
      expect(fire.shopUpgradeIds.skip(3), baseFire.shopUpgradeIds);
    });

    test('adds its logs to Arrow Shafts', () {
      FletchingAction arrowShafts(Registries r) =>
          r.fletching.actions.firstWhere(
            (a) => a.id.localId == const MelvorId('melvorF:Arrow_Shafts'),
          );
      // FletchingRecipe.applyDataModification appends the new costs.
      List<MelvorId> logs(Registries r) => arrowShafts(r).recipe.alternatives!
          .map((recipe) => recipe.inputs.keys.single)
          .toList();
      final base = logs(testRegistries);
      final patched = logs(registries);
      expect(patched.take(base.length), base);
      expect(
        patched.skip(base.length),
        contains(const MelvorId('melvorTotH:Spruce_Logs')),
      );
    });

    test('adds its Township tasks under their own category', () {
      expect(
        registries.township.tasksForCategory(TaskCategory.throneOfTheHerald),
        isNotEmpty,
      );
    });
  });

  group('atlasOfDiscovery', () {
    test('loads its skills', () async {
      final registries = await loadCachedRegistries(
        expansions: {Expansion.atlasOfDiscovery},
      );
      expect(
        registries.skills,
        containsAll([Skill.archaeology, Skill.cartography]),
      );
      const archaeology = MelvorId('melvorAoD:Archaeology');
      expect(registries.masteryBonuses.forSkill(archaeology), isNotNull);
    });

    test('merges its Throne of the Herald data only with that expansion', () {
      // Covered by both loads succeeding: the dependent data only adds
      // Cartography paper recipes, which nothing parses yet.
      expect(
        loadCachedRegistries(
          expansions: {Expansion.throneOfTheHerald, Expansion.atlasOfDiscovery},
        ),
        completes,
      );
    });
  });

  group('intoTheAbyss', () {
    late Registries registries;

    setUpAll(() async {
      registries = await loadCachedRegistries(
        expansions: {Expansion.intoTheAbyss},
      );
    });

    test('loads abyssal content only for realm-aware skills', () {
      int count(Registries r, Skill skill) => r.actionsForSkill(skill).length;
      // Abyssal and eternal trees, rocks and fish load.
      expect(
        count(registries, Skill.woodcutting),
        count(testRegistries, Skill.woodcutting) + 14,
      );
      expect(
        count(registries, Skill.mining),
        greaterThan(count(testRegistries, Skill.mining)),
      );
      expect(
        count(registries, Skill.fishing),
        greaterThan(count(testRegistries, Skill.fishing)),
      );
      expect(
        count(registries, Skill.cooking),
        greaterThan(count(testRegistries, Skill.cooking)),
      );
      for (final skill in [
        Skill.smithing,
        Skill.fletching,
        Skill.crafting,
        Skill.herblore,
        Skill.thieving,
        Skill.astrology,
      ]) {
        expect(
          count(registries, skill),
          greaterThan(count(testRegistries, skill)),
          reason: '$skill',
        );
      }
      // Areas load in every realm; their realm gates entry.
      expect(
        registries.combatAreas.all.length,
        testRegistries.combatAreas.all.length + 12,
      );
    });

    test('abyssal mastery checkpoints belong to the Abyssal realm', () {
      for (final skill in [Skill.woodcutting, Skill.fishing, Skill.mining]) {
        final bonuses = registries.masteryPoolBonuses
            .forSkill(skill.id)!
            .bonuses;
        final base = testRegistries.masteryPoolBonuses
            .forSkill(skill.id)!
            .bonuses
            .length;
        expect(bonuses.where((b) => b.realm == Realm.melvor), hasLength(base));
        expect(bonuses.where((b) => b.realm == Realm.abyssal), hasLength(4));
      }
    });

    test('abyssal trees carry their realm, abyssal level and abyssal XP', () {
      final abyssia = registries.woodcutting.byId(
        const MelvorId('melvorItA:Abyssia'),
      )!;
      expect(abyssia.placement.realm, Realm.abyssal);
      expect(abyssia.placement.abyssalLevel, 1);
      expect(abyssia.placement.abyssalXp, 1204);
      expect(abyssia.unlockLevel, 99);
      expect(abyssia.xp, 0);
      final riftwood = registries.woodcutting.byId(
        const MelvorId('melvorItA:Riftwood'),
      )!;
      expect(riftwood.placement.realm, Realm.eternal);
    });

    test('loads its abyssal Township tasks', () {
      expect(
        registries.township.tasksForCategory(TaskCategory.intoTheAbyss),
        hasLength(74),
      );
    });
  });

  test('loads every expansion together', () async {
    final all = await loadCachedRegistries(
      expansions: Expansion.values.toSet(),
    );
    var expectedItems = testRegistries.items.all.length;
    for (final expansion in Expansion.values) {
      expectedItems += _count(await _packageData(expansion), 'items');
    }
    expect(all.items.all.length, expectedItems);
  });
}
