// Generates lib/src/types/modifier_names.dart with typed modifier accessor
// methods for ModifierProvider.
//
// Run from the logic/ directory:
//   dart run tool/generate_modifier_names.dart
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:logic/src/data/file_cache.dart';
import 'package:logic/src/data/items.dart' show EquipmentStatModifier;
import 'package:logic/src/types/modifier.dart' show modifierNameFromKey;

/// Convert snake_case to CamelCase.
String camelFromSnake(String snake) {
  return snake.splitMapJoin(
    RegExp('_'),
    onMatch: (m) => '',
    onNonMatch: (n) => n.capitalizeFirst(),
  );
}

String lowercaseCamelFromSnake(String snake) =>
    camelFromSnake(snake).lowerFirst();

extension CapitalizeString on String {
  String capitalizeFirst() {
    if (isEmpty) {
      return this;
    }
    return '${this[0].toUpperCase()}${substring(1)}';
  }

  String lowerFirst() {
    if (isEmpty) {
      return this;
    }
    return '${this[0].toLowerCase()}${substring(1)}';
  }
}

/// Tracks which scope fields a modifier uses and the value types observed.
class ModifierScopeInfo {
  bool hasSkillId = false;
  bool hasActionId = false;
  bool hasItemId = false;
  bool hasCategoryId = false;
  bool hasRealmId = false;
  bool hasCurrencyId = false;

  // Track if we've seen this modifier as a scalar (no scope)
  bool seenAsScalar = false;

  // Track if all occurrences have a particular scope field
  bool alwaysHasSkillId = true;
  bool alwaysHasActionId = true;
  bool alwaysHasItemId = true;
  bool alwaysHasCategoryId = true;
  bool alwaysHasRealmId = true;

  // Track value types - if all values are integers, we can return int
  bool _hasSeenValue = false;
  bool _alwaysInteger = true;

  /// Returns true if all observed values were integers (no decimals).
  bool get alwaysInteger => _hasSeenValue && _alwaysInteger;

  int occurrenceCount = 0;

  void recordOccurrence({
    bool hasSkillId = false,
    bool hasActionId = false,
    bool hasItemId = false,
    bool hasCategoryId = false,
    bool hasRealmId = false,
    bool hasCurrencyId = false,
    bool isScalar = false,
  }) {
    occurrenceCount++;

    if (isScalar) {
      seenAsScalar = true;
      // Scalar means no scope, so all "always" flags become false
      alwaysHasSkillId = false;
      alwaysHasActionId = false;
      alwaysHasItemId = false;
      alwaysHasCategoryId = false;
      alwaysHasRealmId = false;
      return;
    }

    // Track if this scope field was ever used
    if (hasSkillId) this.hasSkillId = true;
    if (hasActionId) this.hasActionId = true;
    if (hasItemId) this.hasItemId = true;
    if (hasCategoryId) this.hasCategoryId = true;
    if (hasRealmId) this.hasRealmId = true;
    if (hasCurrencyId) this.hasCurrencyId = true;

    // Track if this scope field is always present
    if (!hasSkillId) alwaysHasSkillId = false;
    if (!hasActionId) alwaysHasActionId = false;
    if (!hasItemId) alwaysHasItemId = false;
    if (!hasCategoryId) alwaysHasCategoryId = false;
    if (!hasRealmId) alwaysHasRealmId = false;
  }

  /// Records that [other] saw a fractional value, if it did, keeping this
  /// one's scopes.
  void recordValuesOf(ModifierScopeInfo other) {
    if (other._hasSeenValue && !other._alwaysInteger) _alwaysInteger = false;
  }

  /// Record a value to track its type.
  void recordValue(num value) {
    _hasSeenValue = true;
    // Check if the value has a fractional part
    if (value != value.toInt()) {
      _alwaysInteger = false;
    }
  }
}

