import 'dart:math';

import 'package:logic/src/ancient_relics_state.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';

/// Into the Abyss's abyssal waves: once the Abyssal Gateway stands, the town
/// spends Armour & Weaponry to hold off a wave and earns abyssal Township
/// XP, Abyssal Pieces and Abyssal Slayer Coins (Melvor township.js
/// `processAbyssalWave`).
extension TownshipAbyssalWaves on GlobalState {
  static const _gatewayId = MelvorId('melvorItA:Abyssal_Gateway');
  static const _armourWeaponryId = MelvorId('melvorItA:ArmourWeaponry');

  /// Armour & Weaponry each abyssal level adds to a wave
  /// (`abyssalWaveSize`).
  static const int waveSizePerAbyssalLevel = 10000;

  /// Whether the town can fight waves: Township has abyssal levels and the
  /// Abyssal Gateway is built (`canFightAbyssalWaves`).
  bool get canFightAbyssalWaves =>
      registries.realms.hasAbyssalLevels(Skill.town) &&
      township.totalBuildingCount(_gatewayId) > 0;

  /// The Armour & Weaponry the next wave takes, growing with the abyssal
  /// Township level; 0 while waves can't be fought.
  int get abyssalWaveSize => canFightAbyssalWaves
      ? skillState(Skill.town).abyssalLevel * waveSizePerAbyssalLevel
      : 0;

  /// Armour & Weaponry that counts against a wave: the stock scaled by
  /// health, rounded down (`getModifiedArmourWeaponryValueForAbyssalWave`).
  int get abyssalWaveDefence =>
      township.resourceAmount(_armourWeaponryId) * townshipStats.health ~/ 100;

  /// Abyssal XP for winning a wave: 100 per point of [abyssalWaveSize],
  /// raised by the town's current fortification percent
  /// (`getAbyssalXPOnWin`, which floors) and then by `abyssalSkillXP`
  /// (`Skill.modifyAbyssalXP`, which doesn't).
  double get abyssalWaveXp {
    final base =
        (abyssalWaveSize * 100 * (1 + townshipStats.currentFortification / 100))
            .floor();
    final modifier = _modifiers.abyssalSkillXP(skillId: Skill.town.id);
    return max(0, base * (1 + modifier / 100));
  }

  /// Abyssal Pieces for a wave: `abyssalWaveAPGain` percent of its size,
  /// then the currency's gain modifiers (`getAPGainFromAbyssalWave`).
  int get abyssalWaveAbyssalPieces =>
      _waveCurrency(_modifiers.abyssalWaveAPGain, Currency.abyssalPieces);

  /// Abyssal Slayer Coins for a wave: `abyssalWaveASCGain` percent of its
  /// size, then the currency's gain modifiers (`getASCGainFromAbyssalWave`).
  int get abyssalWaveAbyssalSlayerCoins =>
      _waveCurrency(_modifiers.abyssalWaveASCGain, Currency.abyssalSlayerCoins);

  /// Why the town can't fight a wave now, or null if it can
  /// (`processAbyssalWaveOnClick`).
  String? get abyssalWaveBlocker {
    if (!canFightAbyssalWaves) return 'Build the Abyssal Gateway first';
    if (abyssalWaveDefence < abyssalWaveSize) {
      return 'Not enough Armour & Weaponry to win';
    }
    return null;
  }

  /// Fights a wave: takes [abyssalWaveSize] Armour & Weaponry, grants
  /// [abyssalWaveXp], [abyssalWaveAbyssalPieces] and
  /// [abyssalWaveAbyssalSlayerCoins], and rolls once for Township's
  /// abyssal relics (`onAbyssalWaveProcessed`). Throws [StateError] when
  /// [abyssalWaveBlocker] says it can't.
  GlobalState fightAbyssalWave({required Random random}) {
    final blocker = abyssalWaveBlocker;
    if (blocker != null) throw StateError(blocker);
    final size = abyssalWaveSize;
    final xp = abyssalWaveXp;
    final pieces = abyssalWaveAbyssalPieces;
    final coins = abyssalWaveAbyssalSlayerCoins;
    final stock = township.resourceAmount(_armourWeaponryId);
    return copyWith(
          township: township.removeResource(
            _armourWeaponryId,
            min(size, stock),
          ),
        )
        .addSkillAbyssalXp(Skill.town, xp)
        .addCurrency(Currency.abyssalPieces, pieces)
        .addCurrency(Currency.abyssalSlayerCoins, coins)
        .rollTownshipRelics(1, random: random, realm: Realm.abyssal);
  }

  int _waveCurrency(int percent, Currency currency) {
    final base = (abyssalWaveSize * percent / 100).floor();
    if (base <= 0) return 0;
    final gain = _modifiers.currencyGain(
      skillId: Skill.town.id,
      actionId: null,
      currency: currency,
    );
    return max(0, (base * (1 + gain / 100)).floor());
  }

  ModifierAccessors get _modifiers =>
      createGlobalModifierProvider(conditionContext: ConditionContext.empty);
}
