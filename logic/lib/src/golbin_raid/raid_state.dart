/// Golbin Raid's saved state: the run in progress, its own player and
/// golbin, and what outlives a run (history, crate items). Lifetime raid
/// counters live in `Statistics.raid`.
library;

import 'package:collection/collection.dart';
import 'package:logic/src/activity/active_activity.dart' show MonsterRegenState;
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/golbin_raid/raid_data.dart';
import 'package:logic/src/golbin_raid/raid_rules.dart';
import 'package:logic/src/prayer_state.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/health.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:meta/meta.dart';

/// Everything Golbin Raid keeps, apart from the main player.
@immutable
class GolbinRaidState {
  const GolbinRaidState({
    this.selectedDifficulty = RaidDifficulty.medium,
    this.history = const [],
    this.ownedCrateItems = const {},
    this.attackStyles = const {},
    this.attackSpellId,
    this.run,
  });

  factory GolbinRaidState.fromJson(
    ItemRegistry items,
    Map<String, dynamic> json,
  ) {
    final run = json['run'] as Map<String, dynamic>?;
    final styles = json['attackStyles'] as Map<String, dynamic>? ?? const {};
    final spell = json['attackSpell'] as String?;
    return GolbinRaidState(
      selectedDifficulty: RaidDifficulty.values.byName(
        json['selectedDifficulty'] as String? ?? RaidDifficulty.medium.name,
      ),
      history: [
        for (final entry in json['history'] as List<dynamic>? ?? const [])
          RaidHistoryEntry.fromJson(entry as Map<String, dynamic>),
      ],
      ownedCrateItems: {
        for (final id in json['ownedCrateItems'] as List<dynamic>? ?? const [])
          MelvorId.fromJson(id as String),
      },
      attackStyles: {
        for (final MapEntry(:key, :value) in styles.entries)
          CombatType.values.byName(key): AttackStyle.values.byName(
            value as String,
          ),
      },
      attackSpellId: spell == null ? null : MelvorId.fromJson(spell),
      run: run == null ? null : RaidRun.fromJson(items, run),
    );
  }

  static GolbinRaidState? maybeFromJson(ItemRegistry items, dynamic json) =>
      json == null
      ? null
      : GolbinRaidState.fromJson(items, json as Map<String, dynamic>);

  /// How many finished raids [history] keeps (RaidManager.recordRaidHistory).
  static const historyLength = 5;

  /// The difficulty the next raid starts on, remembered between raids.
  final RaidDifficulty selectedDifficulty;

  /// The most recent raids, oldest first.
  final List<RaidHistoryEntry> history;

  /// Golbin Crate items unlocked, which join the raid's item offers.
  final Set<MelvorId> ownedCrateItems;

  /// The raid player's chosen style for each combat type, kept across
  /// raids; unset types use the first.
  final Map<CombatType, AttackStyle> attackStyles;

  /// The raid player's chosen attack spell, kept across raids; null casts
  /// the strongest it can pay for.
  final MelvorId? attackSpellId;

  /// The raid in progress, if any.
  final RaidRun? run;

  /// The style the raid player attacks with using [type].
  AttackStyle attackStyleFor(CombatType type) =>
      attackStyles[type] ?? type.attackStyles.first;

  bool get isEmpty =>
      run == null &&
      history.isEmpty &&
      ownedCrateItems.isEmpty &&
      attackStyles.isEmpty &&
      attackSpellId == null &&
      selectedDifficulty == RaidDifficulty.medium;

  GolbinRaidState copyWith({
    RaidDifficulty? selectedDifficulty,
    List<RaidHistoryEntry>? history,
    Set<MelvorId>? ownedCrateItems,
    Map<CombatType, AttackStyle>? attackStyles,
    MelvorId? attackSpellId,
  }) => GolbinRaidState(
    selectedDifficulty: selectedDifficulty ?? this.selectedDifficulty,
    history: history ?? this.history,
    ownedCrateItems: ownedCrateItems ?? this.ownedCrateItems,
    attackStyles: attackStyles ?? this.attackStyles,
    attackSpellId: attackSpellId ?? this.attackSpellId,
    run: run,
  );