void main() async {
  final cache = FileCache(cacheDir: defaultCacheDir);

  try {
    print('Loading JSON data files...');
    final demoData = await cache.ensureDemoData();
    final fullData = await cache.ensureFullData();

    // Collect modifier scope information
    final modifierScopes = <String, ModifierScopeInfo>{};
    collectModifierScopes(demoData, modifierScopes);
    collectModifierScopes(fullData, modifierScopes);
    // The expansions' modifiers that the base game lacks. Modifiers the
    // base game already has (under any spelling of the name) keep their
    // base-game scopes, so an expansion never changes an existing accessor.
    final baseMethods = modifierScopes.keys
        .map(lowercaseCamelFromSnake)
        .toSet();
    for (final expansion in const [
      Expansion.throneOfTheHerald,
      Expansion.atlasOfDiscovery,
      Expansion.intoTheAbyss,
    ]) {
      final expansionScopes = <String, ModifierScopeInfo>{};
      collectModifierScopes(
        await cache.ensureExpansionData(expansion),
        expansionScopes,
      );
      for (final MapEntry(:key, :value) in expansionScopes.entries) {
        if (!baseMethods.contains(lowercaseCamelFromSnake(key))) {
          modifierScopes[key] = value;
        } else {
          // A fractional expansion value (the abyssal labs' 0.25%
          // damageDealtToAllMonsters) still makes the accessor a double.
          modifierScopes[key]?.recordValuesOf(value);
        }
      }
    }

    // Mastery level bonuses apply their modifiers scoped to the skill and
    // the bonus's category filter, scopes the data never spells out.
    modifierScopes['runecraftingRuneCostReduction']?.recordOccurrence(
      hasSkillId: true,
      hasActionId: true,
      hasCategoryId: true,
    );

    // Modifiers the data defines but grants from nowhere (only mods and
    // game modes can), which the game still reads.
    for (final name in const ['halveMasteryXP']) {
      modifierScopes.putIfAbsent(name, ModifierScopeInfo.new)
        ..recordOccurrence(isScalar: true)
        ..recordValue(1);
    }

    print('Found ${modifierScopes.length} unique modifier names.');

    // Print some stats
    var alwaysItemScoped = 0;
    var alwaysSkillScoped = 0;
    var globalOnly = 0;
    for (final entry in modifierScopes.entries) {
      final info = entry.value;
      if (info.alwaysHasItemId && !info.seenAsScalar) alwaysItemScoped++;
      if (info.alwaysHasSkillId &&
          !info.alwaysHasItemId &&
          !info.seenAsScalar) {
        alwaysSkillScoped++;
      }
      if (info.seenAsScalar &&
          !info.hasSkillId &&
          !info.hasItemId &&
          !info.hasActionId) {
        globalOnly++;
      }
    }
    print('  - Always item-scoped: $alwaysItemScoped');
    print('  - Always skill-scoped (not item): $alwaysSkillScoped');
    print('  - Global only: $globalOnly');

    // Generate the Dart file
    final output = generateDartFile(modifierScopes);

    // Write to lib/src/types/modifier_names.dart
    final outputFile = File('lib/src/types/modifier_names.dart');
    await outputFile.writeAsString(output);

    // Then run dart format on the file
    await Process.run('dart', ['format', outputFile.path]);

    print('Generated: ${outputFile.path}');
  } finally {
    cache.close();
  }
}

/// Recursively collects modifier scope information from a JSON structure.
void collectModifierScopes(
  dynamic json,
  Map<String, ModifierScopeInfo> scopes,
) {
  if (json is Map<String, dynamic>) {
    // Check for modifiers at this level
    final modifiers = json['modifiers'];
    if (modifiers is Map<String, dynamic>) {
      collectModifierScopesFromMap(modifiers, scopes);
    }

    // Also check enemyModifiers and playerModifiers
    final enemyModifiers = json['enemyModifiers'];
    if (enemyModifiers is Map<String, dynamic>) {
      collectModifierScopesFromMap(enemyModifiers, scopes);
    }

    final playerModifiers = json['playerModifiers'];
    if (playerModifiers is Map<String, dynamic>) {
      collectModifierScopesFromMap(playerModifiers, scopes);
    }

    // Recurse into all values
    for (final value in json.values) {
      collectModifierScopes(value, scopes);
    }
  } else if (json is List) {
    for (final item in json) {
      collectModifierScopes(item, scopes);
    }
  }
}

