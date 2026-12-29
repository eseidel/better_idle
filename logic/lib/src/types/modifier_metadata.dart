import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/strings.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// A single description template for a modifier value.
///
/// Each description has conditions (`above`/`below`) that determine when
/// this template should be used based on the modifier value.
@immutable
class ModifierDescription extends Equatable {
  const ModifierDescription({
    required this.text,
    required this.lang,
    this.below,
    this.above,
    this.includeSign = true,
  });

  factory ModifierDescription.fromJson(Map<String, dynamic> json) {
    return ModifierDescription(
      text: json['text'] as String,
      lang: json['lang'] as String? ?? '',
      below: json['below'] as num?,
      above: json['above'] as num?,
      includeSign: json['includeSign'] as bool? ?? true,
    );
  }

  /// The format template (e.g., "+${value}% ${skillName} Skill XP").
  final String text;

  /// Localization key (e.g., "MODIFIER_DATA_increasedSkillXP").
  final String lang;

  /// If set, this description applies when value < below.
  final num? below;

  /// If set, this description applies when value > above.
  final num? above;

  /// Whether to include the sign in the formatted output.
  /// When false, the template already contains the sign.
  final bool includeSign;

  /// Checks if this description matches the given value.
  bool matchesValue(num value) {
    if (below != null && value >= below!) return false;
    if (above != null && value <= above!) return false;
    return true;
  }

  @override
  List<Object?> get props => [text, lang, below, above, includeSign];
}

/// An alias for a modifier (e.g., "increasedGPGlobal" -> "currencyGain").
@immutable
class ModifierAlias extends Equatable {
  const ModifierAlias({required this.key, this.currencyId});

  factory ModifierAlias.fromJson(Map<String, dynamic> json) {
    return ModifierAlias(
      key: json['key'] as String,
      currencyId: json['currencyID'] as String?,
    );
  }

  /// The alias key (e.g., "increasedGPGlobal").
  final String key;

  /// Default currency ID if this alias implies a specific currency.
  final String? currencyId;

  @override
  List<Object?> get props => [key, currencyId];
}

/// Display names for a [ModifierScope]'s fields.
extension ModifierScopeNames on ModifierScope {
  /// The name of the scope's skill, or null if it has none. A skill this
  /// game does not implement yet (such as Corruption) shows its id's name.
  String? get skillName {
    final id = skillId;
    if (id == null) return null;
    return Skill.maybeFromId(id)?.name ?? id.name;
  }
}

/// A scope definition for a modifier, with descriptions for that scope.
///
/// A modifier can have multiple scope definitions, each for different
/// combinations of scope variables (skill, currency, action, etc.).
@immutable
class ModifierScopeDefinition extends Equatable {
  const ModifierScopeDefinition({
    required this.scopes,
    required this.descriptions,
    this.posAliases = const [],
    this.negAliases = const [],
  });

  factory ModifierScopeDefinition.fromJson(Map<String, dynamic> json) {
    final scopesJson = json['scopes'] as Map<String, dynamic>? ?? {};
    final scopes = <String>{};
    for (final entry in scopesJson.entries) {
      if (entry.value == true) {
        scopes.add(entry.key);
      }
    }

    final descriptionsJson = json['descriptions'] as List<dynamic>? ?? [];
    final descriptions = descriptionsJson
        .map((d) => ModifierDescription.fromJson(d as Map<String, dynamic>))
        .toList();

    final posAliasesJson = json['posAliases'] as List<dynamic>? ?? [];
    final posAliases = posAliasesJson
        .map((a) => ModifierAlias.fromJson(a as Map<String, dynamic>))
        .toList();

    final negAliasesJson = json['negAliases'] as List<dynamic>? ?? [];
    final negAliases = negAliasesJson
        .map((a) => ModifierAlias.fromJson(a as Map<String, dynamic>))
        .toList();

    return ModifierScopeDefinition(
      scopes: scopes,
      descriptions: descriptions,
      posAliases: posAliases,
      negAliases: negAliases,
    );
  }

