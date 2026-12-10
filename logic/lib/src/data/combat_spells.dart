import 'package:equatable/equatable.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// A book of attack spells, such as Standard Magic or Ancient Magicks.
///
/// The book decides what may be cast alongside its spells (Ancient Magicks
/// allows no curses and ignores magic damage bonuses) and which damage the
/// player's weapon must deal to cast them at all.
@immutable
class Spellbook extends Equatable {
  const Spellbook({
    required this.id,
    required this.name,
    this.media,
    this.allowCurses = true,
    this.allowAuras = true,
    this.allowDamageModifiers = true,
    this.allowSpecialAttacks = true,
    this.allowedDamageTypes,
  });

  factory Spellbook.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return Spellbook(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      media: json['media'] as String?,
      allowCurses: json['allowCurses'] as bool? ?? true,
      allowAuras: json['allowAuroras'] as bool? ?? true,
      allowDamageModifiers: json['allowDamageModifiers'] as bool? ?? true,
      allowSpecialAttacks: json['allowSpecialAttacks'] as bool? ?? true,
      allowedDamageTypes: switch (json['allowedDamageTypeIDs']) {
        final List<dynamic> ids => {
          for (final id in ids)
            DamageType.fromJsonField(id, namespace: namespace),
        },
        _ => null,
      },
    );
  }

  final MelvorId id;
  final String name;
  final String? media;

  /// Whether a curse may be cast alongside this book's spells.
  final bool allowCurses;

  /// Whether an aura may be active alongside this book's spells.
  final bool allowAuras;

  /// Whether max hit modifiers and the magic damage bonus apply to this
  /// book's spells. When false a spell always hits for its base max hit.
  final bool allowDamageModifiers;

  /// Whether weapon special attacks are made while casting this book's
  /// spells. Melvor only tells the player: a spell with its own special
  /// attack already replaces the weapon's (Player.computeAttackSelection),
  /// and every spell of a book that forbids them has one.
  final bool allowSpecialAttacks;

  /// The damage types the player's weapon may deal while casting this
  /// book's spells, or null for any. Standard allows Normal; Ancient and
  /// Archaic Normal and Pure; Abyssal Abyssal, Eternal and Pure.
  final Set<DamageType>? allowedDamageTypes;

  /// Whether this book's spells can be cast while dealing [damageType]
  /// (`AttackSpellbook.canUseWithDamageType` in spells.js).
  bool canUseWith(DamageType damageType) =>
      allowedDamageTypes?.contains(damageType) ?? true;

  @override
  List<Object?> get props => [
    id,
    name,
    media,
    allowCurses,
    allowAuras,
    allowDamageModifiers,
    allowSpecialAttacks,
    allowedDamageTypes,
  ];
}

/// Runes needed to cast a spell once, by rune item id.
typedef RuneCost = Map<MelvorId, int>;

/// Parses a `runesRequired`-shaped list of `{id, quantity}` entries.
RuneCost runeCostFromJson(List<dynamic> json, {required String namespace}) {
  return {
    for (final rune in json.cast<Map<String, dynamic>>())
      MelvorId.fromJsonWithNamespace(
        rune['id'] as String,
        defaultNamespace: namespace,
      ): rune['quantity'] as int,
  };
}

/// Anything cast with runes: combat spells and Alt. Magic spells.
///
/// Both pay through the same rules (Player.getRuneCosts), so the cost is
/// computed in one place, CombatMagic.runeCost, from these base costs.
mixin RuneSpell {
  /// Runes consumed per cast using only standard runes.
  RuneCost get runes;

  /// Runes consumed per cast when the player prefers combination runes, or
  /// null if the spell has no combination-rune recipe.
  RuneCost? get combinationRunes;

  /// The base runes for one cast, honouring the combination-rune preference
  /// when the spell has a combination recipe.
  RuneCost baseRuneCost({required bool useCombinationRunes}) =>
      useCombinationRunes ? combinationRunes ?? runes : runes;
}

/// Fields every combat spell (attack, curse or aura) shares.
@immutable
sealed class CombatSpell extends Equatable with RuneSpell {
  const CombatSpell({
    required this.id,
    required this.name,
    required this.level,
    required this.runes,
    this.abyssalLevel = 0,
    this.media,
    this.combinationRunes,
    this.requiredItemId,
    this.requirements = const [],
  });

  final MelvorId id;
  final String name;
  final String? media;

  /// Magic level needed to cast the spell.
  final int level;

  /// Abyssal Magic level needed to cast the spell; 0 for spells outside
  /// Into the Abyss.
  final int abyssalLevel;

  @override
  final RuneCost runes;

  @override
  final RuneCost? combinationRunes;

  /// An item that must be equipped to cast the spell (a staff or a book).
  final MelvorId? requiredItemId;