/// Collects modifier scope info from a modifiers map.
void collectModifierScopesFromMap(
  Map<String, dynamic> map,
  Map<String, ModifierScopeInfo> scopes,
) {
  for (final entry in map.entries) {
    final key = entry.key;
    final value = entry.value;

    // Skip special "add" key which contains nested modifiers
    if (key == 'add') {
      if (value is Map<String, dynamic>) {
        collectModifierScopesFromMap(value, scopes);
      }
      continue;
    }

    final info = scopes.putIfAbsent(
      modifierNameFromKey(key),
      ModifierScopeInfo.new,
    );

    if (value is num) {
      // Scalar modifier - no scope
      info
        ..recordOccurrence(isScalar: true)
        ..recordValue(value);
    } else if (value is List) {
      // Array of scoped entries
      for (final item in value) {
        if (item is Map<String, dynamic>) {
          info.recordOccurrence(
            hasSkillId: item.containsKey('skillID'),
            hasActionId: item.containsKey('actionID'),
            hasItemId: item.containsKey('itemID'),
            hasCategoryId: item.containsKey('categoryID'),
            hasRealmId: item.containsKey('realmID'),
            hasCurrencyId: item.containsKey('currencyID'),
          );
          // Record the value type
          final entryValue = item['value'];
          if (entryValue is num) {
            info.recordValue(entryValue);
          }
        }
      }
    }
  }
}

/// Custom modifier names for equipment stats.
/// Derived from [EquipmentStatModifier] enum values.
/// They don't appear in Melvor JSON but are used for uniform modifier access.
final List<String> customEquipmentStatModifiers = EquipmentStatModifier.values
    .map((e) => e.name)
    .toList();

