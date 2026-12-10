import 'package:meta/meta.dart';

/// A gameplay choice the player can turn on or off (Melvor's settings.js
/// `boolData`).
///
/// Defaults favour idle play, which is not always Melvor's choice:
/// Melvor stops thieving after a stun and leaves Auto Slayer off until the
/// player enables it.
enum GameplaySetting {
  /// A skill keeps running when the bank has no room for what it makes;
  /// the items that don't fit are lost (Melvor `continueIfBankFull`,
  /// default off). When off, a skill stops once an item is dropped.
  continueIfBankFull(
    label: 'Keep going when the bank is full',
    description:
        'Skills keep running and earning XP; items with no bank slot are '
        'lost.',
    defaultValue: false,
  ),

  /// Thieving starts again once a stun wears off; when off, a stun stops
  /// thieving (Melvor `continueThievingOnStun`, default off).
  continueThievingOnStun(
    label: 'Keep thieving after a stun',
    description: 'When off, a failed pickpocket stops thieving.',
    defaultValue: true,
  ),

  /// A finished dungeon or stronghold starts again; when off, combat stops
  /// after the last monster (Melvor `autoRestartDungeon`). Into the Mist
  /// never restarts.
  autoRestartDungeon(
    label: 'Restart dungeons',
    description:
        'Start a dungeon or stronghold again after clearing it. '
        'Into the Mist always stops.',
    defaultValue: true,
  ),

  /// With Auto Slayer bought, a finished slayer task rolls the next one and
  /// fights its monster (Melvor `enableAutoSlayer`, default off).
  autoSlayer(
    label: 'Auto Slayer',
    description:
        'Once bought, a finished slayer task rolls a new one and '
        'moves on to its monster.',
    defaultValue: true,
  ),

  /// With the auto-equip unlock (Cooking mastery pool), cooked food goes
  /// straight to a food slot instead of the bank (Melvor
  /// `enableAutoEquipFood`, default on).
  autoEquipFood(
    label: 'Auto-equip cooked food',
    description:
        'Once unlocked, cooked food goes to a matching or empty food slot '
        'instead of the bank.',
    defaultValue: true,
  ),

  /// With the auto-swap unlock, auto-eat moves on to the next food slot
  /// once the selected one runs out (Melvor `enableAutoSwapFood`, default
  /// on; `Player.autoEat`).
  autoSwapFood(
    label: 'Auto-swap food',
    description:
        'Once unlocked, auto-eat moves to the next food slot when the '
        'selected one runs out.',
    defaultValue: true,
  );

  const GameplaySetting({
    required this.label,
    required this.description,
    required this.defaultValue,
  });

  /// A short name to show the player.
  final String label;

  /// One line on what the setting does.
  final String description;

  /// The value a new save starts with.
  final bool defaultValue;
}

/// The player's [GameplaySetting] choices. Only values that differ from a
/// setting's default are stored, so a default can change in a later
/// version without rewriting saves.
@immutable
class GameplaySettings {
  const GameplaySettings([this._overrides = const {}]);

  factory GameplaySettings.fromJson(Map<String, dynamic> json) {
    final byName = GameplaySetting.values.asNameMap();
    return GameplaySettings({
      for (final MapEntry(:key, :value) in json.entries)
        if (byName[key] case final setting?)
          if (value != setting.defaultValue) setting: value as bool,
    });
  }

  static GameplaySettings? maybeFromJson(dynamic json) => json == null
      ? null
      : GameplaySettings.fromJson(json as Map<String, dynamic>);

  final Map<GameplaySetting, bool> _overrides;

  bool get isDefault => _overrides.isEmpty;

  /// Whether [setting] is on.
  bool operator [](GameplaySetting setting) =>
      _overrides[setting] ?? setting.defaultValue;

  /// A copy with [setting] set to [value].
  GameplaySettings withValue(GameplaySetting setting, {required bool value}) {
    final next = {..._overrides}..remove(setting);
    if (value != setting.defaultValue) next[setting] = value;
    return GameplaySettings(next);
  }

  Map<String, dynamic> toJson() => {
    for (final MapEntry(:key, :value) in _overrides.entries) key.name: value,
  };

  @override
  bool operator ==(Object other) =>
      other is GameplaySettings &&
      other._overrides.length == _overrides.length &&
      _overrides.entries.every((e) => other._overrides[e.key] == e.value);

  @override
  int get hashCode => Object.hashAllUnordered(
    _overrides.entries.map((e) => Object.hash(e.key, e.value)),
  );
}
