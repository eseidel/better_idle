import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:meta/meta.dart';

/// A realm: the part of the world a piece of content belongs to (realms.js).
///
/// The base game has only [melvor]. Into the Abyss adds [abyssal], whose
/// content is gated on abyssal levels, and [eternal], its late endgame.
/// Content outside [melvor] is loaded only with that expansion, so the
/// enum names every realm the game code needs to refer to, while what it
/// takes to unlock each comes from the data ([RealmRegistry]).
enum Realm {
  melvor(MelvorId('melvorD:Melvor')),
  abyssal(MelvorId('melvorItA:Abyssal')),
  eternal(MelvorId('melvorItA:Eternal'));

  const Realm(this.id);

  /// The realm's namespaced id in Melvor's data.
  final MelvorId id;

  /// The realm with [id], or null for a realm this game does not know.
  static Realm? maybeFromId(MelvorId id) {
    for (final realm in values) {
      if (realm.id == id) return realm;
    }
    return null;
  }

  /// The realm named by a data object's `realm` field, which defaults to
  /// [melvor] when absent, as every realm-scoped object does in realms.js.
  static Realm fromJsonField(Object? value, {required String namespace}) {
    if (value == null) return melvor;
    final id = MelvorId.fromJsonWithNamespace(
      value as String,
      defaultNamespace: namespace,
    );
    return maybeFromId(id) ?? (throw ArgumentError('Unknown realm: $id'));
  }

  /// Whether [entry], one object of a data list, lives in [melvor]: it has
  /// no `realm` field or names the Melvor realm. Anything that isn't an
  /// object counts as Melvor's, since it names no realm.
  static bool isMelvorJson(Object? entry) =>
      entry is! Map<String, dynamic> ||
      (entry['realm'] as String? ?? melvor.id.fullId) == melvor.id.fullId;
}

/// A realm as the loaded data defines it: its name and what unlocks it.
@immutable
class RealmDefinition {
  const RealmDefinition({
    required this.realm,
    required this.name,
    this.media,
    this.unlockRequirements = const [],
    this.showIfLocked = true,
  });

  factory RealmDefinition.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final id = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    final realm =
        Realm.maybeFromId(id) ?? (throw ArgumentError('Unknown realm: $id'));
    final requirements = json['unlockRequirements'] as List<dynamic>? ?? [];
    return RealmDefinition(
      realm: realm,
      name: json['name'] as String,
      media: json['media'] as String?,
      unlockRequirements: [
        for (final req in requirements.cast<Map<String, dynamic>>())
          ?ShopRequirement.fromJson(req, namespace: namespace),
      ],
      showIfLocked: json['showIfLocked'] as bool? ?? true,
    );
  }

  /// The base game's realm. Melvor defines it in code, not data
  /// (`Game.defaultRealm`), and it is always unlocked.
  static const melvor = RealmDefinition(
    realm: Realm.melvor,
    name: 'Melvor Realm',
  );

  final Realm realm;

  /// The realm's display name, e.g. "Abyssal Realm".
  final String name;

  /// The realm's icon, relative to the Melvor CDN.
  final String? media;

  /// What the player must do before entering the realm.
  final List<ShopRequirement> unlockRequirements;

  /// Whether the realm is offered, locked, before it is unlocked. The
  /// Eternal realm stays hidden until found.
  final bool showIfLocked;
}

/// The realms the loaded data defines, and which skills have abyssal levels.
@immutable
class RealmRegistry {
  RealmRegistry({
    List<RealmDefinition> realms = const [],
    this.skillsWithAbyssalLevels = const {},
  }) : _byRealm = {
         Realm.melvor: RealmDefinition.melvor,
         for (final definition in realms) definition.realm: definition,
       };

  /// A registry with only the Melvor realm, as the base game has.
  static final RealmRegistry base = RealmRegistry();

  final Map<Realm, RealmDefinition> _byRealm;

  /// Skills that have a second, abyssal progression track
  /// (`hasAbyssalLevels` in a skill's data). Empty without Into the Abyss.
  final Set<Skill> skillsWithAbyssalLevels;

  /// Every realm the data defines, Melvor first.
  Iterable<RealmDefinition> get all => _byRealm.values;

  /// The definition of [realm], or null when its expansion isn't loaded.
  RealmDefinition? operator [](Realm realm) => _byRealm[realm];

  /// Whether [skill] has abyssal levels.
  bool hasAbyssalLevels(Skill skill) => skillsWithAbyssalLevels.contains(skill);
}

/// Parses the realms every data file defines and the skills whose data
/// marks them `hasAbyssalLevels`.
RealmRegistry parseRealms(List<Map<String, dynamic>> dataFiles) {
  final realms = <RealmDefinition>[];
  final abyssalSkills = <Skill>{};
  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    for (final json in data['realms'] as List<dynamic>? ?? const []) {
      realms.add(
        RealmDefinition.fromJson(
          json as Map<String, dynamic>,
          namespace: namespace,
        ),
      );
    }
    for (final skill in data['skillData'] as List<dynamic>? ?? const []) {
      final skillMap = skill as Map<String, dynamic>;
      final content = skillMap['data'] as Map<String, dynamic>;
      if (content['hasAbyssalLevels'] != true) continue;
      final parsed = Skill.maybeFromId(MelvorId(skillMap['skillID'] as String));
      if (parsed != null) abyssalSkills.add(parsed);
    }
  }
  return RealmRegistry(realms: realms, skillsWithAbyssalLevels: abyssalSkills);
}

/// Where a skill action lives: its realm, the abyssal level that unlocks it
/// and the abyssal XP each completion grants. Abyssal and Eternal actions
/// also ask for a normal level (99 for most abyssal ones) and grant no
/// normal XP.
@immutable
class RealmPlacement {
  const RealmPlacement({
    this.realm = Realm.melvor,
    this.abyssalLevel = 0,
    this.abyssalXp = 0,
  });

  /// Reads the `realm`, `abyssalLevel` and `baseAbyssalExperience` fields
  /// every realm-scoped skill object carries (`BasicSkillRecipe`).
  factory RealmPlacement.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final realm = Realm.fromJsonField(json['realm'], namespace: namespace);
    final abyssalLevel = json['abyssalLevel'] as int? ?? 0;
    final abyssalXp = json['baseAbyssalExperience'] as int? ?? 0;
    if (realm == Realm.melvor && abyssalLevel == 0 && abyssalXp == 0) {
      return melvor;
    }
    return RealmPlacement(
      realm: realm,
      abyssalLevel: abyssalLevel,
      abyssalXp: abyssalXp,
    );
  }

  /// A base-game action's placement.
  static const melvor = RealmPlacement();

  final Realm realm;

  /// The abyssal level the action needs; 0 when it needs none.
  final int abyssalLevel;

  /// Abyssal XP granted per completion, before modifiers.
  final int abyssalXp;
}
