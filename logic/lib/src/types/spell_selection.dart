import 'package:equatable/equatable.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// The player's chosen combat spells, remembered across sessions.
///
/// This stores only what the player picked. Whether a pick can be cast
/// right now (level, gear, spellbook rules) is decided when it is read, so a
/// choice survives taking off a staff and comes back when it is re-equipped.
@immutable
class SpellSelection extends Equatable {
  const SpellSelection({
    this.attackSpellId,
    this.curseId,
    this.auraId,
    this.useCombinationRunes = false,
  });

  const SpellSelection.empty() : this();

  factory SpellSelection.fromJson(Map<String, dynamic> json) {
    return SpellSelection(
      attackSpellId: MelvorId.maybeFromJson(json['attackSpell'] as String?),
      curseId: MelvorId.maybeFromJson(json['curse'] as String?),
      auraId: MelvorId.maybeFromJson(json['aura'] as String?),
      useCombinationRunes: json['useCombinationRunes'] as bool? ?? false,
    );
  }

  static SpellSelection? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return SpellSelection.fromJson(json as Map<String, dynamic>);
  }

  /// The attack spell cast by magic attacks, or null for the default.
  final MelvorId? attackSpellId;

  /// The curse cast on the enemy, or null for none.
  final MelvorId? curseId;

  /// The aura kept active, or null for none.
  final MelvorId? auraId;

  /// Whether to pay with combination runes when a spell has a recipe for
  /// them.
  final bool useCombinationRunes;

  SpellSelection withAttackSpell(MelvorId id) => SpellSelection(
    attackSpellId: id,
    curseId: curseId,
    auraId: auraId,
    useCombinationRunes: useCombinationRunes,
  );

  /// Selects [id] as the curse, or clears it when null.
  SpellSelection withCurse(MelvorId? id) => SpellSelection(
    attackSpellId: attackSpellId,
    curseId: id,
    auraId: auraId,
    useCombinationRunes: useCombinationRunes,
  );

  /// Selects [id] as the aura, or clears it when null.
  SpellSelection withAura(MelvorId? id) => SpellSelection(
    attackSpellId: attackSpellId,
    curseId: curseId,
    auraId: id,
    useCombinationRunes: useCombinationRunes,
  );

  SpellSelection withCombinationRunes({required bool enabled}) =>
      SpellSelection(
        attackSpellId: attackSpellId,
        curseId: curseId,
        auraId: auraId,
        useCombinationRunes: enabled,
      );

  Map<String, dynamic> toJson() => {
    if (attackSpellId != null) 'attackSpell': attackSpellId!.toJson(),
    if (curseId != null) 'curse': curseId!.toJson(),
    if (auraId != null) 'aura': auraId!.toJson(),
    if (useCombinationRunes) 'useCombinationRunes': true,
  };

  @override
  List<Object?> get props => [
    attackSpellId,
    curseId,
    auraId,
    useCombinationRunes,
  ];
}