  /// Required scope variables (e.g., {"skill"}, {"currency"}, {}).
  /// Empty set means global/no scope required.
  final Set<String> scopes;

  /// Description templates for different value conditions.
  final List<ModifierDescription> descriptions;

  /// Aliases for positive values of this modifier.
  final List<ModifierAlias> posAliases;

  /// Aliases for negative values of this modifier.
  final List<ModifierAlias> negAliases;

  /// Checks if this scope definition matches the provided scope variables.
  bool matchesScopes({
    bool hasSkill = false,
    bool hasCurrency = false,
    bool hasAction = false,
    bool hasRealm = false,
    bool hasCategory = false,
    bool hasDamageType = false,
  }) {
    // Check if all required scopes are provided
    for (final scope in scopes) {
      final hasScope = switch (scope) {
        'skill' => hasSkill,
        'currency' => hasCurrency,
        'action' => hasAction,
        'realm' => hasRealm,
        'category' => hasCategory,
        'subcategory' => hasCategory, // subcategory uses category
        'damageType' => hasDamageType,
        _ => false, // Unknown scope, don't match
      };
      if (!hasScope) return false;
    }
    return true;
  }

  /// Gets the description that matches the given value.
  ModifierDescription? descriptionForValue(num value) {
    for (final desc in descriptions) {
      if (desc.matchesValue(value)) {
        return desc;
      }
    }
    // Fallback to first description if none match
    return descriptions.isNotEmpty ? descriptions.first : null;
  }

  @override
  List<Object?> get props => [scopes, descriptions, posAliases, negAliases];
}

/// Melvor's `modifyValue`: how a modifier's description shows its value
/// (`Modifier.formatValue`), such as `value/1000` for an interval in
/// milliseconds shown in seconds, or `value*hpMultiplier` for hit points.
@immutable
sealed class ModifyValue extends Equatable {
  const ModifyValue();

  /// Parses one of the forms Melvor's data uses: `value*N`, `value/N` (N a
  /// number or `hpMultiplier`), `N + value`, `N^value` and `floor(value)`.
  factory ModifyValue.parse(String source) {
    final text = source.replaceAll(' ', '');
    if (text == 'floor(value)') return const _FloorValue();
    final scaled = RegExp(r'^value([*/])(.+)$').firstMatch(text);
    if (scaled != null) {
      final operand = scaled.group(2)!;
      final divide = scaled.group(1) == '/';
      if (operand == 'hpMultiplier') return _ScaleByNumberMultiplier(divide);
      final factor = num.tryParse(operand);
      if (factor != null) return _ScaleBy(divide ? 1 / factor : factor);
    }
    final offset = RegExp(r'^([\d.]+)\+value$').firstMatch(text);
    if (offset != null) return _AddTo(num.parse(offset.group(1)!));
    final power = RegExp(r'^([\d.]+)\^value$').firstMatch(text);
    if (power != null) return _PowerOf(num.parse(power.group(1)!));
    throw FormatException('Unknown modifyValue', source);
  }

  /// [value] as the description shows it, with [numberMultiplier]
  /// (`GlobalState.numberMultiplier`) for `hpMultiplier`.
  num apply(num value, {required int numberMultiplier});
}

class _FloorValue extends ModifyValue {
  const _FloorValue();

  @override
  num apply(num value, {required int numberMultiplier}) => value.floor();

  @override
  List<Object?> get props => const [];
}

class _ScaleBy extends ModifyValue {
  const _ScaleBy(this.factor);

  final num factor;

  @override
  num apply(num value, {required int numberMultiplier}) => value * factor;

  @override
  List<Object?> get props => [factor];
}

class _ScaleByNumberMultiplier extends ModifyValue {
  const _ScaleByNumberMultiplier(this.divide);

  final bool divide;

  @override
  num apply(num value, {required int numberMultiplier}) =>
      divide ? value / numberMultiplier : value * numberMultiplier;

  @override
  List<Object?> get props => [divide];
}

class _AddTo extends ModifyValue {
  const _AddTo(this.offset);