/// Generates the Dart file content with modifier accessor mixin.
String generateDartFile(Map<String, ModifierScopeInfo> scopes) {
  final buffer = StringBuffer()
    ..writeln('// GENERATED FILE - DO NOT EDIT')
    ..writeln('//')
    ..writeln('// Generated by: dart run tool/generate_modifier_names.dart')
    ..writeln('//')
    ..writeln('// This file contains:')
    ..writeln('// - ModifierAccessors: typed methods for ModifierProvider')
    ..writeln()
    ..writeln("import 'package:logic/src/data/currency.dart';")
    ..writeln("import 'package:logic/src/data/damage_type.dart';")
    ..writeln("import 'package:logic/src/data/melvor_id.dart';")
    ..writeln("import 'package:meta/meta.dart';")
    ..writeln()
    // Generate ModifierAccessors mixin for ModifierProvider
    ..writeln('/// Mixin providing typed modifier accessor methods.')
    ..writeln('///')
    ..writeln('/// Generated from Melvor Idle JSON data. Each method wraps')
    ..writeln(
      '/// the internal getModifier() call with appropriate scope parameters.',
    )
    ..writeln('///')
    ..writeln('/// Scope parameters are marked required when the modifier')
    ..writeln('/// always uses that scope field in the source data.')
    ..writeln('mixin ModifierAccessors {')
    ..writeln(
      '  /// Internal method to get a modifier value by name and scope.',
    )
    ..writeln(
      '  /// Implemented by ModifierProvider - walks all modifier sources.',
    )
    ..writeln('  @protected')
    ..writeln('  num getModifier(')
    ..writeln('    String name, {')
    ..writeln('    MelvorId? skillId,')
    ..writeln('    MelvorId? actionId,')
    ..writeln('    MelvorId? itemId,')
    ..writeln('    MelvorId? categoryId,')
    ..writeln('    MelvorId? currencyId,')
    ..writeln('    Set<MelvorId>? subcategoryIds,')
    ..writeln('  });')
    ..writeln()
    ..writeln('  /// Modifier [name] as it applies to an action, with the full')
    ..writeln('  /// scope. The typed accessors only take the scope fields the')
    ..writeln('  /// base game data uses for their modifier, so one the')
    ..writeln(
      '  /// expansions scope further (by action or category) needs this.',
    )
    ..writeln(
      "  /// [subcategoryIds], when given, are the action's subcategories;",
    )
    ..writeln(
      '  /// otherwise they come from the registries. [currency] narrows',
    )
    ..writeln('  /// it to one currency, for a modifier on currency gained.')
    ..writeln('  num actionModifier(')
    ..writeln('    String name, {')
    ..writeln('    required MelvorId? skillId,')
    ..writeln('    required MelvorId? actionId,')
    ..writeln('    required MelvorId? categoryId,')
    ..writeln('    Set<MelvorId>? subcategoryIds,')
    ..writeln('    Currency? currency,')
    ..writeln('  }) => getModifier(')
    ..writeln('    name,')
    ..writeln('    skillId: skillId,')
    ..writeln('    actionId: actionId,')
    ..writeln('    categoryId: categoryId,')
    ..writeln('    currencyId: currency?.id,')
    ..writeln('    subcategoryIds: subcategoryIds,')
    ..writeln('  );')
    ..writeln()
    ..writeln('  /// Modifier [name] as it applies to [damageType] damage:')
    ..writeln('  /// unscoped entries plus those scoped to [damageType], as')
    ..writeln("  /// resistance to an attacker's damage is asked for. Sources")
    ..writeln('  /// with no damage-type-scoped entries need not override it.')
    ..writeln('  num damageTypeModifier(String name, DamageType damageType) =>')
    ..writeln('      getModifier(name);')
    ..writeln();

  // Add custom equipment stat modifiers (no scope, global only, always int)
  for (final name in customEquipmentStatModifiers) {
    if (!scopes.containsKey(name)) {
      scopes[name] = ModifierScopeInfo()
        ..recordOccurrence(isScalar: true)
        ..recordValue(0); // Equipment stats are always integers
    }
  }

  // Generate a method for each modifier name from Melvor data
  final melvorNames = scopes.keys.toList()..sort();
  for (final name in melvorNames) {
    final info = scopes[name]!;
    final methodName = lowercaseCamelFromSnake(name);

    // If ANY occurrence of this modifier uses a scope field, require it.
    // This forces callers to explicitly provide scope context, preventing
    // bugs where scope is accidentally omitted.
    //
    // For nullable action fields (e.g., categoryId on SkillAction), callers
    // must handle null explicitly - either by using a sentinel value or by
    // conditionally calling the modifier method.
    //
    // Parameters are nullable to allow callers to pass null when the scope
    // genuinely doesn't apply (e.g., action has no category).
    final hasSkillId = info.hasSkillId;
    final hasActionId = info.hasActionId;
    final hasItemId = info.hasItemId;
    final hasCategoryId = info.hasCategoryId;
    // A currency-scoped modifier (currencyGain and its kin) applies only to
    // gains of its currency, so callers must say which one they award.
    final hasCurrencyId = info.hasCurrencyId;

    // Build parameter list - all used scope params are required but nullable
    final params = <String>[];
    if (hasSkillId) params.add('required MelvorId? skillId');
    if (hasActionId) params.add('required MelvorId? actionId');
    if (hasItemId) params.add('required MelvorId? itemId');
    if (hasCategoryId) params.add('required MelvorId? categoryId');
    if (hasCurrencyId) params.add('required Currency currency');

    // Build the getModifier call arguments
    final args = <String>["'$name'"];
    if (hasSkillId) args.add('skillId: skillId');
    if (hasActionId) args.add('actionId: actionId');
    if (hasItemId) args.add('itemId: itemId');
    if (hasCategoryId) args.add('categoryId: categoryId');
    if (hasCurrencyId) args.add('currencyId: currency.id');

    // Determine return type based on observed values
    final returnType = info.alwaysInteger ? 'int' : 'double';
    final getterCall = info.alwaysInteger
        ? 'getModifier(${args.join(', ')}).toInt()'
        : 'getModifier(${args.join(', ')}).toDouble()';

    // Generate the accessor
    if (params.isEmpty) {
      // No parameters - generate as a getter
      buffer.writeln('  $returnType get $methodName => $getterCall;');
    } else {
      // Has parameters - method with named parameters
      buffer
        ..writeln('  $returnType $methodName({${params.join(', ')}}) =>')
        ..writeln('      $getterCall;');
    }
  }

  buffer.writeln('}');

  return buffer.toString();
}
