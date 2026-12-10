// Modifier audit: which of the data's modifiers the game reads.
//
// Lists every modifier the Melvor data grants (all packages and
// expansions), plus the ones the generator adds by hand, and whether any
// code outside the generated accessors reads it. An unread modifier is
// silently inert: the data grants it, but no game code applies it.
//
// Run from the logic/ directory (after `dart run tool/warm_cache.dart`):
//   dart run tool/modifier_audit.dart          # counts and the unread list
//   dart run tool/modifier_audit.dart --all    # every modifier, read or not
//
// A modifier counts as read when another Dart file under logic/lib,
// logic/bin or ui/lib calls its accessor (`.name`), or names it in a
// string literal (`actionModifier('name', ...)`), or when the data names it
// in a field the code reads modifiers through (see [_namedByDataFields]).
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:logic/src/data/file_cache.dart';

import 'generate_modifier_names.dart'
    show ModifierScopeInfo, collectModifierScopes, lowercaseCamelFromSnake;

/// The generated accessors, which don't count as readers.
const _accessorsPath = 'lib/src/types/modifier_names.dart';

/// The directories whose code can read a modifier, relative to logic/.
const _readerDirs = ['lib', 'bin', '../ui/lib'];

/// Data fields whose value names a modifier the code reads by that name:
/// each constellation's `masteryXPModifier` (`Skill.getMasteryXPModifier`).
const _namedByDataFields = {'masteryXPModifier'};

Future<void> main(List<String> args) async {
  final showAll = args.contains('--all');
  final cache = FileCache(cacheDir: defaultCacheDir);
  try {
    final packages = [
      await cache.ensureDemoData(),
      await cache.ensureFullData(),
      for (final expansion in Expansion.values)
        await cache.ensureExpansionData(expansion),
    ];
    final audit = await auditModifiers(packages);
    print(
      '${audit.length} modifiers: '
      '${audit.where((m) => m.isRead).length} read, '
      '${audit.where((m) => !m.isRead).length} unread.',
    );
    for (final modifier in audit) {
      if (showAll || !modifier.isRead) print(modifier);
    }
  } finally {
    cache.close();
  }
}

/// One modifier and how the code reaches it.
class ModifierUsage {
  ModifierUsage({
    required this.name,
    required this.accessor,
    required this.inData,
    required this.isRead,
  });

  /// The modifier's name in the data (`masteryXP`).
  final String name;

  /// Its generated accessor, or null if the generator emits none.
  final String? accessor;

  /// Whether the data grants it (rather than only the generator naming it).
  final bool inData;

  final bool isRead;

  @override
  String toString() => [
    if (isRead) 'read  ' else 'UNREAD',
    name,
    if (accessor == null) '(no accessor)',
    if (!inData) '(not granted by data)',
  ].join(' ');
}

/// Audits the modifiers granted by [packages] (decoded data files) and the
/// generated accessors against the code that reads them.
Future<List<ModifierUsage>> auditModifiers(List<dynamic> packages) async {
  final scopes = <String, ModifierScopeInfo>{};
  final namedByData = <String>{};
  for (final package in packages) {
    collectModifierScopes(package, scopes);
    _collectNamedByData(package, namedByData);
  }

  final accessorSource = await File(_accessorsPath).readAsString();
  final accessors = accessorsByModifier(accessorSource);
  final readerSource = await _readerSource();

  final names = {...scopes.keys, ...accessors.keys}.toList()..sort();
  return [
    for (final name in names)
      ModifierUsage(
        name: name,
        accessor: accessors[name],
        inData: scopes.containsKey(name),
        isRead:
            namedByData.contains(name) ||
            isModifierRead(
              name: name,
              accessor: accessors[name] ?? lowercaseCamelFromSnake(name),
              source: readerSource,
            ),
      ),
  ];
}

/// Whether [source] reads the modifier [name] through its [accessor] or by
/// naming it in a string literal.
bool isModifierRead({
  required String name,
  required String accessor,
  required String source,
}) =>
    RegExp('\\.${RegExp.escape(accessor)}\\b').hasMatch(source) ||
    source.contains("'$name'");

/// Maps each modifier name in the generated [source] to its accessor.
Map<String, String> accessorsByModifier(String source) {
  // `int get foo => getModifier('foo')...` or
  // `double foo({required MelvorId? skillId}) => getModifier('foo', ...`.
  final declaration = RegExp(
    r"\s(\w+)(?:\(\{[^}]*\}\))?\s*=>\s*getModifier\(\s*'(\w+)'",
  );
  return {
    for (final match in declaration.allMatches(source))
      match.group(2)!: match.group(1)!,
  };
}

void _collectNamedByData(dynamic json, Set<String> names) {
  if (json is Map<String, dynamic>) {
    for (final MapEntry(:key, :value) in json.entries) {
      if (_namedByDataFields.contains(key) && value is String) {
        names.add(value);
      } else {
        _collectNamedByData(value, names);
      }
    }
  } else if (json is List) {
    for (final item in json) {
      _collectNamedByData(item, names);
    }
  }
}

/// Every reader Dart file's text, the generated accessors left out.
Future<String> _readerSource() async {
  final buffer = StringBuffer();
  for (final dir in _readerDirs) {
    final directory = Directory(dir);
    if (!directory.existsSync()) continue;
    await for (final entity in directory.list(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith(_accessorsPath)) continue;
      buffer.writeln(await entity.readAsString());
    }
  }
  return buffer.toString();
}
