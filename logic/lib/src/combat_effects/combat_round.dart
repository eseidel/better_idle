/// Connects the combat loop to the effect engine for one combat event.
library;

import 'dart:math';

import 'package:logic/src/activity/active_activity.dart';
import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/effect_round.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/combat_magic.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/consume_ticks.dart' show payCombatCurrencies;
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/summoning_synergy.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/tick.dart';

/// One event of the combat loop (an attack, an effect timer, a spawn) as
/// the effect engine sees it.
///
/// The loop keeps the monster's hitpoints in a local and the player's in
/// [StateUpdateBuilder.state]; every hook here syncs both into the battle,
/// runs the effects, and writes the player's back. Effects read stats from
/// the state at the start of the event; changes they make show from the
/// next event on.
class CombatRound extends EffectRound {
  factory CombatRound(
    StateUpdateBuilder builder,
    CombatAction action,
    CombatEffectsState effects, {
    required int monsterHp,
    required Random random,
    int monsterBarrier = 0,
    AttackType? rolledAttackType,
  }) {
    final state = builder.state;
    final areaPassives = state.enemyAreaPassives(action);
    final passives = areaPassives.isEmpty
        ? action.passives
        : [...action.passives, ...areaPassives];
    final registry = builder.registries.combatEffects;
    final player = PlayerCombatant.facing(
      state,
      action,
      enemyHp: monsterHp,
      rolledAttackType: rolledAttackType,
      enemyBarrier: monsterBarrier,
    );
    final damageTypes = builder.registries.damageTypes;
    final playerDamageType = state.playerDamageType;
    final monster = MonsterCombatant(
      action,
      numberMultiplier: state.numberMultiplier,
      MonsterModifiers(
        passives,
        effects: EffectContributions.of(effects.monster, registry),
        fromPlayer: state.enemyModifiers(player.conditionContext),
        damageType: action.damageType,
      ),
      areaPassives: areaPassives,
      opponentType: state.attackStyle.combatType,
      rolledAttackType: rolledAttackType,
      against: damageTypes[playerDamageType],
      immuneToOpponentDamage: damageTypes.isImmune(
        defender: action.damageType,
        attacker: playerDamageType,
      ),
    );
    final battle = EffectBattle(
      registry: registry,
      random: random,
      state: effects,
      player: player,
      monster: monster,
      playerHp: _hpOf(state, player),
      monsterHp: monsterHp,
      monsterBarrier: monsterBarrier,
      numberMultiplier: state.numberMultiplier,
      conditionHolds: (holder, condition) => switch (holder) {
        CombatSide.player => player.conditionContext.evaluate(condition),
        CombatSide.monster => player.conditionContext.mirrored.evaluate(
          condition,
        ),
      },
      onDamage: (damage) => _onEffectDamage(builder, player, damage),
      drawCorruptions: (side, count, random) =>
          state.drawCorruptions(side, count, random, monster: action),
    );
    return CombatRound._(
      builder,
      action,
      player,
      monster,
      battle,
      passives: passives,
      effects: effects,
      registry: registry,
      monsterBarrier: monsterBarrier,
    );
  }

  CombatRound._(
    this.builder,
    this.action,
    this.player,
    this.monster,
    this.battle, {
    required List<CombatPassive> passives,
    required CombatEffectsState effects,
    required CombatEffectRegistry registry,
    required super.monsterBarrier,
  }) : super(
         playerApplicators: playerApplicatorsOf(builder.state),
         monsterPassives: passives,
         monsterApplicators: action.combatEffects,
         playerEffects: EffectContributions.of(effects.player, registry),
         monsterEffects: monster.modifiers.effects,
         hasEffects: !effects.isEmpty,
       );

  final StateUpdateBuilder builder;
  final CombatAction action;
  final PlayerCombatant player;
  final MonsterCombatant monster;

  @override
  final EffectBattle battle;

