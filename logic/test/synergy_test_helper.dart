import 'package:logic/logic.dart';

import 'test_helper.dart';

/// The first summoning synergy that provides the modifier [modifierName].
SummoningSynergy synergyWithModifier(String modifierName) {
  return testRegistries.summoningSynergies.all.firstWhere(
    (s) => s.modifiers.modifiers.any((m) => m.name == modifierName),
    orElse: () => throw StateError('No synergy provides $modifierName'),
  );
}

/// Returns [state] with both familiars of [synergy] equipped in the summon
/// slots and their marks high enough (level 3) to activate it.
GlobalState withSynergyActive(GlobalState state, SummoningSynergy synergy) {
  final actions = [
    for (final id in synergy.summonIds)
      testRegistries.summoning.actions.firstWhere((a) => a.id.localId == id),
  ];
  var equipment = state.equipment;
  var summoning = state.summoning;
  const slots = [EquipmentSlot.summon1, EquipmentSlot.summon2];
  for (var i = 0; i < 2; i++) {
    final tablet = testItems.byId(actions[i].productId);
    (equipment, _) = equipment.equipSummonTablet(tablet, slots[i], 10);
    // 16 marks is mark level 3, which activates synergies.
    summoning = summoning.withMarks(actions[i].productId, 16);
  }
  final result = state.copyWith(equipment: equipment, summoning: summoning);
  assert(
    result.getActiveSynergy() == synergy,
    'Synergy is not active for ${synergy.summonIds}',
  );
  return result;
}