  final num offset;

  @override
  num apply(num value, {required int numberMultiplier}) => offset + value;

  @override
  List<Object?> get props => [offset];
}

class _PowerOf extends ModifyValue {
  const _PowerOf(this.base);

  final num base;

  @override
  num apply(num value, {required int numberMultiplier}) => pow(base, value);

  @override
  List<Object?> get props => [base];
}

/// Metadata for a modifier type, defining how it should be displayed.
@immutable
class ModifierMetadata extends Equatable {
  const ModifierMetadata({
    required this.id,
    required this.allowedScopes,
    this.isCombat = false,
    this.allowEnemy = false,
    this.allowNegative = true,
    this.inverted = false,
    this.modifyValue,
  });

  factory ModifierMetadata.fromJson(Map<String, dynamic> json) {
    final allowedScopesJson = json['allowedScopes'] as List<dynamic>? ?? [];
    final allowedScopes = allowedScopesJson
        .map((s) => ModifierScopeDefinition.fromJson(s as Map<String, dynamic>))
        .toList();

    return ModifierMetadata(
      id: json['id'] as String,
      allowedScopes: allowedScopes,
      isCombat: json['isCombat'] as bool? ?? false,
      allowEnemy: json['allowEnemy'] as bool? ?? false,
      allowNegative: json['allowNegative'] as bool? ?? true,
      inverted: json['inverted'] as bool? ?? false,
      modifyValue: switch (json['modifyValue']) {
        final String source => ModifyValue.parse(source),
        _ => null,
      },
    );
  }

  /// The modifier ID (e.g., "skillXP", "currencyGain").
  final String id;

  /// Scope definitions with descriptions for each scope combination.
  final List<ModifierScopeDefinition> allowedScopes;

  /// Whether this is a combat modifier.
  final bool isCombat;

  /// Whether this modifier can be applied to enemies.
  final bool allowEnemy;

  /// Whether negative values are allowed.
  final bool allowNegative;

  /// Whether a positive value is bad for its holder (more attack interval,
  /// more damage taken). Melvor's `ModifierValue.isNegative` is
  /// `inverted !== value < 0`; see [isHarmful].
  final bool inverted;

  /// How descriptions show the value, or null to show it as is.
  final ModifyValue? modifyValue;

  /// Whether [value] of this modifier hurts the character holding it.
  bool isHarmful(num value) => inverted != value < 0;

  /// [value] as a description shows it ([modifyValue]).
  num displayValue(num value, {required int numberMultiplier}) =>
      modifyValue?.apply(value, numberMultiplier: numberMultiplier) ?? value;

  /// Gets the scope definition that matches the provided scope variables.
  ModifierScopeDefinition? scopeForContext({
    bool hasSkill = false,
    bool hasCurrency = false,
    bool hasAction = false,
    bool hasRealm = false,
    bool hasCategory = false,
    bool hasDamageType = false,
  }) {
    // Find the most specific matching scope (most required scopes)
    ModifierScopeDefinition? best;
    var bestScore = -1;

    for (final scope in allowedScopes) {
      if (scope.matchesScopes(
        hasSkill: hasSkill,
        hasCurrency: hasCurrency,
        hasAction: hasAction,
        hasRealm: hasRealm,
        hasCategory: hasCategory,
        hasDamageType: hasDamageType,
      )) {
        final score = scope.scopes.length;
        if (score > bestScore) {
          bestScore = score;
          best = scope;
        }
      }
    }

    return best;
  }

  @override
  List<Object?> get props => [
    id,
    allowedScopes,
    isCombat,
    allowEnemy,
    allowNegative,
    inverted,
    modifyValue,
  ];
}

/// Registry for modifier metadata, enabling display string lookups.
@immutable
class ModifierMetadataRegistry {
  ModifierMetadataRegistry(List<ModifierMetadata> modifiers)
    : _byId = {for (final m in modifiers) m.id: m},
      _byAlias = _buildAliasMap(modifiers);