  /// Other requirements to cast the spell, such as dungeon completions.
  final List<ShopRequirement> requirements;

  @override
  List<Object?> get props => [
    id,
    name,
    media,
    level,
    abyssalLevel,
    runes,
    combinationRunes,
    requiredItemId,
    requirements,
  ];
}

/// Parses the fields shared by every spell kind.
///
/// A requirement type this game doesn't model yet becomes an
/// [UnsupportedRequirement] so the spell stays locked rather than becoming
/// free.
({
  MelvorId id,
  String name,
  String? media,
  int level,
  int abyssalLevel,
  RuneCost runes,
  RuneCost? combinationRunes,
  MelvorId? requiredItemId,
  List<ShopRequirement> requirements,
})
_commonFromJson(Map<String, dynamic> json, {required String namespace}) {
  final requirementsJson = json['requirements'] as List<dynamic>? ?? [];
  final altJson = json['runesRequiredAlt'] as List<dynamic>?;
  final requiredItem = json['requiredItemID'] as String?;
  return (
    id: MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    ),
    name: json['name'] as String,
    media: json['media'] as String?,
    level: json['level'] as int,
    abyssalLevel: json['abyssalLevel'] as int? ?? 0,
    runes: runeCostFromJson(
      json['runesRequired'] as List<dynamic>,
      namespace: namespace,
    ),
    combinationRunes: altJson == null
        ? null
        : runeCostFromJson(altJson, namespace: namespace),
    requiredItemId: requiredItem == null
        ? null
        : MelvorId.fromJsonWithNamespace(
            requiredItem,
            defaultNamespace: namespace,
          ),
    requirements: [
      for (final req in requirementsJson.cast<Map<String, dynamic>>())
        ShopRequirement.fromJson(req, namespace: namespace) ??
            UnsupportedRequirement('${req['type']}'),
    ],
  );
}

/// A spell cast as the player's magic attack.
@immutable
class AttackSpell extends CombatSpell {
  const AttackSpell({
    required super.id,
    required super.name,
    required super.level,
    required super.runes,
    super.abyssalLevel,
    required this.maxHit,
    required this.spellbookId,
    this.specialAttackId,
    this.combatEffects = const [],
    this.categories = const {},
    super.media,
    super.combinationRunes,
    super.requiredItemId,
    super.requirements,
  });

  factory AttackSpell.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final c = _commonFromJson(json, namespace: namespace);
    return AttackSpell(
      id: c.id,
      name: c.name,
      media: c.media,
      level: c.level,
      abyssalLevel: c.abyssalLevel,
      runes: c.runes,
      combinationRunes: c.combinationRunes,
      requiredItemId: c.requiredItemId,
      requirements: c.requirements,
      maxHit: (json['maxHit'] as num?)?.toDouble() ?? 0,
      spellbookId: MelvorId.fromJsonWithNamespace(
        json['spellbook'] as String,
        defaultNamespace: namespace,
      ),
      specialAttackId: switch (json['specialAttackID']) {
        final String id => MelvorId.fromJsonWithNamespace(
          id,
          defaultNamespace: namespace,
        ),
        _ => null,
      },
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
      categories: {
        for (final id in json['categories'] as List<dynamic>? ?? const [])
          MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
      },
    );
  }

  /// The spell's categories (Air, Elemental, Bolt, Poison, ...), which gear
  /// scopes magic modifiers to by subcategory.
  final Set<MelvorId> categories;

  /// Effects the player applies while attacking with this spell.
  final List<EffectApplicator> combatEffects;

  /// Base max hit, before the x10 number multiplier and any bonuses.
  final double maxHit;

  /// The spellbook this spell belongs to.
  final MelvorId spellbookId;

  /// The special attack every cast makes (Ancient Magicks), if any.
  final MelvorId? specialAttackId;

  @override
  List<Object?> get props => [...super.props, maxHit, spellbookId];
}

/// A spell that afflicts the enemy with a combat effect each time it isn't
/// already active.
@immutable
class CurseSpell extends CombatSpell {
  const CurseSpell({
    required super.id,
    required super.name,
    required super.level,
    required super.runes,
    super.abyssalLevel,
    required this.effectId,
    super.media,
    super.combinationRunes,
    super.requiredItemId,
    super.requirements,
  });

  factory CurseSpell.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final c = _commonFromJson(json, namespace: namespace);
    return CurseSpell(
      id: c.id,
      name: c.name,
      media: c.media,
      level: c.level,
      abyssalLevel: c.abyssalLevel,
      runes: c.runes,
      combinationRunes: c.combinationRunes,
      requiredItemId: c.requiredItemId,
      requirements: c.requirements,
      effectId: MelvorId.fromJsonWithNamespace(
        json['effectID'] as String,
        defaultNamespace: namespace,
      ),
    );
  }

  /// The combat effect the curse applies to the enemy.
  final MelvorId effectId;

  @override
  List<Object?> get props => [...super.props, effectId];
}

