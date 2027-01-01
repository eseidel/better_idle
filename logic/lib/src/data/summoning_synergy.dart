import 'package:logic/src/data/actions.dart'
    show Masterable, Skill, SkillAction;
import 'package:logic/src/data/cartography.dart'
    show MapUpgradeAction, PaperRecipe, SurveyAction;
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/items.dart' 
    show ConsumesOn, ConsumesOnType, Item;
import 'package:logic/src/data/melvor_data.dart' show SkillDataEntry;
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/mining.dart';
import 'package:logic/src/json.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// The synergy trigger raised when an action of [skill] completes, or null
/// when the skill has none.
ConsumesOnType? consumesOnTypeForSkill(Skill skill) => switch (skill) {
  Skill.woodcutting => ConsumesOnType.woodcuttingAction,
  Skill.fishing => ConsumesOnType.fishingAction,
  Skill.firemaking => ConsumesOnType.firemakingAction,
  Skill.cooking => ConsumesOnType.cookingAction,
  Skill.mining => ConsumesOnType.miningAction,
  Skill.smithing => ConsumesOnType.smithingAction,
  Skill.thieving => ConsumesOnType.thievingAction,
  Skill.fletching => ConsumesOnType.fletchingAction,
  Skill.crafting => ConsumesOnType.craftingAction,
  Skill.herblore => ConsumesOnType.herbloreAction,
  Skill.runecrafting => ConsumesOnType.runecraftingAction,
  Skill.agility => ConsumesOnType.agilityAction,
  Skill.summoning => ConsumesOnType.summoningAction,
  Skill.astrology => ConsumesOnType.astrologyAction,
  Skill.farming => ConsumesOnType.farmingPlantAction,
  Skill.harvesting => ConsumesOnType.harvestingAction,
  Skill.altMagic => ConsumesOnType.altMagicAction,
  Skill.archaeology => ConsumesOnType.archaeologyAction,
  _ => null,
};

/// Whether [item] has charges that [skill]'s actions spend, as Thieving
/// Gloves' are by pickpocketing.
bool spendsChargesIn(Item item, Skill skill) {
  final event = consumesOnTypeForSkill(skill);
  return event != null &&
      item.consumesChargesOn.any((entry) => entry.type == event);
}

/// The event raised when [action] completes: Cartography's actions each
/// raise their own, other skills [consumesOnTypeForSkill].
ConsumesOnType? consumesOnTypeForAction(SkillAction action) => switch (action) {
  PaperRecipe() => ConsumesOnType.cartographyPaperMaking,
  MapUpgradeAction() => ConsumesOnType.cartographyMapUpgrade,
  SurveyAction() => ConsumesOnType.cartographySurvey,
  _ => consumesOnTypeForSkill(action.skill),
};

/// A synergy between two summoning familiars.
///
/// Synergies provide additional modifiers when both familiars are equipped
/// in summon slots 1 and 2. The player must have mark level 3 for both
/// familiars to activate the synergy.
@immutable
class SummoningSynergy {
  const SummoningSynergy({
    required this.summonIds,
    required this.modifiers,
    this.enemyModifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const [],
    this.consumesOn = const [],
    this.combatEffects = const [],
  });

  factory SummoningSynergy.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final summonIdsJson = json['summonIDs'] as List<dynamic>;
    final summonIds = summonIdsJson
        .map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

    final modifiersJson = json['modifiers'] as Map<String, dynamic>? ?? {};
    final modifiers = ModifierDataSet.fromJson(
      modifiersJson,
      namespace: namespace,
    );

    final conditionalModifiers =
        maybeList<ConditionalModifier>(
          json['conditionalModifiers'],
          (e) => ConditionalModifier.fromJson(e, namespace: namespace),
        ) ??
        const <ConditionalModifier>[];

    // Expansion synergies also consume on events this game does not raise
    // yet (e.g. PlayerHitpointRegeneration); those entries are skipped.
    // TODO(eseidel): Consume synergy charges on expansion events (#294).
    final consumesOnJson = json['consumesOn'] as List<dynamic>? ?? [];
    final consumesOn = consumesOnJson
        .cast<Map<String, dynamic>>()
        .where((e) => ConsumesOnType.fromJson(e['type'] as String) != null)
        .map((e) => ConsumesOn.fromJson(e, namespace: namespace))
        .toList();

