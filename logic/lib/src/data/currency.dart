import 'package:equatable/equatable.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// A currency type in the game.
enum Currency {
  /// Gold Pieces - primary currency
  gp(MelvorId('melvorD:GP'), 'GP', 'assets/media/main/coins.png'),

  /// Slayer Coins - earned from slayer tasks
  slayerCoins(
    MelvorId('melvorD:SlayerCoins'),
    'SC',
    'assets/media/main/slayer_coins.png',
  ),

  /// Raid Coins - earned from Golbin Raid
  raidCoins(
    MelvorId('melvorD:RaidCoins'),
    'RC',
    'assets/media/main/raid_coins.png',
  ),

  /// Abyssal Pieces - Into the Abyss's GP
  abyssalPieces(
    MelvorId('melvorItA:AbyssalPieces'),
    'AP',
    'assets/media/main/abyssal_pieces.png',
  ),

  /// Abyssal Slayer Coins - Into the Abyss's slayer currency
  abyssalSlayerCoins(
    MelvorId('melvorItA:AbyssalSlayerCoins'),
    'ASC',
    'assets/media/main/abyssal_slayer_coins.png',
  );

  const Currency(this.id, this.abbreviation, this.assetPath);

  /// The [MelvorId] for this currency.
  final MelvorId id;

  /// Short display abbreviation (e.g., "GP", "SC")
  final String abbreviation;

  /// Asset path for the currency icon
  final String assetPath;

  // Township data explicitly uses the "melvorF" namespace for GP.
  // Which I suspect is modeled in the real game by having a separate
  // "township gp" that then proxies to the underlying player GP.
  // For now instead we have this (error-prone) check to allow for both.
  static const gpAltId = MelvorId('melvorF:GP');

  /// Returns true if the given ID represents GP (either namespace).
  static bool isGpId(MelvorId id) => id == gp.id || id == gpAltId;

  /// The currency a Township currency resource stands for: its GP and,
  /// with Into the Abyss, its Abyssal Pieces (township.js switches on
  /// `TownshipResourceIDs.GP` and `.AP`). Null for any other resource.
  static Currency? forTownshipResource(MelvorId id) {
    if (isGpId(id)) return gp;
    if (id == _townshipAbyssalPiecesId) return abyssalPieces;
    return null;
  }

  static const _townshipAbyssalPiecesId = MelvorId('melvorItA:AP');

  /// Look up a currency by its Melvor ID string.
  /// Throws if not found.
  static Currency fromIdString(String idString) {
    for (final currency in Currency.values) {
      if (currency.id.fullId == idString) {
        return currency;
      }
    }
    throw ArgumentError('Unknown currency ID: $idString');
  }

  /// Look up a currency by its [MelvorId].
  /// Throws if not found.
  static Currency fromId(MelvorId id) {
    for (final currency in Currency.values) {
      if (currency.id == id) {
        return currency;
      }
    }
    throw ArgumentError('Unknown currency ID: $id');
  }
}

/// A stack of currency with an amount.
@immutable
class CurrencyStack extends Equatable {
  const CurrencyStack(this.currency, this.amount);

  /// Parses Melvor's `{id, quantity}` currency quantity
  /// (`Game.getCurrencyQuantity`).
  factory CurrencyStack.fromJson(Map<String, dynamic> json) => CurrencyStack(
    Currency.fromIdString(json['id'] as String),
    json['quantity'] as int,
  );

  /// The type of currency.
  final Currency currency;

  /// The amount of this currency.
  final int amount;

  @override
  List<Object?> get props => [currency, amount];

  @override
  String toString() => 'CurrencyStack($currency, $amount)';
}

/// The type of cost calculation for a shop purchase.
enum CostType {
  /// Fixed cost defined in JSON.
  fixed,

  /// Dynamic cost based on bank slot formula.
  bankSlot,

  /// Glove purchase cost, discounted 10% when Merchant's Permit is read.
  glove,