  /// The combat triangle between the player's attack style and the
  /// monster's attack type in this fight. Neither changes within an
  /// event, so the player's attack, the monster's and the familiars'
  /// share one lookup.
  late final CombatTriangleModifiers triangle = builder.state.combatTriangle(
    builder.state.attackStyle.combatType,
    monster.attackType,
  );

  /// [attacker]'s damage modifier against this monster, in percent
  /// (Character.getDamageModifiers): damageDealtToAllMonsters,
  /// damageDealtToBosses, damageDealtToSlayerTasks,
  /// damageDealtToMonstersInArea and the monster's damage type, plus the
  /// monster's damageTaken (a stun's +30%).
  num playerDamageModifier(PlayerCombatant attacker) =>
      attacker.modifiers.targetDamageModifier(
        isBoss: action.isBoss,
        isFightingSlayerTask: attacker.conditionContext.isFightingSlayerTask,
        areaCategoryId: builder.state.fightAreaCategoryId,
        targetDamageType: action.damageType,
      ) +
      monster.modifier('damageTaken');

  /// The last merge onto each modifier table's applicators.
  static final _withLiveSources = Expando<_PlayerApplicators>();

  /// The player's applicators (Player.computeEffectApplicators), merged:
  /// [state]'s gear, item synergies and found pets (from the modifier
  /// table), plus the summoning synergy, the attack spell when attacking
  /// with magic, the active aura, the active prayers and the combat
  /// potion while it is in effect (PotionManager's provided stats; only
  /// combat potions carry effects), and the Corruption skill's
  /// applicators.
  ///
  /// Reused while those sources are the same objects, so an attack costs
  /// a few lookups, not a merge. Food, attack styles and game modes also
  /// carry applicators in Melvor, but no data gives them any.
  static List<MergedApplicator> playerApplicatorsOf(GlobalState state) {
    final table = state.modifierTable.applicators;
    final sources = _PlayerApplicators(
      table,
      state.getActiveSynergy(),
      state.castsAttackSpells ? state.attackSpell : null,
      state.activeAura,
      state.prayer.active,
      state.registries.prayers,
      state.activePotionForSkill(Skill.combat.id),
      state.corruptionApplicators,
    );
    final cached = _withLiveSources[table];
    if (cached != null && cached.sameSources(sources)) return cached.merged;
    _withLiveSources[table] = sources;
    return sources.merged;
  }

  /// [state], whose gear has just changed, with the fight in progress
  /// responding to the change ([EffectRound.gearChanged]). Unchanged when
  /// no monster is being fought.
  static GlobalState afterGearChange(GlobalState state, Random random) {
    final activity = state.activeActivity;
    if (activity is! CombatActivity) return state;
    final combat = activity.progress;
    if (combat.isSpawning) return state;
    final action = state.registries.combat.monsterById(
      activity.context.currentMonsterId,
    );
    final builder = StateUpdateBuilder(state);
    final round = CombatRound(
      builder,
      action,
      combat.effects,
      monsterHp: combat.monsterHp,
      monsterBarrier: combat.monsterBarrier,
      random: random,
      rolledAttackType: combat.rolledAttackType,
    );
    final worn = {for (final item in state.equipment.gearSlots.values) item.id};
    final monsterHp = round.gearChanged(combat.monsterHp, worn.contains);
    final effects = round.battle.state;
    if (identical(effects, combat.effects) &&
        monsterHp == combat.monsterHp &&
        round.monsterBarrier == combat.monsterBarrier &&
        identical(builder.state, state)) {
      return state;
    }
    builder.updateCombatProgress(
      combat.copyWith(
        monsterHp: monsterHp,
        monsterBarrier: round.monsterBarrier,
        effects: effects,
      ),
    );
    return builder.build();
  }

