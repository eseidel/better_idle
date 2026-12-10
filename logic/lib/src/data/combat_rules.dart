import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/state.dart' show CombatType;
import 'package:meta/meta.dart';

/// (player damage, player damage reduction) multipliers, keyed by (player
/// combat type, enemy combat type). Same-type pairs are neutral.
typedef CombatTriangleTable = Map<(CombatType, CombatType), (double, double)>;

/// A combat triangle: how much more or less damage each combat type deals
/// to, and resists from, each other (combatTriangle.js `CombatTriangleSet`).
///
/// The base game uses [normal]: melee beats ranged, ranged beats magic,
/// magic beats melee. Into the Abyss fights in the Reversed set, where each
/// type beats the one that used to beat it. Each set has one table per
/// [CombatTriangleType]; the game mode picks which applies.
@immutable
class CombatTriangleSet {
  const CombatTriangleSet({required this.id, required this.tables});

  /// Parses a `combatTriangleSets` entry: per triangle type, a
  /// `damageModifier` and a `reductionModifier`, each keyed by the player's
  /// combat type then the enemy's.
  factory CombatTriangleSet.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    CombatTriangleTable table(Map<String, dynamic> json) {
      final damage = json['damageModifier'] as Map<String, dynamic>;
      final reduction = json['reductionModifier'] as Map<String, dynamic>;
      return {
        for (final player in CombatType.values)
          for (final enemy in CombatType.values)
            if (player != enemy)
              (player, enemy): (
                _modifier(damage, player, enemy),
                _modifier(reduction, player, enemy),
              ),
      };
    }

    return CombatTriangleSet(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      tables: {
        for (final type in CombatTriangleType.values)
          if (json[type.jsonName] case final Map<String, dynamic> data)
            type: table(data),
      },
    );
  }

  static double _modifier(
    Map<String, dynamic> json,
    CombatType player,
    CombatType enemy,
  ) => ((json[player.name] as Map<String, dynamic>)[enemy.name] as num)
      .toDouble();

  /// The base game's triangle, which Melvor defines in code
  /// (`CombatTriangleSet.normalSetData`).
  static const normal = CombatTriangleSet(
    id: MelvorId('melvorD:Normal'),
    tables: {
      CombatTriangleType.standard: {
        (CombatType.melee, CombatType.ranged): (1.1, 1.25),
        (CombatType.melee, CombatType.magic): (0.85, 0.75),
        (CombatType.ranged, CombatType.melee): (0.85, 0.95),
        (CombatType.ranged, CombatType.magic): (1.1, 1.25),
        (CombatType.magic, CombatType.melee): (1.1, 1.25),
        (CombatType.magic, CombatType.ranged): (0.85, 0.85),
      },
      CombatTriangleType.hardcore: {
        (CombatType.melee, CombatType.ranged): (1.1, 1.25),
        (CombatType.melee, CombatType.magic): (0.75, 0.5),
        (CombatType.ranged, CombatType.melee): (0.75, 0.75),
        (CombatType.ranged, CombatType.magic): (1.1, 1.25),
        (CombatType.magic, CombatType.melee): (1.1, 1.25),
        (CombatType.magic, CombatType.ranged): (0.75, 0.75),
      },
      CombatTriangleType.invertedHardcore: {
        (CombatType.melee, CombatType.ranged): (0.75, 0.75),
        (CombatType.melee, CombatType.magic): (1.1, 1.25),
        (CombatType.ranged, CombatType.melee): (1.1, 1.25),
        (CombatType.ranged, CombatType.magic): (0.75, 0.75),
        (CombatType.magic, CombatType.melee): (0.75, 0.5),
        (CombatType.magic, CombatType.ranged): (1.1, 1.25),
      },
    },
  );

  final MelvorId id;
  final Map<CombatTriangleType, CombatTriangleTable> tables;

  /// The (damage, reduction) multipliers for a player of [player] type
  /// against an enemy of [enemy] type under [type], or null when neutral.
  (double, double)? entry(
    CombatType player,
    CombatType enemy,
    CombatTriangleType type,
  ) => (tables[type] ?? tables[CombatTriangleType.standard])?[(player, enemy)];
}

/// The combat triangle sets the data defines, plus [CombatTriangleSet.normal].
@immutable
class CombatTriangleSetRegistry {
  CombatTriangleSetRegistry([List<CombatTriangleSet> sets = const []])
    : _byId = {
        CombatTriangleSet.normal.id: CombatTriangleSet.normal,
        for (final set in sets) set.id: set,
      };

  static final CombatTriangleSetRegistry base = CombatTriangleSetRegistry();

  final Map<MelvorId, CombatTriangleSet> _byId;

  /// The set with [id], or the normal set for null or an unknown id.
  CombatTriangleSet operator [](MelvorId? id) =>
      _byId[id] ?? CombatTriangleSet.normal;
}

/// Parses every data file's `combatTriangleSets`.
CombatTriangleSetRegistry parseCombatTriangleSets(
  List<Map<String, dynamic>> dataFiles,
) => CombatTriangleSetRegistry([
  for (final file in dataFiles)
    for (final json
        in (file['data'] as Map<String, dynamic>?)?['combatTriangleSets']
                as List<dynamic>? ??
            const [])
      CombatTriangleSet.fromJson(
        json as Map<String, dynamic>,
        namespace: file['namespace'] as String,
      ),
]);

/// How a place the player fights in changes the fight's rules: its realm,
/// the damage types it lets the player deal and its combat triangle
/// (`CombatArea` in combatAreas.js).
@immutable
class ZoneCombatRules {
  const ZoneCombatRules({
    this.realm = Realm.melvor,
    this.allowedDamageTypes,
    this.combatTriangleSetId,
  });

  /// Reads the `realm`, `allowedDamageTypeIDs` and `combatTriangleSet`
  /// fields every kind of area shares.
  factory ZoneCombatRules.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final allowed = json['allowedDamageTypeIDs'] as List<dynamic>?;
    final triangle = json['combatTriangleSet'] as String?;
    final rules = ZoneCombatRules(
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
      allowedDamageTypes: allowed == null
          ? null
          : {
              for (final id in allowed)
                DamageType.fromJsonField(id, namespace: namespace),
            },
      combatTriangleSetId: triangle == null
          ? null
          : MelvorId.fromJsonWithNamespace(
              triangle,
              defaultNamespace: namespace,
            ),
    );
    return rules.isDefault ? none : rules;
  }

  /// A base-game area's rules: any damage type, the normal triangle.
  static const none = ZoneCombatRules();

  /// The realm the area is in.
  final Realm realm;

  /// The damage types the player may fight here with, or null for any
  /// (`CombatArea.canEnterWithDamageType`).
  final Set<DamageType>? allowedDamageTypes;

  /// The combat triangle set fights here use; null for the normal one.
  final MelvorId? combatTriangleSetId;

  bool get isDefault =>
      realm == Realm.melvor &&
      allowedDamageTypes == null &&
      combatTriangleSetId == null;

  /// Whether the player may fight here dealing [damageType].
  bool allows(DamageType damageType) =>
      allowedDamageTypes?.contains(damageType) ?? true;
}