    return SummoningSynergy(
      summonIds: summonIds,
      modifiers: modifiers,
      enemyModifiers: ModifierDataSet.fromJson(
        json['enemyModifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      conditionalModifiers: conditionalModifiers,
      consumesOn: consumesOn,
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
    );
  }

  /// The two summon IDs that form this synergy.
  /// These are recipe IDs (e.g., "melvorF:GolbinThief"), not product IDs.
  final List<MelvorId> summonIds;

  /// The modifiers provided when this synergy is active.
  final ModifierDataSet modifiers;

  /// Modifiers this gives the enemy the player fights (Melvor's
  /// `enemyModifiers`), such as lowering its resistance.
  final ModifierDataSet enemyModifiers;

  /// Conditional modifiers that apply when their conditions are met.
  final List<ConditionalModifier> conditionalModifiers;

  /// When synergy charges are consumed. Each entry describes an action
  /// context (skill or combat) and optional narrowing conditions.
  final List<ConsumesOn> consumesOn;

  /// Effects the synergy may apply in combat while active, such as the
  /// Dragon and Ranger's burn.
  final List<EffectApplicator> combatEffects;

  /// Whether this synergy applies to the given [type].
  bool appliesTo(ConsumesOnType type) => consumesOn.any((e) => e.type == type);

  /// Whether this synergy's modifiers are active while [action] runs: one of
  /// its triggers is the action's skill and admits the action.
  bool appliesToAction(SkillAction action) {
    final type = consumesOnTypeForAction(action);
    if (type == null) return false;
    return consumesOn.any((e) => e.type == type && e.admitsAction(action));
  }

  /// Returns true if the given pair of summon IDs matches this synergy.
  /// Order doesn't matter - (A, B) matches synergy [A, B] or [B, A].
  bool matches(MelvorId summon1, MelvorId summon2) {
    if (summonIds.length != 2) return false;
    return (summonIds[0] == summon1 && summonIds[1] == summon2) ||
        (summonIds[0] == summon2 && summonIds[1] == summon1);
  }
}

/// Registry for summoning synergies.
@immutable
class SummoningSynergyRegistry {
  const SummoningSynergyRegistry(List<SummoningSynergy> synergies)
    : _synergies = synergies;

  final List<SummoningSynergy> _synergies;

  /// All registered synergies.
  List<SummoningSynergy> get all => _synergies;

  /// Finds a synergy for the given pair of summon IDs.
  /// Returns null if no synergy exists for this pair.
  SummoningSynergy? findSynergy(MelvorId summon1, MelvorId summon2) {
    for (final synergy in _synergies) {
      if (synergy.matches(summon1, summon2)) {
        return synergy;
      }
    }
    return null;
  }
}

/// Parses summoning synergies from skill data entries.
SummoningSynergyRegistry parseSummoningSynergies(
  List<SkillDataEntry>? entries,
) {
  if (entries == null) return const SummoningSynergyRegistry([]);

  final synergies = <SummoningSynergy>[];
  for (final entry in entries) {
    final synergiesJson = entry.data['synergies'] as List<dynamic>?;
    if (synergiesJson != null) {
      synergies.addAll(
        synergiesJson.map(
          (json) => SummoningSynergy.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }
  return SummoningSynergyRegistry(synergies);
}

/// Matching a [ConsumesOn] entry against the action that raised the event.
extension ConsumesOnAction on ConsumesOn {
  /// [ConsumesOn.admits] for [action].
  bool admitsAction(Masterable action) =>
      _admitsGems(action) &&
      admits(
        actionId: action.id.localId,
        categoryId: action.categoryId,
        realm: action.placement.realm.id,
      );

  /// [ConsumesOn.firesFor] for [action].
  bool firesForAction(
    ConsumesOnType trigger,
    Masterable action, {
    required bool wasSuccessful,
    bool foundArtefact = false,
  }) =>
      _admitsGems(action) &&
      firesFor(
        trigger,
        wasSuccessful: wasSuccessful,
        actionId: action.id.localId,
        categoryId: action.categoryId,
        realm: action.placement.realm.id,
        foundArtefact: foundArtefact,
      );

  /// Whether [actionGivesGems] admits [action]: Gem Gloves are spent only on
  /// rocks that can give gems.
  bool _admitsGems(Masterable action) =>
      actionGivesGems == null ||
      actionGivesGems == (action is MiningAction && action.giveGems);
}