  /// This state with [run] in progress, or none when null.
  GolbinRaidState withRun(RaidRun? run) => GolbinRaidState(
    selectedDifficulty: selectedDifficulty,
    history: history,
    ownedCrateItems: ownedCrateItems,
    attackStyles: attackStyles,
    attackSpellId: attackSpellId,
    run: run,
  );

  Map<String, dynamic> toJson() => {
    'selectedDifficulty': selectedDifficulty.name,
    if (history.isNotEmpty)
      'history': [for (final entry in history) entry.toJson()],
    if (ownedCrateItems.isNotEmpty)
      'ownedCrateItems': [for (final id in ownedCrateItems) id.toJson()],
    if (attackStyles.isNotEmpty)
      'attackStyles': {
        for (final MapEntry(:key, :value) in attackStyles.entries)
          key.name: value.name,
      },
    if (attackSpellId != null) 'attackSpell': attackSpellId!.toJson(),
    if (run != null) 'run': run!.toJson(),
  };
}

/// How one finished raid went.
@immutable
class RaidHistoryEntry {
  const RaidHistoryEntry({
    required this.difficulty,
    required this.wavesCompleted,
    required this.kills,
    required this.coinsEarned,
    required this.ticks,
    required this.died,
    this.gear = const [],
  });

  factory RaidHistoryEntry.fromJson(Map<String, dynamic> json) =>
      RaidHistoryEntry(
        difficulty: RaidDifficulty.values.byName(json['difficulty'] as String),
        wavesCompleted: json['wavesCompleted'] as int,
        kills: json['kills'] as int,
        coinsEarned: json['coinsEarned'] as int,
        ticks: json['ticks'] as int,
        died: json['died'] as bool? ?? false,
        gear: [
          for (final id in json['gear'] as List<dynamic>? ?? const [])
            MelvorId.fromJson(id as String),
        ],
      );

  final RaidDifficulty difficulty;
  final int wavesCompleted;
  final int kills;
  final int coinsEarned;

  /// How long the raid ran, in ticks of raid time.
  final int ticks;

  /// Whether the raid ended in death rather than fleeing.
  final bool died;

  /// The gear worn at the end.
  final List<MelvorId> gear;

  Map<String, dynamic> toJson() => {
    'difficulty': difficulty.name,
    'wavesCompleted': wavesCompleted,
    'kills': kills,
    'coinsEarned': coinsEarned,
    'ticks': ticks,
    if (died) 'died': true,
    if (gear.isNotEmpty) 'gear': [for (final id in gear) id.toJson()],
  };
}

/// A modifier a raid pick grants to the player or to every golbin.
@immutable
class RaidModifier {
  const RaidModifier(this.name, this.value);

  factory RaidModifier.fromJson(Map<String, dynamic> json) =>
      RaidModifier(json['name'] as String, json['value'] as num);

  final String name;
  final num value;

  Map<String, dynamic> toJson() => {'name': name, 'value': value};

  @override
  bool operator ==(Object other) =>
      other is RaidModifier && other.name == name && other.value == value;

  @override
  int get hashCode => Object.hash(name, value);
}

/// One choice in a modifier pick: [modifier] goes to golbins when
/// [toGolbins], else to the player.
@immutable
class RaidModifierOffer {
  const RaidModifierOffer(this.modifier, {required this.toGolbins});

  factory RaidModifierOffer.fromJson(Map<String, dynamic> json) =>
      RaidModifierOffer(
        RaidModifier.fromJson(json['modifier'] as Map<String, dynamic>),
        toGolbins: json['toGolbins'] as bool,
      );

  final RaidModifier modifier;
  final bool toGolbins;

  Map<String, dynamic> toJson() => {
    'modifier': modifier.toJson(),
    'toGolbins': toGolbins,
  };
}

/// An item offered between waves.
@immutable
class RaidItemOffer {
  const RaidItemOffer(this.item, this.quantity, {this.altAttackIds = const []});

