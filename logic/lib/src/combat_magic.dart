import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_table.dart';

/// The chance, in percent, that a cast's runes are kept.
///
/// ModifierTable.getRunePreservationChance: bypassRunePreservationChance plus
/// runePreservationChance, capped at 80%. Alt magic then adds
/// altMagicRunePreservationChance and caps again (AltMagic.
/// runePreservationChance), so pass [altMagic] for those casts.
int runePreservationChance(
  ModifierAccessors modifiers, {
  bool altMagic = false,
}) {
  final chance =
      (modifiers.bypassRunePreservationChance +
              modifiers.runePreservationChance)
          .clamp(0, 80);
  if (!altMagic) return chance;
  return min(chance + modifiers.altMagicRunePreservationChance, 80);
}

/// Rolls [runePreservationChance] (Player.consumeRunes).
bool rollRunePreservation(
  ModifierAccessors modifiers,
  Random random, {
  bool altMagic = false,
}) {
  final chance = runePreservationChance(modifiers, altMagic: altMagic);
  if (chance <= 0) return false;
  return random.nextDouble() < chance / 100;
}

/// Runes [gear] supplies toward every cast (Player.computeRuneProvision).
/// Gear in slots that don't [providesStats] (the passive slot) supplies
/// nothing; each `doubleRuneProvision` doubles the supply.
RuneCost runesProvidedByGear(
  Map<EquipmentSlot, Item> gear,
  ModifierAccessors modifiers, {
  required bool Function(EquipmentSlot slot) providesStats,
}) {
  final multiplier = 1 << modifiers.doubleRuneProvision.clamp(0, 30);
  final provided = <MelvorId, int>{};
  for (final MapEntry(key: slot, value: item) in gear.entries) {
    if (item.providedRunes.isEmpty || slot == EquipmentSlot.passive) {
      continue;
    }
    if (!providesStats(slot)) continue;
    for (final MapEntry(key: rune, value: count)
        in item.providedRunes.entries) {
      provided[rune] = (provided[rune] ?? 0) + count * multiplier;
    }
  }
  return provided;
}

/// Runes one cast of [spell] consumes (Player.getRuneCosts), for combat
/// spells and Alt. Magic alike.
///
/// Uses combination runes when [useCombinationRunes] and the spell has a
/// recipe for them. [provided] runes reduce each cost, as do
/// flatSpellRuneCost (per rune) and, for attack spells,
/// flatAttackSpellRuneCost (per spellbook); a spell always takes at least
/// one of every rune it lists.
RuneCost spellRuneCost(
  RuneSpell spell,
  ModifierAccessors modifiers, {
  required RuneCost provided,
  bool useCombinationRunes = false,
}) {
  final base = spell.baseRuneCost(useCombinationRunes: useCombinationRunes);
  final perRune = spell is AttackSpell
      ? modifiers.flatAttackSpellRuneCost(categoryId: spell.spellbookId)
      : 0;
  return {
    for (final MapEntry(key: rune, value: count) in base.entries)
      rune: max(
        1,
        count -
            (provided[rune] ?? 0) +
            perRune +
            modifiers.flatSpellRuneCost(itemId: rune),
      ),
  };
}

/// What keeps the player from casting a spell ([CombatMagic.spellBlocker]).
sealed class SpellBlocker {
  const SpellBlocker();
}

/// The spell needs Magic level [level].
class SpellLevelBlocker extends SpellBlocker {
  const SpellLevelBlocker(this.level);
  final int level;
}

/// The spell needs abyssal Magic level [level].
class SpellAbyssalLevelBlocker extends SpellBlocker {
  const SpellAbyssalLevelBlocker(this.level);
  final int level;
}

/// The attack spell's spellbook can't be cast with [damageType], the damage
/// the player's weapon deals.
class SpellDamageTypeBlocker extends SpellBlocker {
  const SpellDamageTypeBlocker(this.damageType);
  final DamageType damageType;
}

/// The spell needs [itemId] equipped.
class SpellItemBlocker extends SpellBlocker {
  const SpellItemBlocker(this.itemId);
  final MelvorId itemId;
}

/// The spell's [requirement] is unmet.
class SpellRequirementBlocker extends SpellBlocker {
  const SpellRequirementBlocker(this.requirement);
  final ShopRequirement requirement;
}

/// Combat magic rules: which spells can be cast, which are in effect, and
/// what each cast costs in runes.
///
/// The player's picks live in [GlobalState.spellSelection]; everything here
/// resolves them against the current level, gear and spellbook rules each
/// time it is read, so nothing goes stale when gear or levels change.
extension CombatMagic on GlobalState {
  /// Whether the player meets [spell]'s level, abyssal level, item and
  /// other requirements (Player.canUseCombatSpell). For an attack spell
  /// see also [canUseSpellbook].
  bool canCastSpell(CombatSpell spell) =>
      spellBlocker(spell, checkSpellbook: false) == null;

