import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/screens/save_slots.dart';
import 'package:ui/src/services/registries_loader.dart';
import 'package:ui/src/services/save_slot_service.dart';

import '../helpers/ui_harness.dart';

void main() {
  const throne = Expansion.throneOfTheHerald;

  Widget card({
    bool isEmpty = false,
    Set<Expansion> expansions = const {},
    ValueChanged<Expansion>? onEnableExpansion,
  }) => Scaffold(
    body: SaveSlotCard(
      slotIndex: 1,
      isEmpty: isEmpty,
      isActive: false,
      lastPlayedFormatted: '1 hour ago',
      onTap: () {},
      expansions: expansions,
      onEnableExpansion: onEnableExpansion,
    ),
  );

  testScreen('a base-game slot offers Throne of the Herald', (t) async {
    Expansion? enabled;
    await t.pump(card(onEnableExpansion: (e) => enabled = e), t.state());
    await t.tap(find.text('Add Throne of the Herald'));
    expect(enabled, throne);
  });

  testScreen('a slot playing the expansion shows it and offers no add', (
    t,
  ) async {
    await t.pump(
      card(expansions: {throne}, onEnableExpansion: (_) {}),
      t.state(),
    );
    expect(find.text('Throne of the Herald'), findsOneWidget);
    expect(find.text('Add Throne of the Herald'), findsNothing);
  });

  testScreen('an empty slot offers no expansion', (t) async {
    await t.pump(card(isEmpty: true), t.state());
    expect(find.textContaining('Throne of the Herald'), findsNothing);
  });

  testScreen('adding an expansion asks once, saying it is for good', (t) async {
    final answers = <bool>[];
    await t.pump(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => answers.add(
              await confirmEnableExpansion(context, slot: 1, expansion: throne),
            ),
            child: const Text('Ask'),
          ),
        ),
      ),
      t.state(),
    );
    await t.tap(find.text('Ask'));
    expect(find.text('Add Throne of the Herald to Slot 2?'), findsOneWidget);
    expect(find.textContaining('Skill levels go up to 120'), findsOneWidget);
    expect(find.textContaining('stays on for this save'), findsOneWidget);
    await t.tap(find.text('Cancel'));

    await t.tap(find.text('Ask'));
    await t.tap(find.text('Add expansion'));
    expect(answers, [false, true]);
  });

  test('SlotInfo records the expansions a save plays', () {
    final info = SlotInfo(isEmpty: false, expansions: {throne});
    expect(SlotInfo.fromJson(info.toJson()).expansions, {throne});
    expect(SlotInfo.fromJson(const {'isEmpty': false}).expansions, isEmpty);
  });

  test('SaveSlotMeta remembers the last new game expansions', () {
    final meta = SaveSlotMeta(
      activeSlot: 1,
      slots: const {},
      newGameExpansions: {throne},
    );
    expect(SaveSlotMeta.fromJson(meta.toJson()).newGameExpansions, {throne});
    expect(SaveSlotMeta.empty().toJson(), isNot(contains('newGameExpansions')));
    expect(
      SaveSlotMeta.fromJson(const {'activeSlot': 0}).newGameExpansions,
      isEmpty,
    );
  });

  group('RegistriesLoader', () {
    test('loads each set of expansions once', () async {
      final loads = <Set<Expansion>>[];
      final loader = RegistriesLoader((expansions) async {
        loads.add(expansions);
        return Registries.test();
      });
      final base = await loader.base;
      expect(await loader.forExpansions(const {}), same(base));
      final withThrone = await loader.forExpansions({throne});
      expect(await loader.forExpansions({throne}), same(withThrone));
      expect(loads, [
        <Expansion>{},
        {throne},
      ]);
    });
  });
}
