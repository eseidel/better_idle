import 'dart:convert';

import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/expression.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// Every combat effect, effect group, effect table, monster passive and
/// special attack.
@immutable
class CombatEffectRegistry {
  CombatEffectRegistry({
    List<CombatEffect> effects = const [],
    List<CombatEffectGroup> groups = const [],
    List<CombatEffectTable> tables = const [],
    List<CombatPassive> passives = const [],
    List<SpecialAttack> attacks = const [],
  }) : _effects = {for (final effect in effects) effect.id: effect},
       _groups = {for (final group in groups) group.id: group},
       _tables = {for (final table in tables) table.id: table},
       _passives = {for (final passive in passives) passive.id: passive},
       _attacks = {for (final attack in attacks) attack.id: attack};

  /// A registry with nothing in it, for test fixtures.
  static final empty = CombatEffectRegistry();

  final Map<MelvorId, CombatEffect> _effects;
  final Map<MelvorId, CombatEffectGroup> _groups;
  final Map<MelvorId, CombatEffectTable> _tables;
  final Map<MelvorId, CombatPassive> _passives;
  final Map<MelvorId, SpecialAttack> _attacks;

  Iterable<CombatEffect> get effects => _effects.values;
  Iterable<CombatEffectGroup> get groups => _groups.values;
  Iterable<CombatEffectTable> get tables => _tables.values;
  Iterable<CombatPassive> get passives => _passives.values;
  Iterable<SpecialAttack> get attacks => _attacks.values;

  /// The effect with [id]; throws if unknown.
  CombatEffect effect(MelvorId id) =>
      _effects[id] ?? (throw ArgumentError('Unknown combat effect: $id'));

  /// The effect group with [id], or null if unknown.
  CombatEffectGroup? group(MelvorId id) => _groups[id];

  /// The effect table with [id]; throws if unknown.
  CombatEffectTable table(MelvorId id) =>
      _tables[id] ?? (throw ArgumentError('Unknown effect table: $id'));

  /// The passive with [id]; throws if unknown.
  CombatPassive passive(MelvorId id) =>
      _passives[id] ?? (throw ArgumentError('Unknown combat passive: $id'));

  /// The special attack with [id]; throws if unknown.
  SpecialAttack attack(MelvorId id) =>
      _attacks[id] ?? (throw ArgumentError('Unknown special attack: $id'));
}

/// Parses combat effects, groups, tables, passives and special attacks from
/// every data file, merging each effect's templates (combatEffects.js
/// `CombatEffectTemplate.mergeBaseEffectData`) and checking that every
/// expression only names parameters, stat groups and damage groups the
/// effect has.
CombatEffectRegistry parseCombatEffects(List<Map<String, dynamic>> dataFiles) {
  final groups = <CombatEffectGroup>[];
  final templates = <MelvorId, _RawTemplate>{};
  final rawEffects = <(String, Map<String, dynamic>)>[];
  final tables = <CombatEffectTable>[];
  final passives = <CombatPassive>[];
  final attacks = <SpecialAttack>[];

  List<Map<String, dynamic>> list(Map<String, dynamic> data, String key) => [
    for (final entry in data[key] as List<dynamic>? ?? const [])
      entry as Map<String, dynamic>,
  ];

  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    for (final json in list(data, 'combatEffectGroups')) {
      groups.add(CombatEffectGroup.fromJson(json, namespace: namespace));
    }
    for (final json in list(data, 'combatEffectTemplates')) {
      final id = MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      );
      templates[id] = _RawTemplate(json);
    }
    for (final json in list(data, 'combatEffects')) {
      rawEffects.add((namespace, json));
    }
    for (final json in list(data, 'combatEffectTables')) {
      tables.add(CombatEffectTable.fromJson(json, namespace: namespace));
    }
    for (final json in list(data, 'combatPassives')) {
      passives.add(CombatPassive.fromJson(json, namespace: namespace));
    }
    for (final json in list(data, 'attacks')) {
      attacks.add(SpecialAttack.fromJson(json, namespace: namespace));
    }
  }

  final resolved = <MelvorId, Map<String, dynamic>>{};
  Map<String, dynamic> resolveTemplate(MelvorId id) {
    final cached = resolved[id];
    if (cached != null) return cached;
    final template =
        templates[id] ?? (throw FormatException('Unknown effect template $id'));
    final merged = <String, dynamic>{};
    for (final baseId
        in template.json['baseTemplates'] as List<dynamic>? ?? const []) {
      _merge(resolveTemplate(MelvorId(baseId as String)), merged);
    }
    _merge(template.json['baseEffectData'] as Map<String, dynamic>, merged);
    return resolved[id] = merged;
  }

  final effects = <CombatEffect>[];
  for (final (namespace, json) in rawEffects) {
    final templateId = json['templateID'] as String?;
    final merged = templateId == null
        ? <String, dynamic>{}
        : _deepCopy(resolveTemplate(MelvorId(templateId)));
    _merge(json, merged);
    final id = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    try {
      effects.add(_parseEffect(id, merged, namespace: namespace));
    } on FormatException catch (e) {
      throw FormatException('Combat effect $id: ${e.message}');
    }
  }

  return CombatEffectRegistry(
    effects: effects,
    groups: groups,
    tables: tables,
    passives: passives,
    attacks: attacks,
  );
}

class _RawTemplate {
  const _RawTemplate(this.json);
  final Map<String, dynamic> json;
}

