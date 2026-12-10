import 'dart:math';

import 'package:logic/src/state.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/modifier_names.dart';

/// A combat familiar's attacks: summoning tablets with a summoning max hit
/// attack the monster on their own timer, apart from the player's attacks
/// (Player.summonAttack).
extension FamiliarAttack on GlobalState {
  /// The familiars' summed max hit from gear alone, before modifiers, for
  /// the damage type the player deals (EquipmentStats.getSummoningMaxHit).
  ///
  /// Non-zero exactly when a familiar attacks (Player.computeSummonMaxHit
  /// sets canSummonAttack from it). Cheap: no modifier lookups, so the tick
  /// loop can ask every event.
  int get familiarBaseMaxHit {
    var total = 0;
    for (final slot in const [EquipmentSlot.summon1, EquipmentSlot.summon2]) {
      final tablet = equipment.gearInSlot(slot);
      if (tablet == null) continue;
      if (!(registries.equipmentSlots[slot]?.providesEquipStats ?? true)) {
        continue;
      }
      total += tablet.equipmentStats.summoningMaxHitFor(
        playerDamageType,
        numberMultiplier: numberMultiplier,
      );
    }
    return total;
  }

  /// Whether an equipped familiar attacks in combat.
  bool get hasAttackingFamiliar => familiarBaseMaxHit > 0;

  /// The familiars' max hit: the gear's, scaled by summoningMaxHit
  /// (Player.computeSummonMaxHit).
  int familiarMaxHit(ModifierAccessors modifiers) {
    final base = familiarBaseMaxHit;
    if (base == 0) return 0;
    return (base * (1 + modifiers.summoningMaxHit / 100)).floor();
  }

  /// Ticks between familiar attacks (Player.summonAttackInterval): 3 s,
  /// scaled by summoningAttackInterval, plus flatSummoningAttackInterval,
  /// never under 250 ms.
  Tick familiarAttackTicks(ModifierAccessors modifiers) {
    final ms =
        familiarBaseIntervalMs * (1 + modifiers.summoningAttackInterval / 100) +
        modifiers.flatSummoningAttackInterval;
    return max(1, (max(ms, 250) / msPerTick).round());
  }
}

/// A familiar attacks every 3 seconds before modifiers.
const int familiarBaseIntervalMs = 3000;