  factory RaidItemOffer.fromJson(
    ItemRegistry items,
    Map<String, dynamic> json,
  ) => RaidItemOffer(
    items.byId(MelvorId.fromJson(json['item'] as String)),
    json['quantity'] as int,
    altAttackIds: [
      for (final id in json['altAttacks'] as List<dynamic>? ?? const [])
        MelvorId.fromJson(id as String),
    ],
  );

  final Item item;
  final int quantity;

  /// For an alt offer, the random special attacks the item comes with in
  /// place of its own (RaidManager.equipItemCallback); rolled with the
  /// offer. Empty for a plain offer.
  final List<MelvorId> altAttackIds;

  /// Whether the item comes with random special attacks.
  bool get isAlt => altAttackIds.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'item': item.id.toJson(),
    'quantity': quantity,
    if (isAlt) 'altAttacks': [for (final id in altAttackIds) id.toJson()],
  };
}

/// One raid golbin, as rolled when it spawns (Golbin.getMonster).
@immutable
class Golbin {
  const Golbin({
    required this.name,
    required this.levels,
    required this.attackType,
    required this.isBoss,
    this.passiveIds = const [],
  });

  factory Golbin.fromJson(Map<String, dynamic> json) => Golbin(
    name: json['name'] as String,
    levels: MonsterLevels.fromJson(json['levels'] as Map<String, dynamic>),
    attackType: AttackType.values.byName(json['attackType'] as String),
    isBoss: json['isBoss'] as bool? ?? false,
    passiveIds: [
      for (final id in json['passives'] as List<dynamic>? ?? const [])
        MelvorId.fromJson(id as String),
    ],
  );

  final String name;
  final MonsterLevels levels;

  /// Melee, ranged or magic.
  final AttackType attackType;
  final bool isBoss;

  /// Combat passives the golbin rolled.
  final List<MelvorId> passiveIds;

  Map<String, dynamic> toJson() => {
    'name': name,
    'levels': levels.toJson(),
    'attackType': attackType.name,
    if (isBoss) 'isBoss': true,
    if (passiveIds.isNotEmpty)
      'passives': [for (final id in passiveIds) id.toJson()],
  };
}

/// The raid's own player: gear, food, runes, hitpoints and prayer points,
/// apart from the main player's.
@immutable
class RaidPlayer {
  const RaidPlayer({
    this.gear = const {},
    this.quiverCount = 0,
    this.food,
    this.runes = const {},
    this.health = const HealthState.full(),
    this.prayer = const PrayerState.empty(),
    this.altAttacks = const {},
  });

  factory RaidPlayer.fromJson(ItemRegistry items, Map<String, dynamic> json) {
    Item item(dynamic id) => items.byId(MelvorId.fromJson(id as String));
    final food = json['food'] as Map<String, dynamic>?;
    return RaidPlayer(
      gear: {
        for (final MapEntry(:key, :value)
            in (json['gear'] as Map<String, dynamic>? ?? const {}).entries)
          EquipmentSlot.fromJson(key): item(value),
      },
      quiverCount: json['quiverCount'] as int? ?? 0,
      food: food == null
          ? null
          : ItemStack(item(food['item']), count: food['count'] as int),
      runes: {
        for (final MapEntry(:key, :value)
            in (json['runes'] as Map<String, dynamic>? ?? const {}).entries)
          MelvorId.fromJson(key): value as int,
      },
      health: HealthState.fromJson(
        json['health'] as Map<String, dynamic>? ?? const {},
      ),
      prayer:
          PrayerState.maybeFromJson(json['prayer']) ??
          const PrayerState.empty(),
      altAttacks: {
        for (final MapEntry(:key, :value)
            in (json['altAttacks'] as Map<String, dynamic>? ?? const {})
                .entries)
          EquipmentSlot.fromJson(key): [
            for (final id in value as List<dynamic>)
              MelvorId.fromJson(id as String),
          ],
      },
    );
  }

  /// Equipped gear by slot. The quiver's count is [quiverCount].
  final Map<EquipmentSlot, Item> gear;

