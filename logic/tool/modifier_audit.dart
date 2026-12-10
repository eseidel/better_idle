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
// logic/bin or ui/lib calls its accessor (`.name`), names it in a string
// literal (`actionModifier('name', ...)`) or builds it in one
// (`modifier('${style}MaxHit')`, see [modifierNameTemplates]), uses the
// accessor bare inside an extension on the modifier accessors, or when the
// data names it where the code reads modifiers by name: a field such as a
// constellation's `masteryXPModifier` (see [_namedByDataFields]), or a combat
// effect expression the effect engine evaluates (`s.modifier.healWhenStunned`,
// see [modifiersInExpressions]).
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
  final readerSource = ReaderSource(await _readerSource());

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

/// The reader code, with what [isModifierRead] looks for beyond plain
/// calls and literals worked out once.
class ReaderSource {
  ReaderSource(this.text)
    : templates = modifierNameTemplates(text),
      accessorExtensions = accessorExtensionBodies(text);

  /// Every reader file's text.
  final String text;

  /// Modifier names the code builds in interpolated strings.
  final List<RegExp> templates;

  /// The bodies of extensions on the modifier accessors, where an accessor
  /// is used without a receiver.
  final String accessorExtensions;
}

/// Whether [source] reads the modifier [name]: through its [accessor], by
/// naming it in a string literal, by building it in an interpolated string,
/// or through a bare accessor in an extension on the modifier accessors.
bool isModifierRead({
  required String name,
  required String accessor,
  required ReaderSource source,
}) {
  final escaped = RegExp.escape(accessor);
  return RegExp('\\.$escaped\\b').hasMatch(source.text) ||
      source.text.contains("'$name'") ||
      RegExp('\\b$escaped\\b').hasMatch(source.accessorExtensions) ||
      source.templates.any((template) => template.hasMatch(name));
}

/// The modifier names [source] builds in single-quoted interpolated
/// strings, as patterns: `'${style}MaxHit'` matches `meleeMaxHit`.
///
/// Only strings that could be a modifier name count: the literal parts are
/// identifier characters and at least four long, so `'$a$b'` or
/// `'${x}.json'` match nothing. An interpolation at the start stands for a
/// lowercase-first word, one later for a capitalized one, and adjacent
/// interpolations for one word (`'${b[0].toLowerCase()}${b.substring(1)}'`).
List<RegExp> modifierNameTemplates(String source) {
  final literal = RegExp(r"'((?:[^'\\\n]|\\.)*\$(?:[^'\\\n]|\\.)*)'");
  final interpolation = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_]\w*');
  final identifier = RegExp(r'^\w*$');
  final templates = <String>{};
  for (final match in literal.allMatches(source)) {
    final text = match.group(1)!;
    final pattern = StringBuffer('^');
    var literalLength = 0;
    var valid = true;
    var position = 0;
    var lastWasInterpolation = false;
    for (final part in interpolation.allMatches(text)) {
      final before = text.substring(position, part.start);
      if (!identifier.hasMatch(before)) {
        valid = false;
        break;
      }
      if (before.isNotEmpty || !lastWasInterpolation) {
        pattern
          ..write(RegExp.escape(before))
          ..write(
            pattern.length == 1 && before.isEmpty
                ? '[a-z][A-Za-z0-9]*'
                : '[A-Z][A-Za-z0-9]*',
          );
      }
      literalLength += before.length;
      position = part.end;
      lastWasInterpolation = true;
    }
    final after = text.substring(position);
    if (!valid || !identifier.hasMatch(after)) continue;
    literalLength += after.length;
    if (literalLength < 4) continue;
    pattern
      ..write(RegExp.escape(after))
      ..write(r'$');
    templates.add(pattern.toString());
  }
  return [for (final template in templates) RegExp(template)];
}

/// The bodies of `extension ... on ModifierAccessors` (or
/// `ModifierProvider`) declarations in [source], joined.
String accessorExtensionBodies(String source) {
  final header = RegExp(
    r'extension\s+\w*\s*on\s+(?:ModifierAccessors|ModifierProvider)\b[^{]*\{',
  );
  final bodies = StringBuffer();
  for (final match in header.allMatches(source)) {
    var depth = 1;
    var i = match.end;
    while (i < source.length && depth > 0) {
      final char = source[i];
      if (char == '{') depth++;
      if (char == '}') depth--;
      i++;
    }
    bodies.writeln(source.substring(match.end, i));
  }
  return bodies.toString();
}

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
  } else if (json is String) {
    names.addAll(modifiersInExpressions(json));
  } else if (json is List) {
    for (final item in json) {
      _collectNamedByData(item, names);
    }
  }
}

/// The modifiers a combat effect expression in [text] reads
/// (`floor(s.modifier.healWhenStunned * ...)`,
/// `t.modifier.melvorD:decreaseEnemyEvasionOnStun`): the effect engine
/// evaluates these by name (`CharacterProperty.modifier`).
Iterable<String> modifiersInExpressions(String text) => RegExp(
  r'\bmodifier\.(?:\w+:)?(\w+)',
).allMatches(text).map((match) => match.group(1)!);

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