/// A spell that grants the player modifiers while selected, paid for in
/// runes on every attack. Melvor calls these "auroras".
@immutable
class AuraSpell extends CombatSpell {
  const AuraSpell({
    required super.id,
    required super.name,
    required super.level,
    required super.runes,
    super.abyssalLevel,
    required this.modifiers,
    this.combatEffects = const [],
    super.media,
    super.combinationRunes,
    super.requiredItemId,
    super.requirements,
  });

  factory AuraSpell.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final c = _commonFromJson(json, namespace: namespace);
    return AuraSpell(
      id: c.id,
      name: c.name,
      media: c.media,
      level: c.level,
      abyssalLevel: c.abyssalLevel,
      runes: c.runes,
      combinationRunes: c.combinationRunes,
      requiredItemId: c.requiredItemId,
      requirements: c.requirements,
      modifiers: ModifierDataSet.fromJson(
        json['modifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
    );
  }

  /// Modifiers the aura grants while active.
  final ModifierDataSet modifiers;

  /// Effects the player applies while the aura is active.
  final List<EffectApplicator> combatEffects;

  @override
  List<Object?> get props => [...super.props, modifiers];
}

/// Every combat spell in the loaded data: spellbooks with their attack
/// spells, curses and auras.
@immutable
class SpellRegistry {
  SpellRegistry({
    required List<Spellbook> spellbooks,
    required List<AttackSpell> attackSpells,
    required this.curses,
    required this.auras,
  }) : spellbooks = List.unmodifiable(spellbooks),
       attackSpells = List.unmodifiable(_sortedByLevel(attackSpells)),
       _spellbooks = {for (final b in spellbooks) b.id: b},
       _attackSpells = {for (final s in attackSpells) s.id: s},
       _curses = {for (final s in curses) s.id: s},
       _auras = {for (final s in auras) s.id: s};

  /// A registry with no spells, for tests that don't need any.
  SpellRegistry.empty()
    : this(spellbooks: const [], attackSpells: const [], curses: [], auras: []);

  /// Spellbooks in data order (Standard first).
  final List<Spellbook> spellbooks;

  /// Attack spells, ordered by level within each book.
  final List<AttackSpell> attackSpells;

  /// Curses in data order (which is level order).
  final List<CurseSpell> curses;

  /// Auras in data order (which is level order).
  final List<AuraSpell> auras;

  final Map<MelvorId, Spellbook> _spellbooks;
  final Map<MelvorId, AttackSpell> _attackSpells;
  final Map<MelvorId, CurseSpell> _curses;
  final Map<MelvorId, AuraSpell> _auras;

  static List<AttackSpell> _sortedByLevel(List<AttackSpell> spells) =>
      [...spells]..sort((a, b) => a.level.compareTo(b.level));

  Spellbook? spellbook(MelvorId id) => _spellbooks[id];
  AttackSpell? attackSpell(MelvorId id) => _attackSpells[id];
  CurseSpell? curse(MelvorId id) => _curses[id];
  AuraSpell? aura(MelvorId id) => _auras[id];

  /// The spellbook [spell] belongs to.
  Spellbook spellbookOf(AttackSpell spell) {
    final book = _spellbooks[spell.spellbookId];
    if (book == null) {
      throw StateError('Missing spellbook ${spell.spellbookId}');
    }
    return book;
  }

  /// The attack spells in [book], lowest level first.
  List<AttackSpell> attackSpellsIn(Spellbook book) =>
      attackSpells.where((s) => s.spellbookId == book.id).toList();
}

/// Parses spellbooks and spells from Melvor data files.
SpellRegistry parseSpells(List<Map<String, dynamic>> dataFiles) {
  final spellbooks = <Spellbook>[];
  final attackSpells = <AttackSpell>[];
  final curses = <CurseSpell>[];
  final auras = <AuraSpell>[];
  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    List<Map<String, dynamic>> list(String key) =>
        (data[key] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    spellbooks.addAll(
      list(
        'attackSpellbooks',
      ).map((j) => Spellbook.fromJson(j, namespace: namespace)),
    );
    attackSpells.addAll(
      list(
        'attackSpells',
      ).map((j) => AttackSpell.fromJson(j, namespace: namespace)),
    );
    curses.addAll(
      list(
        'curseSpells',
      ).map((j) => CurseSpell.fromJson(j, namespace: namespace)),
    );
    auras.addAll(
      list(
        'auroraSpells',
      ).map((j) => AuraSpell.fromJson(j, namespace: namespace)),
    );
  }
  return SpellRegistry(
    spellbooks: spellbooks,
    attackSpells: attackSpells,
    curses: curses,
    auras: auras,
  );
}