  /// How many of the quiver item are equipped.
  final int quiverCount;

  /// The one food slot (RaidPlayer's EquippedFood(1)).
  final ItemStack? food;

  /// Runes held, by item id: the raid's whole bank.
  final Map<MelvorId, int> runes;

  final HealthState health;

  /// Prayer points and the prayers on, apart from the main player's.
  final PrayerState prayer;

  /// Slots whose item came from an alt offer, with the special attacks it
  /// attacks with in place of its own (RaidPlayer.altAttacks).
  final Map<EquipmentSlot, List<MelvorId>> altAttacks;

  /// The weapon, if any.
  Item? get weapon => gear[EquipmentSlot.weapon];

  /// The combat type the weapon attacks with; melee when unarmed.
  CombatType get combatType {
    final weapon = this.weapon;
    return switch (weapon?.attackType) {
      AttackType.ranged => CombatType.ranged,
      AttackType.magic => CombatType.magic,
      _ => CombatType.melee,
    };
  }

  /// Whether [item] is equipped in any slot.
  bool hasEquipped(Item item) => gear.values.contains(item);

  /// This player with [item] equipped in its first valid slot, replacing
  /// what was there and whatever the item's extra slots hold (a two-handed
  /// weapon takes the shield slot too). Equipping more of the equipped
  /// ammo adds to the stack (RaidPlayer.equipItem). The slot attacks
  /// with [altAttackIds] in place of the item's own specials when given.
  RaidPlayer equip(
    Item item, {
    int quantity = 1,
    EquipmentSlot? slot,
    List<MelvorId> altAttackIds = const [],
  }) {
    final target = slot ?? item.validSlots.first;
    if (target == EquipmentSlot.quiver) {
      final count = gear[target] == item ? quiverCount + quantity : quantity;
      return _copyWith(
        gear: {...gear, target: item},
        quiverCount: count,
        altAttacks: _altAttacksWith(target, altAttackIds),
      );
    }
    final freed = {target, ...item.occupiesSlots};
    final newGear = {
      for (final MapEntry(key: s, value: worn) in gear.entries)
        if (!freed.contains(s) && !worn.occupiesSlots.contains(target)) s: worn,
      target: item,
    };
    return _copyWith(
      gear: newGear,
      altAttacks: {
        for (final MapEntry(:key, :value) in altAttacks.entries)
          if (newGear.containsKey(key) && key != target) key: value,
        if (altAttackIds.isNotEmpty) target: altAttackIds,
      },
    );
  }

  Map<EquipmentSlot, List<MelvorId>> _altAttacksWith(
    EquipmentSlot slot,
    List<MelvorId> ids,
  ) => {
    for (final MapEntry(:key, :value) in altAttacks.entries)
      if (key != slot) key: value,
    if (ids.isNotEmpty) slot: ids,
  };

  /// This player with [stack] as food: added to the slot when it holds the
  /// same food, replacing it otherwise (RaidPlayer.equipFood).
  RaidPlayer withFood(ItemStack stack) {
    final current = food;
    if (current != null && current.item == stack.item) {
      return _copyWith(
        food: current.copyWith(count: current.count + stack.count),
      );
    }
    return _copyWith(food: stack);
  }

  /// This player with [count] more of rune [id].
  RaidPlayer addingRunes(MelvorId id, int count) =>
      _copyWith(runes: {...runes, id: (runes[id] ?? 0) + count});

  /// This player with [count] more of every rune already held
  /// (RaidManager.addExistingRunesCallback).
  RaidPlayer addingToEveryRune(int count) => _copyWith(
    runes: {
      for (final MapEntry(:key, :value) in runes.entries) key: value + count,
    },
  );

  /// This player without [cost]'s runes. Runes that run out are dropped.
  RaidPlayer spendingRunes(Map<MelvorId, int> cost) {
    final left = {...runes};
    for (final MapEntry(key: rune, value: count) in cost.entries) {
      final remaining = (left[rune] ?? 0) - count;
      if (remaining > 0) {
        left[rune] = remaining;
      } else {
        left.remove(rune);
      }
    }
    return _copyWith(runes: left);
  }