  /// Empty registry for testing.
  const ModifierMetadataRegistry.empty()
    : _byId = const {},
      _byAlias = const {};

  final Map<String, ModifierMetadata> _byId;
  final Map<String, _AliasResolution> _byAlias;

  static Map<String, _AliasResolution> _buildAliasMap(
    List<ModifierMetadata> modifiers,
  ) {
    final result = <String, _AliasResolution>{};
    for (final mod in modifiers) {
      for (final scope in mod.allowedScopes) {
        for (final alias in scope.posAliases) {
          result[alias.key] = _AliasResolution(
            modifierId: mod.id,
            isNegative: false,
            currencyId: alias.currencyId,
          );
        }
        for (final alias in scope.negAliases) {
          result[alias.key] = _AliasResolution(
            modifierId: mod.id,
            isNegative: true,
            currencyId: alias.currencyId,
          );
        }
      }
    }
    return result;
  }

  /// Gets metadata by modifier ID.
  ModifierMetadata? byId(String id) => _byId[id];

  /// Resolves an alias to modifier ID and optional default currency.
  /// Returns null if the alias is not found.
  ({String modifierId, String? currencyId, bool isNegative})? resolveAlias(
    String alias,
  ) {
    final resolution = _byAlias[alias];
    if (resolution == null) return null;
    return (
      modifierId: resolution.modifierId,
      currencyId: resolution.currencyId,
      isNegative: resolution.isNegative,
    );
  }

  /// One display line per entry of [modifiers], with the entry's skill and
  /// currency scope filled in. [numberMultiplier] is the save's
  /// (`GlobalState.numberMultiplier`), for values in hit points.
  List<String> describeModifiers(
    ModifierDataSet modifiers, {
    required int numberMultiplier,
    String? Function(MelvorId actionId)? actionName,
  }) => [
    for (final mod in modifiers.modifiers)
      for (final entry in mod.entries)
        describeScoped(
          name: mod.name,
          value: entry.value,
          scope: entry.scope,
          numberMultiplier: numberMultiplier,
          actionName: actionName,
        ),
  ];

  /// One display line for [value] of modifier [name] with [scope]'s skill
  /// and currency filled in.
  String describeScoped({
    required String name,
    required num value,
    required ModifierScope? scope,
    required int numberMultiplier,
    String? Function(MelvorId actionId)? actionName,
  }) => formatDescription(
    name: name,
    value: value,
    numberMultiplier: numberMultiplier,
    skillName: scope?.skillName,
    actionName: switch (scope?.actionId) {
      final id? => actionName?.call(id),
      null => null,
    },
    currencyName: switch (scope?.currencyId) {
      final id? => Currency.fromId(id).name,
      null => null,
    },
  );

