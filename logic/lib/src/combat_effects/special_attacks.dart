/// Which attack each combatant makes, and how far through a multi-hit
/// special attack it is (character.js `queueNextAction`, `attack`, `act`).
library;

import 'dart:math';

import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/state.dart' show CombatType;
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/equipment.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:meta/meta.dart';

/// A special attack one combatant is making, or made last.
@immutable
class SpecialAttackProgress {
  const SpecialAttackProgress({
    required this.attackId,
    required this.hitsDone,
    this.hitsLanded = 0,
    this.continues = false,
  });

  factory SpecialAttackProgress.fromJson(Map<String, dynamic> json) =>
      SpecialAttackProgress(
        attackId: MelvorId.fromJson(json['attackId'] as String),
        hitsDone: json['hitsDone'] as int,
        hitsLanded: json['hitsLanded'] as int? ?? 0,
        continues: json['continues'] as bool? ?? false,
      );

  final MelvorId attackId;

  /// Hits made so far, landed or not.
  final int hitsDone;

  /// Hits that landed; reflect damage answers only the first.
  final int hitsLanded;

  /// Whether more hits follow; otherwise the attack is over and this only
  /// records what was used last.
  final bool continues;

  /// The same attack, ended early (its user was stunned).
  SpecialAttackProgress get stopped => continues
      ? SpecialAttackProgress(
          attackId: attackId,
          hitsDone: hitsDone,
          hitsLanded: hitsLanded,
        )
      : this;

  Map<String, dynamic> toJson() => {
    'attackId': attackId.toJson(),
    'hitsDone': hitsDone,
    if (hitsLanded != 0) 'hitsLanded': hitsLanded,
    if (continues) 'continues': continues,
  };

  @override
  bool operator ==(Object other) =>
      other is SpecialAttackProgress &&
      other.attackId == attackId &&
      other.hitsDone == hitsDone &&
      other.hitsLanded == hitsLanded &&
      other.continues == continues;

  @override
  int get hashCode => Object.hash(attackId, hitsDone, hitsLanded, continues);
}

/// Both combatants' special attacks. A combatant whose last attack was a
/// normal one has none.
@immutable
class CombatAttacksState {
  const CombatAttacksState({this.player, this.monster});

  factory CombatAttacksState.maybeFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return none;
    SpecialAttackProgress? side(String key) => switch (json[key]) {
      final Map<String, dynamic> progress => SpecialAttackProgress.fromJson(
        progress,
      ),
      _ => null,
    };
    return CombatAttacksState(player: side('player'), monster: side('monster'));
  }

  static const none = CombatAttacksState();

  final SpecialAttackProgress? player;
  final SpecialAttackProgress? monster;

  SpecialAttackProgress? operator [](CombatSide side) => switch (side) {
    CombatSide.player => player,
    CombatSide.monster => monster,
  };

  bool get isEmpty => player == null && monster == null;

  /// This state with [side]'s attack replaced by [progress].
  CombatAttacksState withSide(
    CombatSide side,
    SpecialAttackProgress? progress,
  ) => switch (side) {
    CombatSide.player => CombatAttacksState(player: progress, monster: monster),
    CombatSide.monster => CombatAttacksState(player: player, monster: progress),
  };

  Map<String, dynamic>? toJson() => isEmpty
      ? null
      : {
          if (player != null) 'player': player!.toJson(),
          if (monster != null) 'monster': monster!.toJson(),
        };

  @override
  bool operator ==(Object other) =>
      other is CombatAttacksState &&
      other.player == player &&
      other.monster == monster;

  @override
  int get hashCode => Object.hash(player, monster);
}

/// The attack [side] makes now, and which hit of it (0-based): the next
/// hit of a special attack under way, else one chosen from [selection]
/// (queueNextAction). [cantSpecialAttack] forces a normal attack, as does
/// choosing a `canNormalAttack` special whose effects are still active.
///
/// Rolls [roll] only when a special could be chosen, so fights without
/// specials use the random stream as before.
({SpecialAttack attack, int hit}) nextAttack({
  required CombatSide side,
  required SpecialAttackProgress? progress,
  required AttackSelection selection,
  required bool cantSpecialAttack,
  required CombatEffectsState effects,
  required CombatEffectRegistry registry,
  required double Function() roll,
}) {
  if (progress != null && progress.continues) {
    return (attack: registry.attack(progress.attackId), hit: progress.hitsDone);
  }
  if (cantSpecialAttack || !selection.hasSpecials) {
    return (attack: SpecialAttack.normal, hit: 0);
  }
  final attack = selection.pick(roll() * 100);
  if (attack.canNormalAttack && _anyActive(side, attack, effects, registry)) {
    return (attack: SpecialAttack.normal, hit: 0);
  }
  return (attack: attack, hit: 0);
}

