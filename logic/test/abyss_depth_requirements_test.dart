import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// `AbyssDepthCompletion` requirements (requirements.js
/// AbyssDepthRequirement: `depth.timesCompleted >= count`) on Into the
/// Abyss's shop purchases and spells (#763).
void main() {
  late Registries abyss;
  late GlobalState fresh;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    fresh = GlobalState.empty(abyss);
  });

  Iterable<ShopRequirement> requirementsOf(ShopPurchase p) => [
    ...p.unlockRequirements,
    ...p.purchaseRequirements,
  ];

  bool isDepth(ShopRequirement r) =>
      r is DungeonCompletionRequirement &&
      r.dungeonId.localId.startsWith('Depth');

  test('every depth requirement in the shop is read, none dropped', () {
    final gated = abyss.shop.all
        .where((p) => requirementsOf(p).any(isDepth))
        .map((p) => p.name)
        .toList();
    // Extra Equipment Set II and III, the six area passes, the depth
    // relics: the 15 the issue counted.
    expect(gated, hasLength(15));
    expect(gated, contains('Blighted Reach Pass'));
    for (final purchase in abyss.shop.all) {
      expect(
        requirementsOf(purchase).whereType<UnsupportedRequirement>(),
        isEmpty,
        reason: purchase.name,
      );
    }
  });

  test('abyssal level caps rise as each depth is first cleared', () {
    // melvorItA.json skillLevelCapIncreases: TheAbyss has one requirement
    // set per depth (Depth1 ... Depth7), the final set needs Depth8.
    final increase = abyss.levelCapIncreases.byId(
      const MelvorId('melvorItA:TheAbyss'),
    )!;
    final first = increase.requirementSets.first.requirements.single;
    expect(first, isA<DungeonCompletionRequirement>());
    first as DungeonCompletionRequirement;
    expect(first.dungeonId, const MelvorId('melvorItA:Depth1'));
    expect(first.isMet(fresh), isFalse);
    expect(
      first.isMet(fresh.copyWith(dungeonCompletions: {first.dungeonId: 1})),
      isTrue,
    );
    for (final id in [
      'melvorItA:TheAbyss',
      'melvorItA:FinalDepthSetAbyssal60',
      'melvorItA:TheAbyssCombatOnly',
      'melvorItA:FinalDepthSetAbyssal60CombatOnly',
    ]) {
      final sets = abyss.levelCapIncreases.byId(MelvorId(id))!.requirementSets;
      for (final set in sets) {
        expect(set.requirements, everyElement(isDepth), reason: id);
      }
    }
  });

  group('the abyssal spells behind depths', () {
    // Pandemonium needs Depth 6 cleared 10 times, Infinite Void Depth 7
    // 25 times (melvorItA.json attackSpells).
    for (final (id, depth, count) in [
      ('melvorItA:Pandemonium', 'melvorItA:Depth6', 10),
      ('melvorItA:InfiniteVoid', 'melvorItA:Depth7', 25),
    ]) {
      test('$id unlocks at $count clears of $depth', () {
        final spell = abyss.spells.attackSpell(MelvorId(id))!;
        final requirement =
            spell.requirements.single as DungeonCompletionRequirement;
        expect(requirement.dungeonId, MelvorId(depth));
        expect(requirement.count, count);

        GlobalState cleared(int times) =>
            fresh.copyWith(dungeonCompletions: {MelvorId(depth): times});
        expect(requirement.isMet(cleared(count - 1)), isFalse);
        expect(requirement.isMet(cleared(count)), isTrue);
      });
    }
  });
}