  /// Formats a modifier for display.
  ///
  /// Looks up the format from game data first, falls back to generic
  /// formatting based on modifier name patterns if not found. The data's
  /// template is picked by the raw value, which then shows through its
  /// [ModifierMetadata.modifyValue] (Modifier.formatValue), with
  /// [numberMultiplier] (`GlobalState.numberMultiplier`) for hit points.
  String formatDescription({
    required String name,
    required num value,
    required int numberMultiplier,
    String? skillName,
    String? currencyName,
    String? actionName,
    String? categoryName,
    String? realmName,
    String? damageTypeName,
  }) {
    // Try direct lookup first
    var metadata = _byId[name];
    var effectiveValue = value;
    var effectiveCurrencyName = currencyName;

    // If not found, try alias resolution
    if (metadata == null) {
      final resolved = resolveAlias(name);
      if (resolved != null) {
        metadata = _byId[resolved.modifierId];
        // Aliases like "decreased*" represent negative values
        if (resolved.isNegative && value > 0) {
          effectiveValue = -value;
        }
        // Use alias's default currency if not provided
        if (effectiveCurrencyName == null && resolved.currencyId != null) {
          // Extract currency name from ID (e.g., "melvorD:GP" -> "GP")
          effectiveCurrencyName = resolved.currencyId!.split(':').last;
        }
      }
    }

    // Try to format from game data
    if (metadata != null) {
      final scopeDef = metadata.scopeForContext(
        hasSkill: skillName != null,
        hasCurrency: effectiveCurrencyName != null,
        hasAction: actionName != null,
        hasCategory: categoryName != null,
        hasRealm: realmName != null,
        hasDamageType: damageTypeName != null,
      );

      if (scopeDef != null) {
        final description = scopeDef.descriptionForValue(effectiveValue);
        if (description != null) {
          var result = description.text;

          // Replace placeholders (JSON uses ${placeholder} format)
          final shown = metadata.displayValue(
            effectiveValue,
            numberMultiplier: numberMultiplier,
          );
          result = result.replaceAll(r'${value}', _formatNumber(shown.abs()));

          // Clean up zero values: "-0" or "+0" should just be "0"
          if (effectiveValue == 0) {
            result = result.replaceAll('-0', '0').replaceAll('+0', '0');
          }

          if (skillName != null) {
            result = result.replaceAll(r'${skillName}', skillName);
          }
          if (effectiveCurrencyName != null) {
            result = result.replaceAll(
              r'${currencyName}',
              effectiveCurrencyName,
            );
          }
          if (actionName != null) {
            result = result.replaceAll(r'${actionName}', actionName);
          }
          if (categoryName != null) {
            result = result.replaceAll(r'${categoryName}', categoryName);
            result = result.replaceAll(r'${subcategoryName}', categoryName);
          }
          if (realmName != null) {
            result = result.replaceAll(r'${realmName}', realmName);
          }
          if (damageTypeName != null) {
            result = result.replaceAll(r'${damageType}', damageTypeName);
          }

          return result;
        }
      }
    }

    // Fallback: generic formatting based on modifier name patterns
    return _formatFallback(
      name: name,
      value: effectiveValue,
      numberMultiplier: numberMultiplier,
      skillName: skillName,
      currencyName: effectiveCurrencyName,
    );
  }

  /// Formats just the value portion of a modifier (e.g., "+1%", "+100ms").
  ///
  /// Useful for showing the per-level increment without the full description.
  String formatValue({
    required String name,
    required num value,
    required int numberMultiplier,
  }) {
    final metadata = _byId[name];
    if (metadata?.modifyValue != null) {
      final shown = metadata!.displayValue(
        value,
        numberMultiplier: numberMultiplier,
      );
      final sign = shown > 0 ? '+' : (shown < 0 ? '-' : '');
      return '$sign${_formatNumber(shown.abs())}';
    }
    final sign = value > 0
        ? '+'
        : value < 0
        ? '-'
        : '';
    final absValue = value.abs();

    // Determine appropriate format based on modifier name patterns
    if (name.contains('Interval') || name.contains('interval')) {
      return '$sign${absValue}ms';
    }
    if (name.startsWith('flat')) {
      return '$sign$absValue';
    }
    // Most modifiers are percentages
    return '$sign$absValue%';
  }

  /// Generic fallback formatting based on modifier name patterns.
  String _formatFallback({
    required String name,
    required num value,
    required int numberMultiplier,
    String? skillName,
    String? currencyName,
  }) {
    final valueStr = formatValue(
      name: name,
      value: value,
      numberMultiplier: numberMultiplier,
    );
    final formattedName = formatModifierName(name);

    // Add context if available
    var context = '';
    if (skillName != null) {
      context = ' ($skillName)';
    } else if (currencyName != null) {
      context = ' ($currencyName)';
    }

    return '$valueStr $formattedName$context';
  }
}

/// [value] for a description: whole numbers as they are, others to at most
/// two decimals (Melvor's `toFixed(2)`, without trailing zeros).
String _formatNumber(num value) {
  if (value == value.roundToDouble()) return value.round().toString();
  var text = value.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

/// Internal class for alias resolution.
class _AliasResolution {
  const _AliasResolution({
    required this.modifierId,
    required this.isNegative,
    this.currencyId,
  });

  final String modifierId;
  final String? currencyId;
  final bool isNegative;
}