  /// The first thing keeping the player from casting [spell], or null if
  /// nothing does: its Magic level, abyssal Magic level, then (for an
  /// attack spell, unless [checkSpellbook] is false) its spellbook's
  /// damage type ([canUseSpellbook]), its required item and its other
  /// requirements.
  SpellBlocker? spellBlocker(CombatSpell spell, {bool checkSpellbook = true}) {
    final magic = skillState(Skill.magic);
    if (magic.skillLevel < spell.level) {
      return SpellLevelBlocker(spell.level);
    }
    if (magic.abyssalLevel < spell.abyssalLevel) {
      return SpellAbyssalLevelBlocker(spell.abyssalLevel);
    }
    if (checkSpellbook &&
        spell is AttackSpell &&
        !canUseSpellbook(registries.spells.spellbookOf(spell))) {
      return SpellDamageTypeBlocker(playerDamageType);
    }
    final requiredItem = spell.requiredItemId;
    if (requiredItem != null && !_hasEquipped(requiredItem)) {
      return SpellItemBlocker(requiredItem);
    }
    for (final requirement in spell.requirements) {
      if (!requirement.isMet(this)) return SpellRequirementBlocker(requirement);
    }
    return null;
  }

  bool _hasEquipped(MelvorId itemId) =>
      equipment.gearSlots.values.any((item) => item.id == itemId);

  /// Whether [book]'s spells can be cast with the damage the player's
  /// weapon deals (`AttackSpellbook.canUseWithDamageType`): Abyssal spells
  /// need an abyssal weapon, Standard ones a normal one.
  bool canUseSpellbook(Spellbook book) => book.canUseWith(playerDamageType);

  /// Whether [spell] can be the magic attack: [canCastSpell] and its book
  /// allows the player's damage type ([canUseSpellbook]).
  bool canAttackWith(AttackSpell spell) =>
      canCastSpell(spell) &&
      canUseSpellbook(registries.spells.spellbookOf(spell));

  /// The attack spell magic attacks cast.
  ///
  /// The player's pick while they can attack with it ([canAttackWith]),
  /// otherwise the first castable spell of the first book that allows the
  /// player's damage type (Player.resetAttackSpell), so magic always has a
  /// spell to fall back on. Null only if no spell is usable at all.
  ///
  /// Unlike Melvor, changing spells mid-fight doesn't restart the attack
  /// timer (Player.selectAttackSpell interrupts the attack).
  AttackSpell? get attackSpell {
    final spells = registries.spells;
    final chosenId = spellSelection.attackSpellId;
    final chosen = chosenId == null ? null : spells.attackSpell(chosenId);
    if (chosen != null && canAttackWith(chosen)) return chosen;
    for (final book in spells.spellbooks) {
      if (!canUseSpellbook(book)) continue;
      for (final spell in spells.attackSpellsIn(book)) {
        if (canCastSpell(spell)) return spell;
      }
    }
    return null;
  }

  /// The spellbook of [attackSpell], whose rules decide whether curses,
  /// auras and damage modifiers apply.
  Spellbook? get attackSpellbook {
    final spell = attackSpell;
    return spell == null ? null : registries.spells.spellbookOf(spell);
  }

  /// Whether the player attacks with magic, casting [attackSpell].
  bool get castsAttackSpells => attackStyle.combatType == CombatType.magic;

  /// Whether the player's attacks skip every damage modifier: casting a
  /// spell from a book that doesn't allow them, like Ancient Magicks
  /// (`Character.cantUseDamageModifiers`). Such a spell hits for its base
  /// max hit, and its damage skips damageDealt, the boss, slayer and area
  /// bonuses and the target's damageTaken (`Player.applyDamageModifiers`).
  bool get attacksSkipDamageModifiers =>
      castsAttackSpells && !(attackSpellbook?.allowDamageModifiers ?? true);

  /// Whether gear lets curses and auras be used without attacking with
  /// magic (allowAttackAugmentingMagic).
  bool get _augmentsNonMagicAttacks =>
      modifierTable.sum('allowAttackAugmentingMagic', const ModifierQuery()) >
      0;