  /// This player with one ammo fewer; the quiver empties at zero.
  RaidPlayer spendingAmmo() {
    if (quiverCount > 1) return _copyWith(quiverCount: quiverCount - 1);
    final newGear = {...gear}..remove(EquipmentSlot.quiver);
    return _copyWith(gear: newGear, quiverCount: 0);
  }

  /// This player with [count] food eaten.
  RaidPlayer eating(int count) {
    final current = food;
    if (current == null) return this;
    if (current.count <= count) return _copyWithoutFood();
    return _copyWith(food: current.copyWith(count: current.count - count));
  }

  RaidPlayer withHealth(HealthState health) => _copyWith(health: health);

  RaidPlayer withPrayer(PrayerState prayer) => _copyWith(prayer: prayer);

  RaidPlayer _copyWithoutFood() => RaidPlayer(
    gear: gear,
    quiverCount: quiverCount,
    runes: runes,
    health: health,
    prayer: prayer,
    altAttacks: altAttacks,
  );

  RaidPlayer _copyWith({
    Map<EquipmentSlot, Item>? gear,
    int? quiverCount,
    ItemStack? food,
    Map<MelvorId, int>? runes,
    HealthState? health,
    PrayerState? prayer,
    Map<EquipmentSlot, List<MelvorId>>? altAttacks,
  }) => RaidPlayer(
    gear: gear ?? this.gear,
    quiverCount: quiverCount ?? this.quiverCount,
    food: food ?? this.food,
    runes: runes ?? this.runes,
    health: health ?? this.health,
    prayer: prayer ?? this.prayer,
    altAttacks: altAttacks ?? this.altAttacks,
  );

  Map<String, dynamic> toJson() => {
    'gear': {
      for (final MapEntry(:key, :value) in gear.entries)
        key.toJson(): value.id.toJson(),
    },
    if (quiverCount > 0) 'quiverCount': quiverCount,
    if (food != null)
      'food': {'item': food!.item.id.toJson(), 'count': food!.count},
    if (runes.isNotEmpty)
      'runes': {
        for (final MapEntry(:key, :value) in runes.entries) key.toJson(): value,
      },
    'health': health.toJson(),
    if (prayer != const PrayerState.empty()) 'prayer': prayer.toJson(),
    if (altAttacks.isNotEmpty)
      'altAttacks': {
        for (final MapEntry(:key, :value) in altAttacks.entries)
          key.toJson(): [for (final id in value) id.toJson()],
      },
  };
}

/// What a raid is doing: waiting on a choice, or fighting.
sealed class RaidPhase {
  const RaidPhase();

  static RaidPhase fromJson(ItemRegistry items, Map<String, dynamic> json) {
    switch (json['type'] as String) {
      case 'modifier':
        return RaidChoosingModifier(
          offers: [
            for (final offer in json['offers'] as List<dynamic>)
              RaidModifierOffer.fromJson(offer as Map<String, dynamic>),
          ],
          positivePicksLeft: json['positivePicksLeft'] as int,
          negativePicksLeft: json['negativePicksLeft'] as int,
        );
      case 'category':
        return const RaidChoosingCategory();
      case 'item':
        return RaidChoosingItem(
          category: RaidItemCategory.values.byName(json['category'] as String),
          offers: [
            for (final offer in json['offers'] as List<dynamic>)
              RaidItemOffer.fromJson(items, offer as Map<String, dynamic>),
          ],
          topUp: json['topUp'] as int?,
        );
      case 'spawning':
        return RaidSpawning(json['ticks'] as int);
      case 'fighting':
        return RaidFighting(
          golbin: Golbin.fromJson(json['golbin'] as Map<String, dynamic>),
          golbinHp: json['golbinHp'] as int,
          playerTicks: json['playerTicks'] as int,
          golbinTicks: json['golbinTicks'] as int,
          attacks: CombatAttacksState.maybeFromJson(json['attacks']),
          regen: MonsterRegenState.maybeFromJson(json['regen']),
        );
    }
    throw ArgumentError('Unknown raid phase: ${json['type']}');
  }

