import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/effect_engine.dart' show CombatantView;
import 'package:logic/testing.dart';

/// Standard registries for tests. Must call [loadTestRegistries] first.
late Registries testRegistries;

/// A stub ModifierProvider for testing that returns values from a Map.
/// Use this when you need to test code that takes a ModifierProvider
/// but don't need the full modifier resolution logic.
class StubModifierProvider with ModifierAccessors {
  StubModifierProvider([this.values = const {}]);

  /// Modifier values by name. Access is not scope-aware.
  final Map<String, num> values;

  @override
  num getModifier(
    String name, {
    MelvorId? skillId,
    MelvorId? actionId,
    MelvorId? itemId,
    MelvorId? categoryId,
    MelvorId? currencyId,
    Set<MelvorId>? subcategoryIds,
  }) {
    return values[name] ?? 0;
  }
}

/// Gear worn in the ring slot that grants the modifier [name] with [value],
/// within [scope]. Use it to drive a modifier through the real modifier
/// resolution of a [GlobalState] (`GlobalState.test(equipment: ...)`).
Equipment ringWithModifier(
  String name,
  num value, {
  ModifierScope scope = const ModifierScope(),
}) => ringWithModifiers([
  ModifierData(
    name: name,
    entries: [ModifierEntry(value: value, scope: scope)],
  ),
]);

/// Gear worn in the ring slot that grants every one of [modifiers], like
/// [ringWithModifier] for several at once.
Equipment ringWithModifiers(List<ModifierData> modifiers) {
  final name = modifiers.map((m) => m.name).join('_');
  final item = Item(
    id: MelvorId('test:${name}_ring'),
    name: '$name ring',
    itemType: 'Equipment',
    sellsFor: 1,
    validSlots: const [EquipmentSlot.ring],
    modifiers: ModifierDataSet(modifiers),
  );
  return const Equipment.empty().equipGear(item, EquipmentSlot.ring).$1;
}

/// A ring granting woodcuttingXPAddedAsFiremakingXP [share], plus [wcXp]
/// percent skillXP scoped to Woodcutting and [fmXp] to Firemaking.
Equipment woodcuttingToFiremakingRing({
  required int share,
  int wcXp = 0,
  int fmXp = 0,
}) => ringWithModifiers([
  ModifierData(
    name: 'woodcuttingXPAddedAsFiremakingXP',
    entries: [ModifierEntry(value: share, scope: const ModifierScope())],
  ),
  ModifierData(
    name: 'skillXP',
    entries: [
      ModifierEntry(
        value: wcXp,
        scope: ModifierScope(skillId: Skill.woodcutting.id),
      ),
      ModifierEntry(
        value: fmXp,
        scope: ModifierScope(skillId: Skill.firemaking.id),
      ),
    ],
  ),
]);

/// Creates a test compost item with the given compost value and optional
/// harvest bonus. Use this when tests need to create PlotState with compost.
Item testCompost({required int compostValue, int harvestBonus = 0}) {
  return Item.test(
    'Test Compost $compostValue',
    gp: 100,
    compostValue: compostValue,
    harvestBonus: harvestBonus,
  );
}

/// Loads the test registries. Call this in setUpAll().
///
/// Offline on purpose: tests read the cache but never populate it, so they
/// cannot race each other over the network. Run `dart run tool/warm_cache.dart`
/// first; a cold cache fails every run with that instruction rather than
/// failing some runs.
Future<void> loadTestRegistries() async {
  testRegistries = await loadCachedRegistries();
}

/// Shorthand accessors for test registries.
ItemRegistry get testItems => testRegistries.items;
DropsRegistry get testDrops => testRegistries.drops;
EquipmentSlotRegistry get testSlots => testRegistries.equipmentSlots;
List<FishingArea> get testFishingAreas => testRegistries.fishingAreas;
MasteryBonusRegistry get testMasteryBonuses => testRegistries.masteryBonuses;

/// Get the index of an equipment slot in the enum. Used for death penalty tests
/// that need to mock a specific slot being rolled.
int slotIndex(EquipmentSlot slot) => EquipmentSlot.values.indexOf(slot);

/// Extension providing convenience methods for looking up actions by name.
/// These avoid needing to construct ActionIds in tests.
extension RegistriesTestHelpers on Registries {
  Action _bySkillAndName(Skill skill, String name) {
    final matches = allActions.where(
      (action) => action.id.skillId == skill.id && action.name == name,
    );
    if (matches.isEmpty) {
      final available = allActions
          .where((a) => a.id.skillId == skill.id)
          .map((a) => a.name)
          .join(', ');
      throw StateError(
        'Missing action with skill: $skill and name: $name. '
        'Available: $available',
      );
    }
    return matches.first;
  }

