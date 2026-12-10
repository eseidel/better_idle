/// One Golbin Raid combat event as the effect engine sees it.
library;

import 'dart:math';

import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/effect_round.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/golbin_raid/raid_engine.dart';
import 'package:logic/src/golbin_raid/raid_state.dart';
import 'package:logic/src/state.dart';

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
    final battle = EffectBattle(
      registry: state.registries.combatEffects,
      random: random,
      state: raid.effects,
      player: player,
      monster: monster,
      playerHp: player.hp,
      monsterHp: golbinHp,
    );
    return RaidRound._(raid, player, monster, battle);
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

  /// [raid] with the effects as the event left them.
  RaidRun finish() => raid.copyWith(effects: battle.state);
}

/// The raid player, read from the run at the start of an event.
class RaidPlayerView implements CombatantView {
  RaidPlayerView(this._state, this._run)
    : modifiers = _state.raidModifiersFor(_run);

  final GlobalState _state;
  final RaidRun _run;

  /// The player's modifiers, its active effects' included.
  final RaidPlayerModifiers modifiers;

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
  num stat(String name) => combatStat(
    name,
    stats,
    maxHitpoints: maxHitpoints,
    accuracy: stats.accuracy,
    meleeEvasion: stats.meleeEvasion,
    rangedEvasion: stats.rangedEvasion,
    magicEvasion: stats.magicEvasion,
  );

  @override
  num level(String skill) =>
      _state.raidPlayerLevels(_run.wave).byMelvorName(skill);

  @override
  num get resistance => stats.damageReduction * 100;

  @override
  num applyDamageModifiers(num damage) =>
      damage * (1 + modifiers.damageDealt / 100);
}

/// A golbin with its passives and active effects, read from the run at the
/// start of an event.
class GolbinView implements CombatantView {
  GolbinView(this._state, this._run, this.golbin)
    : modifiers = _state.golbinModifiers(_run, golbin);

  final GlobalState _state;
  final RaidRun _run;
  final Golbin golbin;

  /// Modifiers from the golbin's passives and its active effects.
  final MonsterModifiers modifiers;

  late final MonsterCombatStats stats = _state.golbinStats(_run, golbin);

  @override
  late final int maxHitpoints = _state.golbinMaxHp(_run, golbin);

  @override
  bool get isBoss => golbin.isBoss;

  @override
  bool get isImmuneToOpponent => false;

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) =>
      modifiers(name, effectGroups: effectGroups.isEmpty ? null : effectGroups);

  @override
  num stat(String name) => combatStat(
    name,
    stats,
    maxHitpoints: maxHitpoints,
    accuracy: stats.accuracy,
    meleeEvasion: stats.meleeEvasion,
    rangedEvasion: stats.rangedEvasion,
    magicEvasion: stats.magicEvasion,
  );

  @override
  num level(String skill) => golbin.levels.byMelvorName(skill);

  @override
  num get resistance => stats.damageReduction * 100;

  @override
  num applyDamageModifiers(num damage) =>
      damage * (1 + modifiers('damageDealt') / 100);
}
