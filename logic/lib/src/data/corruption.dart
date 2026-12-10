import 'dart:math';

import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/melvor_data.dart' show SkillDataEntry;
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:meta/meta.dart';

/// One effect a corruption can give (`CorruptionEffectTable` rows,
/// corruption.js).
@immutable
class CorruptionRow {
  const CorruptionRow({
    required this.effectId,
    this.startsUnlocked = false,
    this.minMonsterLevel = 0,
    this.description = '',
  });

  factory CorruptionRow.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => CorruptionRow(
    effectId: MelvorId.fromJsonWithNamespace(
      json['effectID'] as String,
      defaultNamespace: namespace,
    ),
    startsUnlocked: json['startsUnlocked'] as bool? ?? false,
    minMonsterLevel: json['minMonsterLevel'] as int? ?? 0,
    description: json['customDescription'] as String? ?? '',
  );

  /// The combat effect this corruption applies.
  final MelvorId effectId;

  /// Whether every player has this corruption from the start.
  final bool startsUnlocked;

  /// The lowest combat level of a monster that can roll this corruption
  /// while it is still locked.
  final int minMonsterLevel;

  /// What the corruption does, in words.
  final String description;
}

/// Into the Abyss's Corruption skill data: the corruptions monsters and
/// the player can get, the applicators that count toward them, and what
/// unlocks the skill.
@immutable
class CorruptionData {
  CorruptionData({
    this.rows = const [],
    this.unlockRequirements = const [],
    EffectApplicator? enemyApplicator,
    EffectApplicator? playerApplicator,
  }) : lockedSkillApplicators = List.unmodifiable([?enemyApplicator]),
       unlockedSkillApplicators = List.unmodifiable([
         ?enemyApplicator,
         ?playerApplicator,
       ]);

  /// Parses the Corruption skill's `skillData` entries; empty without them.
  factory CorruptionData.fromSkillData(Iterable<SkillDataEntry> entries) {
    final rows = <CorruptionRow>[];
    final requirements = <ShopRequirement>[];
    EffectApplicator? enemy;
    EffectApplicator? player;
    for (final SkillDataEntry(:namespace, :data) in entries) {
      for (final row in data['corruptionEffects'] as List<dynamic>? ?? []) {
        rows.add(
          CorruptionRow.fromJson(
            row as Map<String, dynamic>,
            namespace: namespace,
          ),
        );
      }
      requirements.addAll(
        ShopRequirement.parseEntryRequirements(
          data['unlockRequirements'] as List<dynamic>?,
          namespace: namespace,
        ),
      );
      EffectApplicator? applicator(String key) => switch (data[key]) {
        final Map<String, dynamic> json => EffectApplicator.fromJson(
          json,
          namespace: namespace,
        ),
        _ => null,
      };
      enemy = applicator('enemyApplicator') ?? enemy;
      player = applicator('playerApplicator') ?? player;
    }
    return CorruptionData(
      rows: rows,
      unlockRequirements: requirements,
      enemyApplicator: enemy,
      playerApplicator: player,
    );
  }

  static final CorruptionData empty = CorruptionData();

  /// Every corruption, in data order.
  final List<CorruptionRow> rows;

  /// What unlocks the Corruption skill (completing Into the Abyss).
  final List<ShopRequirement> unlockRequirements;

  /// The applicators the player holds before unlocking Corruption: the one
  /// that lets monsters with a Corruption level corrupt themselves
  /// (`Corruption.enemyApplicator`).
  final List<EffectApplicator> lockedSkillApplicators;

  /// The applicators the player holds with Corruption unlocked: the
  /// monsters' and the player's own (`Corruption.addProvidedStats`).
  final List<EffectApplicator> unlockedSkillApplicators;

  /// The row for [effectId], or null when it is no corruption.
  CorruptionRow? rowFor(MelvorId effectId) {
    for (final row in rows) {
      if (row.effectId == effectId) return row;
    }
    return null;
  }

  /// Whether [row] is unlocked for a player who has unlocked [unlocked].
  bool isUnlocked(CorruptionRow row, Set<MelvorId> unlocked) =>
      row.startsUnlocked || unlocked.contains(row.effectId);

  /// The effects of [count] corruptions, all different
  /// (`CorruptionEffectTable.getApplicators`).
  ///
  /// A monster (with its [monsterLevel]) gets each one from the locked
  /// corruptions its level allows with a 20% chance, and otherwise from
  /// the unlocked ones; the player ([monsterLevel] null) only from the
  /// unlocked ones. Fewer come back when there aren't enough to choose
  /// from.
  List<MelvorId> draw(
    int count, {
    required Set<MelvorId> unlocked,
    required Random random,
    int? monsterLevel,
  }) {
    final open = [
      for (final row in rows)
        if (isUnlocked(row, unlocked)) row,
    ];
    final locked = [
      for (final row in rows)
        if (!isUnlocked(row, unlocked)) row,
    ];
    var newCount = 0;
    final chosen = <CorruptionRow>[];
    if (monsterLevel != null && locked.isNotEmpty) {
      for (var i = 0; i < count; i++) {
        if (random.nextDouble() * 100 < newCorruptionChance) newCount++;
      }
      if (newCount > 0) {
        final eligible = [
          for (final row in locked)
            if (row.minMonsterLevel <= monsterLevel) row,
        ]..shuffle(random);
        newCount = min(newCount, eligible.length);
        chosen.addAll(eligible.take(newCount));
      }
    }
    open.shuffle(random);
    chosen.addAll(open.take(min(count - newCount, open.length)));
    return [for (final row in chosen) row.effectId];
  }

  /// The percent chance each corruption a monster gets is a new one
  /// (`CorruptionEffectTable.NEW_EFFECT_CHANCE`).
  static const newCorruptionChance = 20;
}
