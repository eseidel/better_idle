import 'dart:convert';

import 'package:logic/logic.dart';
import 'package:logic/src/data/file_cache.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Every requirement list in [data]: a list of typed entries under a key
/// ending in `requirements`, any case.
Iterable<List<dynamic>> requirementLists(Object? data, [String? key]) sync* {
  if (data is Map<String, dynamic>) {
    for (final entry in data.entries) {
      yield* requirementLists(entry.value, entry.key);
    }
  } else if (data is List<dynamic>) {
    if (key != null &&
        key.toLowerCase().endsWith('requirements') &&
        data.every((e) => e is Map<String, dynamic> && e['type'] is String)) {
      yield data;
    }
    for (final e in data) {
      yield* requirementLists(e);
    }
  }
}

void main() {
  // #968: a requirement type this game does not implement keeps whatever
  // it gates locked. This lists the ones in the data, so a new type (or a
  // new skill a requirement names) gets noticed, and implementing one shows
  // up here as content that unlocks.
  test('unimplemented requirement types in the data', () async {
    final cache = FileCache.offline(cacheDir: defaultCacheDir);
    final unsupported = <String>{};
    try {
      for (final path in [
        demoDataPath,
        fullDataPath,
        for (final expansion in Expansion.values) expansion.dataPath,
      ]) {
        final file = await cache.ensureAsset(path);
        final json =
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        final namespace = json['namespace'] as String;
        for (final list in requirementLists(json['data'])) {
          final parsed = ShopRequirement.parseEntryRequirements(
            list,
            namespace: namespace,
          );
          for (final (i, requirement) in parsed.indexed) {
            if (requirement is! UnsupportedRequirement) continue;
            final entry = list[i] as Map<String, dynamic>;
            unsupported.add([entry['type'], ?entry['skillID']].join(' '));
          }
        }
      }
    } finally {
      cache.close();
    }
    expect(unsupported, {
      // Only Astrology asks for a mastery level, and it reads it by hand
      // (AstrologyModifier.unlockMasteryLevel).
      'MasteryLevel melvorD:Astrology',
      // Corruption is not a skill here yet.
      'AbyssalLevel melvorItA:Corruption',
    });
  });

  test('gear gated by an abyss depth needs the depth completed', () async {
    final abyss = await loadCachedRegistries(
      expansions: {Expansion.intoTheAbyss},
    );
    // Into the Abyss's dungeons are its depths.
    final depthIds = {
      for (final dungeon in abyss.dungeons.all)
        if (dungeon.id.namespace == 'melvorItA') dungeon.id,
    };
    final gated = abyss.items.all.where(
      (item) => item.equipRequirements.any(
        (r) =>
            r is DungeonCompletionRequirement && depthIds.contains(r.dungeonId),
      ),
    );
    expect(gated, isNotEmpty);
    final requirement = gated.first.equipRequirements
        .whereType<DungeonCompletionRequirement>()
        .first;
    expect(requirement.isMet(GlobalState.test(abyss)), isFalse);
  });

  test('an unknown requirement type parses as never met', () {
    final requirements = ShopRequirement.parseEntryRequirements(const [
      {'type': 'SomethingNew', 'foo': 1},
    ], namespace: 'melvorD');
    expect(requirements, const [UnsupportedRequirement('SomethingNew')]);
    expect(
      requirements.single.isMet(GlobalState.test(Registries.test())),
      isFalse,
    );
  });
}