  /// Whether a curse may be cast with the current attack (Player.
  /// checkMagicUsage): magic attacks need a spellbook that allows curses;
  /// melee and ranged need allowAttackAugmentingMagic or
  /// allowNonMagicCurses.
  bool get canCurse {
    if (castsAttackSpells) return attackSpellbook?.allowCurses ?? false;
    return _augmentsNonMagicAttacks ||
        modifierTable.sum('allowNonMagicCurses', const ModifierQuery()) > 0;
  }

  /// Whether an aura may be active with the current attack (Player.
  /// checkMagicUsage): magic attacks need a spellbook that allows auras;
  /// melee and ranged need allowAttackAugmentingMagic.
  bool get canAura {
    if (castsAttackSpells) return attackSpellbook?.allowAuras ?? false;
    return _augmentsNonMagicAttacks;
  }

  /// The selected curse, if it is in effect: [canCurse] and the curse is
  /// castable.
  CurseSpell? get activeCurse {
    final id = spellSelection.curseId;
    if (id == null || !canCurse) return null;
    final curse = registries.spells.curse(id);
    return curse != null && canCastSpell(curse) ? curse : null;
  }

  /// The selected aura, if it is in effect: [canAura] and the aura is
  /// castable.
  AuraSpell? get activeAura {
    final id = spellSelection.auraId;
    if (id == null || !canAura) return null;
    final aura = registries.spells.aura(id);
    return aura != null && canCastSpell(aura) ? aura : null;
  }

  /// Runes the equipped gear supplies toward every cast
  /// ([runesProvidedByGear]).
  RuneCost runesProvided(ModifierAccessors modifiers) => runesProvidedByGear(
    equipment.gearSlots,
    modifiers,
    providesStats: (slot) =>
        registries.equipmentSlots[slot]?.providesEquipStats ?? true,
  );

  /// Runes one cast of [spell] consumes ([spellRuneCost]), using
  /// combination runes when the player prefers them.
  RuneCost runeCost(RuneSpell spell, ModifierAccessors modifiers) =>
      spellRuneCost(
        spell,
        modifiers,
        provided: runesProvided(modifiers),
        useCombinationRunes: spellSelection.useCombinationRunes,
      );

  /// Whether the inventory holds every rune in [cost].
  bool hasRunes(RuneCost cost) => cost.entries.every(
    (entry) => inventory.countById(entry.key) >= entry.value,
  );

  /// How many attacks the held runes pay for, counting the attack spell
  /// and the active aura together, or null when attacks cost no runes.
  int? castsRemaining(ModifierAccessors modifiers) {
    final spell = castsAttackSpells ? attackSpell : null;
    final aura = activeAura;
    if (spell == null && aura == null) return null;
    final perAttack = <MelvorId, int>{};
    for (final cast in [?spell, ?aura]) {
      for (final MapEntry(key: rune, value: count) in runeCost(
        cast,
        modifiers,
      ).entries) {
        perAttack[rune] = (perAttack[rune] ?? 0) + count;
      }
    }
    var casts = -1;
    for (final MapEntry(key: rune, value: count) in perAttack.entries) {
      final affordable = inventory.countById(rune) ~/ count;
      if (casts < 0 || affordable < casts) casts = affordable;
    }
    return casts < 0 ? null : casts;
  }

  /// Chooses [spell] as the magic attack spell.
  GlobalState selectAttackSpell(AttackSpell spell) {
    if (!canAttackWith(spell)) {
      throw StateError('Cannot cast ${spell.name}');
    }
    return copyWith(spellSelection: spellSelection.withAttackSpell(spell.id));
  }

  /// Selects [curse], or clears it if it is already selected.
  GlobalState toggleCurse(CurseSpell curse) {
    return selectCurse(spellSelection.curseId == curse.id ? null : curse);
  }

  /// Selects [curse], or clears the curse when null.
  GlobalState selectCurse(CurseSpell? curse) {
    if (curse != null && !canCastSpell(curse)) {
      throw StateError('Cannot cast ${curse.name}');
    }
    return copyWith(spellSelection: spellSelection.withCurse(curse?.id));
  }

  /// Selects [aura], or clears the aura when null.
  GlobalState selectAura(AuraSpell? aura) {
    if (aura != null && !canCastSpell(aura)) {
      throw StateError('Cannot cast ${aura.name}');
    }
    return copyWith(spellSelection: spellSelection.withAura(aura?.id));
  }

  /// Selects [aura], or clears it if it is already selected.
  GlobalState toggleAura(AuraSpell aura) =>
      selectAura(spellSelection.auraId == aura.id ? null : aura);

  /// Sets whether spells are paid for with combination runes.
  GlobalState setUseCombinationRunes({required bool enabled}) => copyWith(
    spellSelection: spellSelection.withCombinationRunes(enabled: enabled),
  );
}
