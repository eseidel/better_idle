import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// The kind of damage a character deals (character.js `DamageType`).
///
/// Every character deals one: the player's comes from the equipped weapon,
/// a monster's from its data. A character resists each damage type
/// separately, and some damage types cannot hurt characters of another
/// ([DamageTypeDefinition.immuneTo]).
///
/// The base game deals only [normal] damage ([pure] exists for effects that
/// ignore resistance). Into the Abyss adds [abyssal] and [eternal], whose
/// fighters also add their abyssal combat levels to their stats. The enum
/// names every damage type the game code refers to; what each resists and
/// is immune to comes from the data ([DamageTypeRegistry]).
enum DamageType {
  normal(MelvorId('melvorD:Normal')),
  pure(MelvorId('melvorF:Pure')),
  abyssal(MelvorId('melvorItA:Abyssal')),
  eternal(MelvorId('melvorItA:Eternal'));

  const DamageType(this.id);

  /// The damage type's namespaced id in Melvor's data.
  final MelvorId id;

  /// Whether a character dealing this damage adds its abyssal combat levels
  /// to its accuracy, max hit, evasion and hitpoints (player.js checks for
  /// Abyssal or Eternal throughout).
  bool get usesAbyssalLevels => this == abyssal || this == eternal;

  /// The damage type with [id], or null for one this game does not know.
  static DamageType? maybeFromId(MelvorId id) {
    for (final type in values) {
      if (type.id == id) return type;
    }
    return null;
  }

  /// The damage type a data object's `damageType` field names, [normal]
  /// when absent as in Melvor.
  static DamageType fromJsonField(Object? value, {required String namespace}) {
    if (value == null) return normal;
    final id = MelvorId.fromJsonWithNamespace(
      value as String,
      defaultNamespace: namespace,
    );
    return maybeFromId(id) ?? (throw ArgumentError('Unknown damage type: $id'));
  }

  /// The damage types a data object's [value] list names (e.g. an area's
  /// `allowedDamageTypeIDs`), empty when absent.
  static Set<DamageType> setFromJson(
    Object? value, {
    required String namespace,
  }) => {
    for (final raw in value as List<dynamic>? ?? const [])
      fromJsonField(raw, namespace: namespace),
  };
}

/// A damage type as the loaded data defines it.
@immutable
class DamageTypeDefinition {
  const DamageTypeDefinition({
    required this.type,
    required this.name,
    required this.resistanceName,
    required this.resistanceCap,
    this.immuneTo = const {},
    this.onlyShowIfUsing = false,
  });

  factory DamageTypeDefinition.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final id = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    final type =
        DamageType.maybeFromId(id) ??
        (throw ArgumentError('Unknown damage type: $id'));
    return DamageTypeDefinition(
      type: type,
      name: json['name'] as String,
      resistanceName: json['resistanceName'] as String,
      resistanceCap: json['resistanceCap'] as int,
      immuneTo: {
        for (final immune in json['immuneTo'] as List<dynamic>? ?? const [])
          DamageType.fromJsonField(immune, namespace: namespace),
      },
      onlyShowIfUsing: json['onlyShowIfUsing'] as bool? ?? false,
    );
  }

  /// Normal damage's definition. Melvor registers it in code
  /// (`Game.normalDamage` in game.js), not data, so the data packages add
  /// it as JSON before any package can modify it ([normalJson]).
  static final normal = DamageTypeDefinition.fromJson(
    normalJson,
    namespace: 'melvorD',
  );

  /// Normal damage as data, for the package resolver to register first.
  static const normalJson = <String, dynamic>{
    'id': 'Normal',
    'name': 'Normal Damage',
    'resistanceName': 'Damage Reduction',
    'resistanceCap': 95,
    'immuneTo': <String>[],
  };

  final DamageType type;

  /// Display name, e.g. "Abyssal Damage".
  final String name;

  /// Name of the resistance to this damage, e.g. "Abyssal Resistance".
  final String resistanceName;

  /// The most a character can resist this damage, in percent.
  final int resistanceCap;

  /// Damage types that cannot hurt a character dealing this one: its
  /// opponent's attacks against it always miss
  /// (`Character.isImmuneTo`). Abyssal fighters are immune to Normal damage.
  final Set<DamageType> immuneTo;

  /// Whether the game shows this resistance only when it is in use
  /// (Eternal).
  final bool onlyShowIfUsing;

  /// [resistance] (in percent) clamped to 0 and [resistanceCap], as a
  /// fraction of damage removed (`Character.computeResistance`).
  double reductionFor(num resistance) =>
      resistance.clamp(0, resistanceCap) / 100;
}

/// The damage types the loaded data defines.
@immutable
class DamageTypeRegistry {
  DamageTypeRegistry([List<DamageTypeDefinition> definitions = const []])
    : _byType = {
        DamageType.normal: DamageTypeDefinition.normal,
        for (final definition in definitions) definition.type: definition,
      };

  /// A registry with only Normal damage.
  static final DamageTypeRegistry base = DamageTypeRegistry();

  final Map<DamageType, DamageTypeDefinition> _byType;

  /// Every damage type the data defines, Normal first.
  Iterable<DamageTypeDefinition> get all => _byType.values;

  /// The definition of [type]. A type whose expansion isn't loaded falls
  /// back to Normal's rules, so test fixtures need not define every type.
  DamageTypeDefinition operator [](DamageType type) =>
      _byType[type] ?? DamageTypeDefinition.normal;

  /// Whether a character dealing [defender] damage is immune to attacks
  /// dealing [attacker] damage (`Character.isImmuneTo`).
  bool isImmune({required DamageType defender, required DamageType attacker}) =>
      this[defender].immuneTo.contains(attacker);
}

/// Parses the damage types every data file defines, Normal's included once
/// the package resolver has registered it.
DamageTypeRegistry parseDamageTypes(List<Map<String, dynamic>> dataFiles) {
  final definitions = <DamageTypeDefinition>[];
  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    for (final json in data?['damageTypes'] as List<dynamic>? ?? const []) {
      definitions.add(
        DamageTypeDefinition.fromJson(
          json as Map<String, dynamic>,
          namespace: namespace,
        ),
      );
    }
  }
  return DamageTypeRegistry(definitions);
}