  SkillAction woodcuttingAction(String name) =>
      _bySkillAndName(Skill.woodcutting, name) as SkillAction;

  MiningAction miningAction(String name) =>
      _bySkillAndName(Skill.mining, name) as MiningAction;

  SkillAction firemakingAction(String name) =>
      _bySkillAndName(Skill.firemaking, name) as SkillAction;

  SkillAction fishingAction(String name) =>
      _bySkillAndName(Skill.fishing, name) as SkillAction;

  CombatAction combatAction(String name) =>
      _bySkillAndName(Skill.combat, name) as CombatAction;

  ThievingAction thievingAction(String name) =>
      _bySkillAndName(Skill.thieving, name) as ThievingAction;

  SkillAction smithingAction(String name) =>
      _bySkillAndName(Skill.smithing, name) as SkillAction;

  HerbloreAction herbloreAction(String name) =>
      _bySkillAndName(Skill.herblore, name) as HerbloreAction;

  AgilityObstacle agilityObstacle(String name) =>
      _bySkillAndName(Skill.agility, name) as AgilityObstacle;

  RunecraftingAction runecraftingAction(String name) =>
      _bySkillAndName(Skill.runecrafting, name) as RunecraftingAction;

  SkillAction craftingAction(String name) =>
      _bySkillAndName(Skill.crafting, name) as SkillAction;

  SkillAction fletchingAction(String name) =>
      _bySkillAndName(Skill.fletching, name) as SkillAction;

  CookingAction cookingAction(String name) =>
      _bySkillAndName(Skill.cooking, name) as CookingAction;
}

/// Extension providing a short helper for the common test pattern of
/// creating a ModifierProvider with no condition context or consumesOn.
extension GlobalStateTestHelpers on GlobalState {
  /// Creates a ModifierProvider for [action] with empty condition context
  /// and no consumesOn type (synergies won't activate).
  ModifierProvider testModifiersFor(SkillAction action) =>
      createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );
}

/// A [Random] whose doubles are always [value], to force a roll one way.
/// Its ints are 0 and its bools false.
class FixedRandom implements Random {
  FixedRandom(this.value);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

/// Test-only shortcuts on [GlobalState].
extension AgilityTestState on GlobalState {
  /// Puts [obstacle] in its slot without paying for it or checking its
  /// requirements, for tests about what a built obstacle does.
  ///
  /// Only obstacles built without a gap from the first slot are active, so
  /// any empty earlier slot gets the first obstacle that has no modifiers,
  /// or failing that the first, of its category.
  GlobalState withObstacleBuilt(AgilityObstacle obstacle) {
    final realm = obstacle.placement.realm;
    var course = agility;
    for (var slot = 0; slot < obstacle.category; slot++) {
      if (course.course(realm).hasObstacle(slot)) continue;
      final options = registries.agility.obstaclesForSlot(slot, realm);
      final filler = options.firstWhere(
        (o) => o.modifiers.modifiers.isEmpty,
        orElse: () => options.first,
      );
      course = course.withObstacle(realm, slot, filler.id);
    }
    return copyWith(
      agility: course.withObstacle(realm, obstacle.category, obstacle.id),
    );
  }
}

/// A combatant with 1000 max HP and no modifiers, stats or resistance, for
/// driving an `EffectBattle` directly.
class NullCombatantView implements CombatantView {
  const NullCombatantView();
  @override
  int get maxHitpoints => 1000;
  @override
  bool get isBoss => false;
  @override
  bool get isImmuneToOpponent => false;
  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) => 0;
  @override
  num stat(String name) => 0;
  @override
  num level(String skill) => 1;
  @override
  num abyssalLevel(String skill) => 0;
  @override
  num get resistance => 0;
  @override
  num applyDamageModifiers(num damage) => damage;
}

/// [base] with a bare weapon of [style]'s combat type: no stats, no ammo.
/// The equipped weapon decides the combat type, so a test fighting with a
/// ranged or magic style needs one. Unarmed is melee.
Equipment armedFor(
  AttackStyle style, [
  Equipment base = const Equipment.empty(),
]) {
  final type = style.combatType;
  if (type == CombatType.melee) return base;
  final weapon = Item(
    id: MelvorId('test:bare_${type.name}_weapon'),
    name: 'Bare ${type.name} weapon',
    itemType: 'Weapon',
    sellsFor: 1,
    validSlots: const [EquipmentSlot.weapon],
    attackType: AttackType.values.byName(type.name),
  );
  return base.equipGear(weapon, EquipmentSlot.weapon).$1;
}
