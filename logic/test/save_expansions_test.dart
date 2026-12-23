import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A save records the expansions it is played with, and turning one on
/// re-reads the save with game data that includes it.
void main() {
  late Registries throneData;

  setUpAll(() async {
    await loadTestRegistries();
    throneData = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
  });

  final xpFor110 = startXpForLevel(110);

  GlobalState baseGame() => GlobalState.test(
    testRegistries,
    skillStates: {
      Skill.woodcutting: SkillState(xp: xpFor110, masteryPoolXp: 0),
    },
  );

  test('a base-game save names no expansions', () {
    final json = baseGame().toJson();
    expect(json.containsKey('expansions'), isFalse);
    expect(GlobalState.expansionsInSave(json), isEmpty);
  });

  test('a save names the expansions it is played with', () {
    final json = GlobalState.test(throneData).toJson();
    expect(json['expansions'], ['melvorTotH']);
    expect(GlobalState.expansionsInSave(json), {Expansion.throneOfTheHerald});
  });

  test('loading a save without its expansions fails clearly', () {
    final json = GlobalState.test(throneData).toJson();
    expect(
      () => GlobalState.fromJson(testRegistries, json),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('expansions'),
        ),
      ),
    );
  });

  group('withRegistries', () {
    test('turning on Throne of the Herald keeps progress', () {
      final before = baseGame();
      expect(before.skillState(Skill.woodcutting).skillLevel, 99);

      final after = before.withRegistries(throneData);
      expect(after.registries.expansions, {Expansion.throneOfTheHerald});
      expect(after.skillState(Skill.woodcutting).xp, xpFor110);
      // XP earned past 99 counts once the cap rises.
      expect(after.skillState(Skill.woodcutting).skillLevel, 110);
      expect(after.skillState(Skill.mining).levelCap, 120);
      expect(after.toJson()['expansions'], ['melvorTotH']);
    });

    test('cannot turn an expansion off again', () {
      final throne = GlobalState.test(throneData);
      expect(() => throne.withRegistries(testRegistries), throwsArgumentError);
    });
  });

  test('every expansion but Into the Abyss is playable', () {
    expect(Expansion.playable, [
      Expansion.throneOfTheHerald,
      Expansion.atlasOfDiscovery,
    ]);
    for (final expansion in Expansion.values) {
      expect(Expansion.fromJson(expansion.toJson()), expansion);
    }
  });
}