  /// The player's side of one instance of effect damage: prayer points
  /// for damage taken (Player.damage), and currency for poison the
  /// player's effects dealt (the DamageCharacter behavior in
  /// combatEffects.js: `currencyGainPerPoisonDamage` percent of the
  /// displayed damage, for Poison and DeadlyPoison).
  static void _onEffectDamage(
    StateUpdateBuilder builder,
    PlayerCombatant player,
    EffectDamage damage,
  ) {
    if (damage.holder == CombatSide.player) {
      builder.addPrayerPoints(
        CombatCalculator.prayerPointsForDamageTaken(
          damage.amount,
          player.modifier('damageTakenAddedAsPrayerPoints'),
          numberMultiplier: player.state.numberMultiplier,
        ),
      );
    }
    if (damage.source == CombatSide.player &&
        (damage.damageType == 'Poison' ||
            damage.damageType == 'DeadlyPoison')) {
      const name = 'currencyGainPerPoisonDamage';
      final modifiers = player.modifiers;
      if (modifiers.anyCurrencyModifier(name) == 0) return;
      payCombatCurrencies(
        builder,
        modifiers,
        (currency) =>
            damage.dealt /
            player.state.numberMultiplier *
            modifiers.currencyModifier(name, currency) /
            100,
      );
    }
  }

  static int _hpOf(GlobalState state, PlayerCombatant player) {
    final max = player.maxHitpoints;
    return (max - state.health.lostHp).clamp(0, max);
  }

  @override
  int get playerHp => _hpOf(builder.state, player);

  @override
  set playerHp(int hp) {
    final change = hp - playerHp;
    final health = builder.state.health;
    builder.setHealth(
      change < 0 ? health.takeDamage(-change) : health.heal(change),
    );
  }

  /// Ticks of a full attack interval for [side], with its current stats.
  Tick attackTicks(CombatSide side) => attackIntervalTicks(switch (side) {
    CombatSide.player => player.stats.attackSpeed,
    CombatSide.monster => monster.stats.attackSpeed,
  });

  /// The player casts [curse] on the monster as an attack starts
  /// (Player.castCurseSpell): unless the monster already has its effect or
  /// can't take it, [payRunes] pays for the cast and, when it could, the
  /// effect lands.
  int castCurse(
    int monsterHp,
    CurseSpell curse, {
    required bool Function() payRunes,
  }) => run(monsterHp, always: true, (battle) {
    const monster = CombatSide.monster;
    final effect = battle.registry.effect(curse.effectId);
    if (battle.hasEffect(monster, effect.id) ||
        battle.ignoreChance(monster, effect) >= 100) {
      return;
    }
    if (!payRunes()) return;
    // A barrier stops the curse after its runes are paid
    // (processEffectApplicator).
    if (battle.barrier(monster) > 0) return;
    battle.applyEffect(
      effect,
      to: monster,
      by: CombatSide.player,
      source: (kind: EffectSourceKind.attack, damageDealt: 0, damageTaken: 0),
    );
  });
}

/// The player's applicator sources that live outside the modifier table,
/// and the table's applicators merged with theirs.
class _PlayerApplicators {
  _PlayerApplicators(
    this.table,
    this.synergy,
    this.spell,
    this.aura,
    this.prayerIds,
    this._prayers,
    this.potion,
    this.corruption,
  );

  final List<MergedApplicator> table;
  final SummoningSynergy? synergy;
  final AttackSpell? spell;
  final AuraSpell? aura;
  final Set<MelvorId> prayerIds;
  final PrayerRegistry _prayers;
  final Item? potion;
  final List<EffectApplicator> corruption;

  late final List<MergedApplicator> merged = () {
    final extra = [
      ...?synergy?.combatEffects,
      ...?spell?.combatEffects,
      ...?aura?.combatEffects,
      for (final id in prayerIds) ...?_prayers.maybeById(id)?.combatEffects,
      ...?potion?.combatEffects,
      ...corruption,
    ];
    return extra.isEmpty
        ? table
        : MergedApplicator.mergeAll(extra, into: table);
  }();

  bool sameSources(_PlayerApplicators other) =>
      identical(synergy, other.synergy) &&
      identical(spell, other.spell) &&
      identical(aura, other.aura) &&
      identical(prayerIds, other.prayerIds) &&
      identical(potion, other.potion) &&
      identical(corruption, other.corruption);
}
