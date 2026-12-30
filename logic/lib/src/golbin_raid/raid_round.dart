/// One Golbin Raid combat event as the effect engine sees it.
library;

import 'dart:math';

import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/effect_round.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/golbin_raid/raid_engine.dart';
import 'package:logic/src/golbin_raid/raid_state.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';

/// A raid fight's event: the raid player against one golbin, with the
/// golbin's passives and the raid gear's applicators.
///
/// [raid] is the run as the event changes it; hooks write the player's
/// hitpoints into it, and [finish] adds the effects as they ended.
class RaidRound extends EffectRound {
  factory RaidRound(
    GlobalState state,
    RaidRun raid,
    Golbin golbin, {
    required int golbinHp,
    required Random random,
  }) {
    final player = RaidPlayerView(state, raid);
    final monster = GolbinView(state, raid, golbin);
    late final context = raidConditionContext(
      state,
      raid,
      golbin,
      playerHp: player.hp,
      playerMaxHp: player.maxHitpoints,
      golbinHp: golbinHp,
      golbinMaxHp: monster.maxHitpoints,
    );
    late final RaidRound round;
    final battle = EffectBattle(
      registry: state.registries.combatEffects,
      random: random,
      state: raid.effects,
      player: player,
      monster: monster,
      playerHp: player.hp,
      monsterHp: golbinHp,
      numberMultiplier: state.numberMultiplier,
      conditionHolds: (holder, condition) => switch (holder) {
        CombatSide.player => context.evaluate(condition),
        CombatSide.monster => context.mirrored.evaluate(condition),
      },
      onDamage: (damage) => round._onEffectDamage(damage),
    );
    return round = RaidRound._(raid, player, monster, battle);
  }

  RaidRound._(this.raid, this.player, this.golbin, this.battle)
    : super(
        playerApplicators: player.modifiers.gearApplicators,
        monsterPassives: golbin.modifiers.passives,
        playerEffects: player.modifiers.effects,
        monsterEffects: golbin.modifiers.effects,
        hasEffects: !raid.effects.isEmpty,
      );

  /// The run as this event has left it so far.
  RaidRun raid;

  final RaidPlayerView player;
  final GolbinView golbin;

  @override
  final EffectBattle battle;

  /// The raid player's damage modifier against [golbin], in percent, for
  /// a player with [modifiers] (Character.getDamageModifiers): the
  /// player's damage dealt to all monsters and to bosses, plus the
  /// golbin's damageTaken (a stun's +30%). The raid has no slayer task
  /// and no selected area (BaseManager.areaModQuery).
  num playerDamageModifier(ModifierAccessors modifiers) =>
      modifiers.targetDamageModifier(
        isBoss: golbin.isBoss,
        isFightingSlayerTask: false,
        areaCategoryId: null,
      ) +
      golbin.modifier('damageTaken');

  @override
  int get playerHp => max(0, player.maxHitpoints - raid.player.health.lostHp);

  @override
  set playerHp(int hp) {
    final change = hp - playerHp;
    final health = raid.player.health;
    raid = raid.copyWith(
      player: raid.player.withHealth(
        change < 0 ? health.takeDamage(-change) : health.heal(change),
      ),
    );
  }

  /// Player.damage for effect damage the raid player takes:
  /// `damageTakenAddedAsPrayerPoints`.
  void _onEffectDamage(EffectDamage damage) {
    if (damage.holder != CombatSide.player) return;
    final points = CombatCalculator.prayerPointsForDamageTaken(
      damage.amount,
      player.modifier('damageTakenAddedAsPrayerPoints'),
      numberMultiplier: battle.numberMultiplier,
    );
    if (points <= 0) return;
    raid = raid.copyWith(
      player: raid.player.withPrayer(raid.player.prayer.addPoints(points)),
    );
  }

  /// [raid] with the effects as the event left them.
  RaidRun finish() => raid.copyWith(effects: battle.state);
}

/// What modifier conditions read in [raid]'s fight against [golbin], at
/// the start of an event: both sides' combat types and HP, the effects
/// active, and whether the golbin is a boss. Raid fighters all deal normal
/// damage, and the raid player has no bank, potions or slayer task.
/// Conditions on the player's hit points fail when they aren't given.
ConditionContext raidConditionContext(
  GlobalState state,
  RaidRun raid,
  Golbin golbin, {
  required int? playerHp,
  required int? playerMaxHp,
  required int golbinHp,
  required int golbinMaxHp,
}) {
  int percent(int hp, int maxHp) => maxHp > 0 ? hp * 100 ~/ maxHp : 100;
  return ConditionContext(
    playerAttackType: raid.player.combatType,
    enemyAttackType: golbin.attackType.combatType,
    playerDamageType: DamageType.normal,
    enemyDamageType: DamageType.normal,
    playerHpPercent: playerHp == null || playerMaxHp == null
        ? null
        : percent(playerHp, playerMaxHp),
    enemyHpPercent: percent(golbinHp, golbinMaxHp),
    isFightingBoss: golbin.isBoss,
    activeEffectGroups: state.activeEffectGroupKeys(raid.effects),
  );
}

/// The raid player, read from the run at the start of an event.
class RaidPlayerView with CombatantStatsView {
  RaidPlayerView(this._state, this._run)
    : modifiers = _state.raidModifiersFor(_run);

  final GlobalState _state;
  final RaidRun _run;

  /// The player's modifiers, its active effects' included.
  final RaidPlayerModifiers modifiers;

  @override
  late final PlayerCombatStats stats = _state.raidPlayerStats(_run);

  @override
  late final int maxHitpoints = _state.raidPlayerMaxHp(_run);

  /// Hitpoints at the start of the event.
  int get hp => max(0, maxHitpoints - _run.player.health.lostHp);

  @override
  bool get isBoss => false;

  @override
  bool get isImmuneToOpponent => false;

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) =>
      effectGroups.isEmpty
      ? modifiers.getModifier(name)
      : modifiers.effectGroupModifier(name, effectGroups);

  @override
  num level(String skill) =>
      _state.raidPlayerLevels(_run.wave).byMelvorName(skill);

  /// The raid has no abyssal levels.
  @override
  num abyssalLevel(String skill) => 0;
}

/// A golbin with its passives and active effects, read from the run at the
/// start of an event.
class GolbinView with CombatantStatsView {
  GolbinView(this._state, this._run, this.golbin)
    : modifiers = _state.golbinModifiers(_run, golbin);

  final GlobalState _state;
  final RaidRun _run;
  final Golbin golbin;

  /// Modifiers from the golbin's passives and its active effects. The
  /// run's golbin picks add to these in [modifier].
  final MonsterModifiers modifiers;

  @override
  late final MonsterCombatStats stats = _state.golbinStats(_run, golbin);

  @override
  int get maxHitpoints => stats.maxHitpoints;

  @override
  bool get isBoss => golbin.isBoss;

  @override
  bool get isImmuneToOpponent => false;

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) =>
      effectGroups.isEmpty
      ? modifiers(name) + _run.golbinPickTotal(name)
      : modifiers(name, effectGroups: effectGroups);

  @override
  num level(String skill) => golbin.levels.byMelvorName(skill);

  @override
  num abyssalLevel(String skill) => 0;
}
