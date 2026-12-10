import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// Saki, the pet for taking any action's mastery XP past level 120's
/// (Melvor: `Skill.addMasteryXP`, which names it obfuscated).
const MelvorId sakiPetId = MelvorId('melvorF:Saki');

/// The mastery XP an action must pass to unlock [sakiPetId].
final int sakiMasteryXp = startXpForLevel(120);

/// A pet that can be found/unlocked during gameplay.
@immutable
class Pet {
  const Pet({
    required this.id,
    required this.name,
    required this.media,
    required this.ignoreCompletion,
    required this.modifiers,
    this.enemyModifiers = const ModifierDataSet([]),
    this.scaleChanceWithMasteryPool = false,
    this.combatEffects = const [],
    this.realms = const {},
  });

  factory Pet.fromJson(Map<String, dynamic> json, {required String namespace}) {
    final modifiersJson = json['modifiers'] as Map<String, dynamic>? ?? {};
    return Pet(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      media: json['media'] as String?,
      ignoreCompletion: json['ignoreCompletion'] as bool? ?? false,
      modifiers: ModifierDataSet.fromJson(modifiersJson, namespace: namespace),
      enemyModifiers: ModifierDataSet.fromJson(
        json['enemyModifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      scaleChanceWithMasteryPool:
          json['scaleChanceWithMasteryPool'] as bool? ?? false,
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
      realms: {
        for (final id in json['realms'] as List<dynamic>? ?? const [])
          Realm.fromJsonField(id, namespace: namespace),
      },
    );
  }

  /// The realms whose actions can find this pet; empty means any realm
  /// (Esme, Into the Abyss's Herblore pet, is found only by abyssal
  /// Herblore).
  final Set<Realm> realms;

  /// Whether an action in [realm] can find this pet
  /// (`Pet.isCorrectRealmForPetDrop`).
  bool dropsInRealm(Realm realm) => realms.isEmpty || realms.contains(realm);

  final MelvorId id;
  final String name;
  final String? media;
  final bool ignoreCompletion;

  /// Modifiers provided when this pet is unlocked.
  final ModifierDataSet modifiers;

  /// Modifiers this gives the enemy the player fights (Melvor's
  /// `enemyModifiers`), such as lowering its resistance.
  final ModifierDataSet enemyModifiers;

  /// Whether the chance to find this pet grows with the skill's mastery pool
  /// progress (Ty).
  final bool scaleChanceWithMasteryPool;

  /// Effects the player applies in combat once this pet is found
  /// (Into the Abyss: one pet's fear on hit).
  final List<EffectApplicator> combatEffects;

  /// Larry rolls ten times as often as other skill pets.
  static const larryTheLonelyLizard = MelvorId('melvorD:LarryTheLonelyLizard');

  /// Chance (0 to 1) of finding this pet from one completed skill action.
  ///
  /// [intervalSeconds] is the action's interval and [level] the skill level.
  /// Melvor's `rollForSkillPet` in pets.js gives a percentage chance of
  /// `seconds * level / 250000` (`/ 25000` for Larry), scaled by the
  /// `skillPetLocationChance` modifier ([locationChancePercent]).
  double skillChance({
    required double intervalSeconds,
    required int level,
    double locationChancePercent = 0,
  }) {
    final divisor = id == larryTheLonelyLizard ? 25000 : 250000;
    final percent =
        intervalSeconds * level / divisor * (1 + locationChancePercent / 100);
    return percent / 100;
  }
}

/// Registry of all pets in the game.
@immutable
class PetRegistry {
  PetRegistry(this.pets, {Map<MelvorId, List<MelvorId>> skillPetIds = const {}})
    : _byId = {for (final pet in pets) pet.id: pet},
      _skillPetIds = skillPetIds;

  const PetRegistry.empty()
    : pets = const [],
      _byId = const {},
      _skillPetIds = const {};

  final List<Pet> pets;
  final Map<MelvorId, Pet> _byId;

  /// Pet ids each skill can drop, keyed by skill id (the `pets` list in the
  /// skill's data, which is how shared pets like Ty reach several skills).
  final Map<MelvorId, List<MelvorId>> _skillPetIds;

  /// The pets that can drop from completing actions in the skill [skillId].
  List<Pet> petsForSkill(MelvorId skillId) => [
    for (final id in _skillPetIds[skillId] ?? const <MelvorId>[]) ?_byId[id],
  ];

  /// Returns the pet with the given [id], or throws if not found.
  Pet byId(MelvorId id) {
    final pet = _byId[id];
    if (pet == null) {
      throw StateError('Missing pet with id: $id');
    }
    return pet;
  }

  /// Returns only the pets that count toward completion.
  List<Pet> get completionPets =>
      pets.where((p) => !p.ignoreCompletion).toList();
}