  /// Linear scaling cost (used by Golbin Raid purchases).
  linear,
}

/// A currency cost for a shop purchase.
@immutable
class CurrencyCost extends Equatable {
  const CurrencyCost({
    required this.currency,
    required this.type,
    this.fixedCost,
    this.scaling = 0,
  });

  factory CurrencyCost.fromJson(Map<String, dynamic> json) {
    final currencyId = json['currency'] as String;
    final currency = Currency.fromIdString(currencyId);
    final typeStr = json['type'] as String;
    final CostType type;
    switch (typeStr) {
      case 'Fixed':
        type = CostType.fixed;
      case 'BankSlot':
        type = CostType.bankSlot;
      case 'Glove':
        type = CostType.glove;
      case 'Linear':
        type = CostType.linear;
      default:
        throw ArgumentError('Unknown cost type: $typeStr');
    }
    // 'cost' for Fixed/Glove, 'initial' for Linear.
    final fixedCost = json['cost'] as int? ?? json['initial'] as int?;
    return CurrencyCost(
      currency: currency,
      type: type,
      fixedCost: fixedCost,
      scaling: json['scaling'] as int? ?? 0,
    );
  }

  final Currency currency;
  final CostType type;
  final int? fixedCost;

  /// For [CostType.linear]: how much each earlier purchase adds.
  final int scaling;

  @override
  List<Object?> get props => [currency, type, fixedCost, scaling];
}

/// A collection of currency costs parsed from Melvor JSON.
///
/// Used for simple fixed currency costs in skills like farming and agility.
@immutable
class CurrencyCosts extends Equatable {
  const CurrencyCosts(this.costs);

  /// Parses a Melvor currencyCosts array.
  ///
  /// The JSON format is: `[{"id": "melvorD:GP", "quantity": 80000}, ...]`
  factory CurrencyCosts.fromJson(List<dynamic>? json) {
    if (json == null || json.isEmpty) return empty;
    final costs = <CurrencyStack>[];
    for (final cost in json) {
      final costMap = cost as Map<String, dynamic>;
      final currencyId = costMap['id'] as String;
      final currency = Currency.fromIdString(currencyId);
      final quantity = costMap['quantity'] as int;
      costs.add(CurrencyStack(currency, quantity));
    }
    return CurrencyCosts(costs);
  }

  /// An empty currency costs collection.
  static const empty = CurrencyCosts([]);

  final List<CurrencyStack> costs;

  /// Returns the GP cost, or 0 if not present.
  int get gpCost {
    for (final cost in costs) {
      if (cost.currency == Currency.gp) {
        return cost.amount;
      }
    }
    return 0;
  }

  /// Returns the cost for a specific currency, or 0 if not present.
  int costFor(Currency currency) {
    for (final cost in costs) {
      if (cost.currency == currency) {
        return cost.amount;
      }
    }
    return 0;
  }

  /// Both costs together, one amount per currency.
  CurrencyCosts plus(CurrencyCosts other) {
    final amounts = <Currency, int>{};
    for (final cost in [...costs, ...other.costs]) {
      amounts[cost.currency] = (amounts[cost.currency] ?? 0) + cost.amount;
    }
    return CurrencyCosts([
      for (final MapEntry(:key, :value) in amounts.entries)
        CurrencyStack(key, value),
    ]);
  }

  /// Whether there are no costs.
  bool get isEmpty => costs.isEmpty;

  /// Whether there are any costs.
  bool get isNotEmpty => costs.isNotEmpty;

  @override
  List<Object?> get props => [costs];
}

/// Parses a Melvor currency stacks array (used for rewards, etc.).
///
/// The JSON format is: `[{"id": "melvorD:GP", "quantity": 100}, ...]`
List<CurrencyStack> parseCurrencyStacks(List<dynamic>? json) {
  if (json == null || json.isEmpty) return const [];
  return [
    for (final item in json)
      CurrencyStack.fromJson(item as Map<String, dynamic>),
  ];
}