  Map<String, dynamic> toJson();
}

/// Picking one of [offers]: a positive pick while [positivePicksLeft] is
/// above zero, then negative ones (RaidManager.continueModifierSelection).
class RaidChoosingModifier extends RaidPhase {
  const RaidChoosingModifier({
    required this.offers,
    required this.positivePicksLeft,
    required this.negativePicksLeft,
  });

  final List<RaidModifierOffer> offers;

  /// Picks left after this one, counting this one if it is positive.
  final int positivePicksLeft;
  final int negativePicksLeft;

  /// Whether this pick helps the player (each offer gives the player a
  /// benefit or golbins a drawback), rather than hurting them.
  bool get isPositive => positivePicksLeft > 0;

  @override
  Map<String, dynamic> toJson() => {
    'type': 'modifier',
    'offers': [for (final offer in offers) offer.toJson()],
    'positivePicksLeft': positivePicksLeft,
    'negativePicksLeft': negativePicksLeft,
  };
}

/// Between waves: picking which kind of item to be offered.
class RaidChoosingCategory extends RaidPhase {
  const RaidChoosingCategory();

  @override
  Map<String, dynamic> toJson() => {'type': 'category'};
}

/// Picking one of [offers] from [category], or nothing.
class RaidChoosingItem extends RaidPhase {
  const RaidChoosingItem({
    required this.category,
    required this.offers,
    this.topUp,
  });

  final RaidItemCategory category;
  final List<RaidItemOffer> offers;

  /// For ammo and runes: how many to add to what is already held instead.
  final int? topUp;

  @override
  Map<String, dynamic> toJson() => {
    'type': 'item',
    'category': category.name,
    'offers': [for (final offer in offers) offer.toJson()],
    if (topUp != null) 'topUp': topUp,
  };
}

/// Waiting [ticks] for the next golbin.
class RaidSpawning extends RaidPhase {
  const RaidSpawning(this.ticks);

  final int ticks;

  @override
  Map<String, dynamic> toJson() => {'type': 'spawning', 'ticks': ticks};
}

/// Fighting [golbin], with each side's ticks until its next attack.
class RaidFighting extends RaidPhase {
  const RaidFighting({
    required this.golbin,
    required this.golbinHp,
    required this.playerTicks,
    required this.golbinTicks,
    this.attacks = CombatAttacksState.none,
    this.regen,
  });

  final Golbin golbin;
  final int golbinHp;
  final int playerTicks;
  final int golbinTicks;

  /// The special attack the player is making or made last; golbins have
  /// none.
  final CombatAttacksState attacks;

  /// The golbin's hit point regeneration (a raid golbin is an Enemy, so it
  /// regenerates like any monster).
  final MonsterRegenState? regen;

  RaidFighting copyWith({
    int? golbinHp,
    int? playerTicks,
    int? golbinTicks,
    CombatAttacksState? attacks,
    MonsterRegenState? regen,
  }) => RaidFighting(
    golbin: golbin,
    golbinHp: golbinHp ?? this.golbinHp,
    playerTicks: playerTicks ?? this.playerTicks,
    golbinTicks: golbinTicks ?? this.golbinTicks,
    attacks: attacks ?? this.attacks,
    regen: regen ?? this.regen,
  );

  @override
  Map<String, dynamic> toJson() => {
    'type': 'fighting',
    'golbin': golbin.toJson(),
    'golbinHp': golbinHp,
    'playerTicks': playerTicks,
    'golbinTicks': golbinTicks,
    'attacks': ?attacks.toJson(),
    'regen': ?regen?.toJson(),
  };
}

/// A raid in progress.
@immutable
class RaidRun {
  const RaidRun({
    required this.difficulty,
    required this.player,
    required this.phase,
    this.wave = 0,
    this.waveProgress = 0,
    this.kills = 0,
    this.ticks = 0,
    this.playerModifiers = const [],
    this.golbinModifiers = const [],
    this.effects = CombatEffectsState.none,
  });

