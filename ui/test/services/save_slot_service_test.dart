import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/services/save_slot_service.dart';

void main() {
  test('SlotInfo records the mode and a fallen character', () {
    final state = GlobalState.test(
      Registries.test(),
      gravestone: const Gravestone(killedBy: 'Cow'),
    );
    final info = SlotInfo.forState(state);
    expect(info.isEmpty, isFalse);
    expect(info.gameModeId, GameModeRegistry.standardId);
    expect(info.isGameOver, isTrue);

    final loaded = SlotInfo.fromJson(info.toJson());
    expect(loaded.gameModeId, GameModeRegistry.standardId);
    expect(loaded.isGameOver, isTrue);
    expect(loaded.lastPlayed, info.lastPlayed);
  });

  test('SlotInfo written before modes has none', () {
    final loaded = SlotInfo.fromJson(const {'isEmpty': false});
    expect(loaded.gameModeId, isNull);
    expect(loaded.isGameOver, isFalse);
  });
}