/// isAttackAlreadyActive: whether any effect [attack] applies is already on
/// the character it would land on.
bool _anyActive(
  CombatSide side,
  SpecialAttack attack,
  CombatEffectsState effects,
  CombatEffectRegistry registry,
) {
  bool active(SingleEffect single) {
    final id = single.effectId;
    final target = registry.effect(id).target;
    final holder = target == EffectTarget.self ? side : side.opponent;
    return effects[holder].effects.any((effect) => effect.effectId == id);
  }

  bool applied(EffectApplicator applicator) => switch (applicator.selection) {
    final SingleEffect single => active(single),
    EffectTableRoll(:final tableId) =>
      registry.table(tableId).rows.any((row) => active(row.effect)),
  };

  return attack.prehitEffects.any(applied) || attack.onhitEffects.any(applied);
}

/// Ticks between the hits of a multi-hit [attack], at least one.
Tick hitIntervalTicks(SpecialAttack attack) =>
    attackIntervalMsToTicks(attack.attackIntervalMs);

/// The player's attacks (Player.computeAttackSelection): the attack spell's
/// special, for a magic user casting one; otherwise the specials of every
/// worn item that allow [combatType], each at the item's chance or the
/// attack's default.
///
/// Cached per [equipment], [combatType] and [spell], which change rarely.
AttackSelection playerAttackSelection({
  required Equipment equipment,
  required CombatType combatType,
  required AttackSpell? spell,
  required CombatEffectRegistry registry,
}) {
  final spellAttack = combatType == CombatType.magic
      ? spell?.specialAttackId
      : null;
  final byKey = _playerSelections[equipment] ??= {};
  return byKey[(combatType, spellAttack, registry)] ??= gearAttackSelection(
    gear: equipment.gearSlots,
    combatType: combatType,
    spellAttackId: spellAttack,
    registry: registry,
  );
}

final _playerSelections =
    Expando<
      Map<(CombatType, MelvorId?, CombatEffectRegistry), AttackSelection>
    >('playerAttackSelection');

/// The attacks of [gear] for [combatType] (Player.computeAttackSelection),
/// or [spellAttackId]'s alone when casting a spell with one.
///
/// A slot in [altAttacks] attacks with those specials, at their default
/// chances, in place of its item's own (RaidPlayer.getSlotAttacks).
AttackSelection gearAttackSelection({
  required Map<EquipmentSlot, Item> gear,
  required CombatType combatType,
  required CombatEffectRegistry registry,
  MelvorId? spellAttackId,
  Map<EquipmentSlot, List<MelvorId>> altAttacks = const {},
}) {
  if (spellAttackId != null) {
    return AttackSelection([
      (attack: registry.attack(spellAttackId), chance: 100),
    ]);
  }
  final type = switch (combatType) {
    CombatType.melee => SpecialAttackType.melee,
    CombatType.ranged => SpecialAttackType.ranged,
    CombatType.magic => SpecialAttackType.magic,
  };
  final attacks = <AttackChance>[];
  for (final MapEntry(key: slot, value: item) in gear.entries) {
    // The passive slot's item gives its modifiers, not its attacks.
    if (slot == EquipmentSlot.passive) continue;
    final alt = altAttacks[slot];
    for (final (:attackId, :chance)
        in alt == null
            ? item.specialAttacks
            : [for (final id in alt) (attackId: id, chance: null)]) {
      final attack = registry.attack(attackId);
      final types = attack.attackTypes;
      if (types != null && !types.contains(type)) continue;
      attacks.add((attack: attack, chance: chance ?? attack.defaultChance));
    }
  }
  return attacks.isEmpty ? AttackSelection.none : AttackSelection(attacks);
}