  factory RaidRun.fromJson(ItemRegistry items, Map<String, dynamic> json) {
    List<RaidModifier> modifiers(String key) => [
      for (final m in json[key] as List<dynamic>? ?? const [])
        RaidModifier.fromJson(m as Map<String, dynamic>),
    ];
    return RaidRun(
      difficulty: RaidDifficulty.values.byName(json['difficulty'] as String),
      player: RaidPlayer.fromJson(
        items,
        json['player'] as Map<String, dynamic>,
      ),
      phase: RaidPhase.fromJson(items, json['phase'] as Map<String, dynamic>),
      wave: json['wave'] as int? ?? 0,
      waveProgress: json['waveProgress'] as int? ?? 0,
      kills: json['kills'] as int? ?? 0,
      ticks: json['ticks'] as int? ?? 0,
      playerModifiers: modifiers('playerModifiers'),
      golbinModifiers: modifiers('golbinModifiers'),
      effects: CombatEffectsState.maybeFromJson(json['effects']),
    );
  }

  final RaidDifficulty difficulty;
  final RaidPlayer player;
  final RaidPhase phase;

  /// The wave being fought, from 0; also how many waves are complete.
  final int wave;

  /// Golbins killed this wave.
  final int waveProgress;

  /// Golbins killed this raid.
  final int kills;

  /// Raid time elapsed, in ticks.
  final int ticks;

  /// Modifiers picks gave the player and every golbin.
  final List<RaidModifier> playerModifiers;
  final List<RaidModifier> golbinModifiers;

  /// The total [golbinModifiers] give modifier [name]: every golbin holds
  /// them as its own (Golbin.computeModifiers).
  num golbinPickTotal(String name) {
    num total = 0;
    for (final pick in golbinModifiers) {
      if (pick.name == name) total += pick.value;
    }
    return total;
  }

  /// Combat effects on the player and the golbin being fought. The
  /// player's carry from golbin to golbin; a golbin's die with it.
  final CombatEffectsState effects;

  /// Golbins in this wave.
  int get waveLength => RaidRules.waveLength(wave);

  /// Whether the raid is waiting on the player rather than fighting.
  bool get isChoosing =>
      phase is RaidChoosingModifier ||
      phase is RaidChoosingCategory ||
      phase is RaidChoosingItem;

  RaidRun copyWith({
    RaidPlayer? player,
    RaidPhase? phase,
    int? wave,
    int? waveProgress,
    int? kills,
    int? ticks,
    List<RaidModifier>? playerModifiers,
    List<RaidModifier>? golbinModifiers,
    CombatEffectsState? effects,
  }) => RaidRun(
    difficulty: difficulty,
    player: player ?? this.player,
    phase: phase ?? this.phase,
    wave: wave ?? this.wave,
    waveProgress: waveProgress ?? this.waveProgress,
    kills: kills ?? this.kills,
    ticks: ticks ?? this.ticks,
    playerModifiers: playerModifiers ?? this.playerModifiers,
    golbinModifiers: golbinModifiers ?? this.golbinModifiers,
    effects: effects ?? this.effects,
  );

  Map<String, dynamic> toJson() => {
    'difficulty': difficulty.name,
    'player': player.toJson(),
    'phase': phase.toJson(),
    if (wave > 0) 'wave': wave,
    if (waveProgress > 0) 'waveProgress': waveProgress,
    if (kills > 0) 'kills': kills,
    if (ticks > 0) 'ticks': ticks,
    if (playerModifiers.isNotEmpty)
      'playerModifiers': [for (final m in playerModifiers) m.toJson()],
    if (golbinModifiers.isNotEmpty)
      'golbinModifiers': [for (final m in golbinModifiers) m.toJson()],
    'effects': ?effects.toJson(),
  };

  /// The ids of the gear worn, for history.
  List<MelvorId> get gearIds =>
      player.gear.values.map((item) => item.id).toList();

  /// Whether the run's gear holds [id].
  bool wears(MelvorId id) =>
      player.gear.values.firstWhereOrNull((item) => item.id == id) != null;
}
