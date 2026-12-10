import 'package:logic/src/action_state.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// The items and currency an action consumes, and the items it produces, per
/// completion.
///
/// A recipe is the only place inputs, outputs, currency costs and alternative
/// costs live.
/// Actions with nothing to consume or produce (Astrology) use [Recipe.none].
///
/// These are base quantities: cost reduction, doubling and other modifiers
/// are applied by `GlobalState`, not here.
@immutable
class Recipe {
  const Recipe({
    this.inputs = const {},
    this.outputs = const {},
    this.alternatives,
    this.currencyCosts = CurrencyCosts.empty,
  });

  /// A recipe with no inputs and no outputs.
  static const none = Recipe();

  /// Items consumed per completion when no alternative is selected.
  final Map<MelvorId, int> inputs;

  /// Items produced per completion when no alternative is selected.
  final Map<MelvorId, int> outputs;

  /// Alternative input sets (Melvor's `alternativeCosts`). When non-empty
  /// the player picks one, and it replaces [inputs].
  final List<AlternativeRecipe>? alternatives;

  /// Currency (GP, Slayer Coins) consumed per completion alongside the item
  /// inputs (Melvor's recipe `currencyCosts`). Preservation keeps it too.
  final CurrencyCosts currencyCosts;

  /// Whether the player has alternative input sets to choose from.
  bool get hasAlternatives => alternatives != null && alternatives!.isNotEmpty;

  /// Whether this recipe neither consumes nor produces anything.
  bool get isEmpty =>
      inputs.isEmpty &&
      outputs.isEmpty &&
      !hasAlternatives &&
      currencyCosts.isEmpty;

  AlternativeRecipe _alternative(int index) =>
      alternatives![index.clamp(0, alternatives!.length - 1)];

  /// The base inputs for [selection].
  Map<MelvorId, int> inputsFor(RecipeSelection selection) {
    return switch (selection) {
      NoSelectedRecipe() => inputs,
      SelectedRecipe(:final index) => _alternative(index).inputs,
    };
  }

  /// The base outputs for [selection]. A selected alternative scales them by
  /// its quantity multiplier.
  ///
  /// [masteryLevel] is read only by recipes whose product depends on
  /// mastery (Herblore's potion tiers).
  Map<MelvorId, int> outputsFor(
    RecipeSelection selection, {
    required int masteryLevel,
  }) {
    return switch (selection) {
      NoSelectedRecipe() => outputs,
      SelectedRecipe(:final index) => () {
        final multiplier = _alternative(index).quantityMultiplier;
        return outputs.map((key, value) => MapEntry(key, value * multiplier));
      }(),
    };
  }
}

/// One of a recipe's alternative input sets.
/// Used when Melvor data has `alternativeCosts` instead of `itemCosts`.
/// Each alternative has different input costs and may produce different
/// output quantities via the quantityMultiplier.
@immutable
class AlternativeRecipe {
  const AlternativeRecipe({
    required this.inputs,
    required this.quantityMultiplier,
  });

  /// The item costs for this recipe variant.
  final Map<MelvorId, int> inputs;

  /// Multiplier applied to base output quantity.
  final int quantityMultiplier;
}

/// Parses alternativeCosts from Melvor JSON.
/// Returns null if not present.
List<AlternativeRecipe>? parseAlternativeCosts(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final alternatives = json['alternativeCosts'] as List<dynamic>?;
  if (alternatives == null || alternatives.isEmpty) return null;

  return alternatives.map((alt) {
    final altMap = alt as Map<String, dynamic>;
    final itemCosts = altMap['itemCosts'] as List<dynamic>? ?? [];
    final inputs = <MelvorId, int>{};
    for (final cost in itemCosts) {
      final costMap = cost as Map<String, dynamic>;
      final itemId = MelvorId.fromJsonWithNamespace(
        costMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = costMap['quantity'] as int;
      inputs[itemId] = quantity;
    }
    return AlternativeRecipe(
      inputs: inputs,
      quantityMultiplier: altMap['quantityMultiplier'] as int? ?? 1,
    );
  }).toList();
}