Map<String, dynamic> _deepCopy(Map<String, dynamic> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, dynamic>;

/// Merges effect data [from] into [to] the way Melvor merges templates:
/// scalars replace; parameters, stat groups and damage groups merge by
/// name; timers union; behaviors and effect groups append.
void _merge(Map<String, dynamic> from, Map<String, dynamic> to) {
  final source = _deepCopy(from);
  for (final key in const ['name', 'media', 'turnText', 'noIcon', 'target']) {
    if (source.containsKey(key)) to[key] = source[key];
  }

  List<Map<String, dynamic>> named(Object? json) => [
    for (final entry in json as List<dynamic>? ?? const [])
      entry as Map<String, dynamic>,
  ];

  void mergeNamed(
    String key,
    void Function(Map<String, dynamic> from, Map<String, dynamic> to) update,
  ) {
    if (!source.containsKey(key)) return;
    final existing = named(to[key]);
    for (final entry in named(source[key])) {
      final match = existing
          .where((e) => e['name'] == entry['name'])
          .firstOrNull;
      if (match == null) {
        existing.add(entry);
      } else {
        update(entry, match);
      }
    }
    to[key] = existing;
  }

  mergeNamed('parameters', (from, to) {
    to['initialValue'] = from['initialValue'];
  });
  mergeNamed('timers', (_, _) {});
  mergeNamed('statGroups', (from, to) {
    for (final key in const ['modifiers', 'combatEffects']) {
      if (from.containsKey(key)) {
        to[key] = from[key];
      } else {
        to.remove(key);
      }
    }
  });
  mergeNamed('damageGroups', (from, to) {
    to['damage'] = from['damage'];
    for (final key in const [
      'applyDamageModifiers',
      'applyTypeModifiers',
      'applyResistance',
      'damageCap',
    ]) {
      if (from.containsKey(key)) {
        to[key] = from[key];
      } else {
        to.remove(key);
      }
    }
  });
  for (final key in const ['behaviours', 'effectGroups', 'exclusiveGroups']) {
    if (!source.containsKey(key)) continue;
    to[key] = [
      ...to[key] as List<dynamic>? ?? const [],
      ...source[key] as List<dynamic>,
    ];
  }
}

CombatEffect _parseEffect(
  MelvorId id,
  Map<String, dynamic> json, {
  required String namespace,
}) {
  List<Map<String, dynamic>> named(String key) => [
    for (final entry in json[key] as List<dynamic>? ?? const [])
      entry as Map<String, dynamic>,
  ];
  Set<MelvorId> ids(String key) => {
    for (final value in json[key] as List<dynamic>? ?? const [])
      MelvorId.fromJsonWithNamespace(
        value as String,
        defaultNamespace: namespace,
      ),
  };

  final behaviors = [
    for (final behavior in named('behaviours'))
      EffectBehavior.fromJson(behavior, namespace: namespace),
  ];
  // Stable sort, highest priority first (CombatEffect constructor).
  final ordered =
      [for (final (index, behavior) in behaviors.indexed) (index, behavior)]
        ..sort((a, b) {
          final byPriority = b.$2.priority.compareTo(a.$2.priority);
          return byPriority != 0 ? byPriority : a.$1.compareTo(b.$1);
        });

  final turnText = json['turnText'] as Object?;
  final target = json['target'] as String?;
  final effect = CombatEffect(
    id: id,
    // Effects without a name use a language string keyed by id.
    name: json['name'] as String? ?? id.localId,
    media: json['media'] as String?,
    target: target == null ? EffectTarget.self : EffectTarget.fromJson(target),
    parameters: {
      for (final param in named('parameters'))
        param['name'] as String: param['initialValue'] as num,
    },
    statGroups: {
      for (final group in named('statGroups'))
        group['name'] as String: EffectStatGroup.fromJson(
          group,
          namespace: namespace,
        ),
    },
    damageGroups: {
      for (final group in named('damageGroups'))
        group['name'] as String: EffectDamageGroup.fromJson(group),
    },
    timers: [for (final timer in named('timers')) timer['name'] as String],
    behaviors: [for (final (_, behavior) in ordered) behavior],
    effectGroups: ids('effectGroups'),
    exclusiveGroups: ids('exclusiveGroups'),
    turnText: turnText == null ? null : EffectExpression.fromJson(turnText),
    noIcon: json['noIcon'] as bool? ?? false,
  );
  _validate(effect);
  return effect;
}

/// Checks that every name an effect's behaviors read or write exists on it.
void _validate(CombatEffect effect) {
  void check(bool ok, String message) {
    if (!ok) throw FormatException(message);
  }

  for (final expression in effect.expressions) {
    for (final ref in expression.references) {
      switch (ref) {
        case ParameterRef(:final name) || ApplicatorParameterRef(:final name):
          check(
            effect.parameters.containsKey(name),
            'unknown parameter "$name"',
          );
        case StatGroupRef(:final name):
          check(
            effect.statGroups.containsKey(name),
            'unknown stat group "$name"',
          );
        case DamageGroupRef(:final name):
          check(
            effect.damageGroups.containsKey(name),
            'unknown damage group "$name"',
          );
        case IgnoreChanceRef() || NumberMultiplierRef() || CharacterRef():
          break;
      }
    }
  }
  for (final behavior in effect.behaviors) {
    switch (behavior) {
      case ModifyParameter(:final parameter):
        check(
          effect.parameters.containsKey(parameter),
          'sets unknown parameter "$parameter"',
        );
      case ModifyStats(:final statGroup):
        check(
          effect.statGroups.containsKey(statGroup),
          'sets unknown stat group "$statGroup"',
        );
      case StartTimer(:final timer) || StopTimer(:final timer):
        check(effect.timers.contains(timer), 'uses unknown timer "$timer"');
      default:
        break;
    }
  }
}
