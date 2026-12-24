import 'dart:convert';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  test('lateGameState owns every item and survives being saved', () {
    final json = jsonEncode(lateGameState(testRegistries).toJson());
    final state = GlobalState.fromJson(
      testRegistries,
      jsonDecode(json) as Map<String, dynamic>,
    );
    expect(state.inventory.items, hasLength(testRegistries.items.all.length));
    expect(
      state.skillState(Skill.smithing).masteryPoolXp,
      state.masteryPoolCap(Skill.smithing),
    );
  });
}
