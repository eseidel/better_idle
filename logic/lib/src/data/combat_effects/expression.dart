/// The small expression language Melvor's combat effect data uses for
/// numbers: `param.turns - 1`, `min(statGroup.stacks + 1, p.maxStacks)`,
/// `floor((s.modifier.healWhenStunned * s.stats.maxHitpoints) / 100)`.
///
/// Expressions are parsed once when data loads into an [EffectExpression]
/// tree whose references are already resolved to typed [EffectRef]s, so an
/// unknown reference fails at load rather than mid-fight. Evaluation reads
/// values through an [EffectScope] supplied by the effect engine.
///
/// Melvor's grammar (expressionBuilder.js) treats booleans and numbers as
/// separate types; here everything evaluates to [num], with 0 as false.
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

/// Which character an expression reads from, relative to the effect.
enum EffectCharacter {
  /// The character the effect is on (`s.` / `self.`).
  self,

  /// The holder's opponent (`t.` / `target.`).
  target,

  /// The character that applied the effect (`sc.` / `sourceCharacter.`).
  source,
}

/// A value read from the evaluation context.
@immutable
sealed class EffectRef {
  const EffectRef();
}

/// Current value of one of the effect's parameters (`p.x`, `param.x`).
class ParameterRef extends EffectRef {
  const ParameterRef(this.name);
  final String name;
}

/// Current value of one of the effect's stat groups (`statGroup.x`).
class StatGroupRef extends EffectRef {
  const StatGroupRef(this.name);
  final String name;
}

/// A parameter of the applicator that is (re)applying the effect
/// (`applicatorParam.x`). Zero outside apply/reapply handling.
class ApplicatorParameterRef extends EffectRef {
  const ApplicatorParameterRef(this.name);
  final String name;
}

/// The rolled total of one of the effect's damage groups (`d.x`).
class DamageGroupRef extends EffectRef {
  const DamageGroupRef(this.name);
  final String name;
}

/// The holder's chance to ignore this effect (`ignoreChance`).
class IgnoreChanceRef extends EffectRef {
  const IgnoreChanceRef();
}

/// The game mode's number multiplier (`hpMultiplier`): internal hit points
/// per displayed one.
class NumberMultiplierRef extends EffectRef {
  const NumberMultiplierRef();
}

/// What is read from a character.
enum CharacterProperty {
  /// Current hitpoints.
  hitpoints,

  /// 1 if the character is a boss monster, else 0.
  isBoss,

  /// The total of a modifier on the character ([CharacterRef.key] names it).
  modifier,

  /// A combat stat ([CharacterRef.key]: `maxHitpoints`, `maxHit`, ...).
  stat,

  /// A combat level ([CharacterRef.key]: `Hitpoints`, `Magic`, ...).
  level,

  /// An abyssal level (Into the Abyss); [CharacterRef.key] names the skill.
  abyssalLevel,

  /// An equipment stat ([CharacterRef.key]: `meleeStrengthBonus`, ...).
  equipStat,
}

/// A value read from one of the combatants.
class CharacterRef extends EffectRef {
  const CharacterRef(this.character, this.property, [this.key]);

  final EffectCharacter character;
  final CharacterProperty property;

  /// The modifier, stat or skill name, for properties that need one.
  final String? key;
}

/// Supplies reference values and randomness while an expression evaluates.
abstract interface class EffectScope {
  /// Resolves [ref] to a number.
  num read(EffectRef ref);

  /// A random double in `[0, 1)`, for `rand()` and `roll()`.
  double nextDouble();
}

/// A parsed expression.
@immutable
sealed class EffectExpression {
  const EffectExpression();

  /// Parses a JSON value: a number is a literal, a string is parsed.
  factory EffectExpression.fromJson(Object json) {
    return switch (json) {
      final num value => Literal(value),
      final bool value => Literal(value ? 1 : 0),
      final String source => EffectExpression.parse(source),
      _ => throw FormatException('Not an expression: $json'),
    };
  }

  /// Parses [source], throwing [FormatException] on any error.
  factory EffectExpression.parse(String source) =>
      _Parser(source).parseExpression();

  /// Evaluates this expression in [scope].
  num evaluate(EffectScope scope);

  /// Every reference this expression reads.
  Iterable<EffectRef> get references;
}

/// A constant.
class Literal extends EffectExpression {
  const Literal(this.value);
  final num value;

  @override
  num evaluate(EffectScope scope) => value;

  @override
  Iterable<EffectRef> get references => const [];
}

/// A reference to a value in the evaluation context.
class Reference extends EffectExpression {
  const Reference(this.ref);
  final EffectRef ref;

  @override
  num evaluate(EffectScope scope) => scope.read(ref);

  @override
  Iterable<EffectRef> get references => [ref];
}

/// Unary operators.
enum UnaryOperator { negate, not }

/// `-x` or `!x`.
class Unary extends EffectExpression {
  const Unary(this.operator, this.operand);
  final UnaryOperator operator;
  final EffectExpression operand;

  @override
  num evaluate(EffectScope scope) {
    final value = operand.evaluate(scope);
    return switch (operator) {
      UnaryOperator.negate => -value,
      UnaryOperator.not => value == 0 ? 1 : 0,
    };
  }

  @override
  Iterable<EffectRef> get references => operand.references;
}

/// Binary operators, including comparisons and logic.
enum BinaryOperator {
  add('+'),
  subtract('-'),
  multiply('*'),
  divide('/'),
  modulo('%'),
  equal('=='),
  notEqual('!='),
  less('<'),
  lessOrEqual('<='),
  greater('>'),
  greaterOrEqual('>='),
  and('&&'),
  or('||');

  const BinaryOperator(this.symbol);

  /// The operator as written in data.
  final String symbol;

  /// Parses a comparison operator from a trigger condition.
  static BinaryOperator comparisonFromJson(String symbol) {
    const comparisons = {
      equal,
      notEqual,
      less,
      lessOrEqual,
      greater,
      greaterOrEqual,
    };
    for (final op in comparisons) {
      if (op.symbol == symbol) return op;
    }
    throw FormatException('Unknown comparison operator: $symbol');
  }

  /// Applies this operator to two evaluated operands.
  num apply(num left, num right) {
    num truth(bool value) => value ? 1 : 0;
    return switch (this) {
      add => left + right,
      subtract => left - right,
      multiply => left * right,
      divide => left / right,
      modulo => left % right,
      equal => truth(left == right),
      notEqual => truth(left != right),
      less => truth(left < right),
      lessOrEqual => truth(left <= right),
      greater => truth(left > right),
      greaterOrEqual => truth(left >= right),
      and => truth(left != 0 && right != 0),
      or => truth(left != 0 || right != 0),
    };
  }
}

/// `left op right`.
class Binary extends EffectExpression {
  const Binary(this.left, this.operator, this.right);
  final EffectExpression left;
  final BinaryOperator operator;
  final EffectExpression right;

  @override
  num evaluate(EffectScope scope) {
    // Short-circuit logic so a guarded side is never evaluated.
    if (operator == BinaryOperator.and) {
      return left.evaluate(scope) != 0 && right.evaluate(scope) != 0 ? 1 : 0;
    }
    if (operator == BinaryOperator.or) {
      return left.evaluate(scope) != 0 || right.evaluate(scope) != 0 ? 1 : 0;
    }
    return operator.apply(left.evaluate(scope), right.evaluate(scope));
  }

  @override
  Iterable<EffectRef> get references => [
    ...left.references,
    ...right.references,
  ];
}

/// `condition ? whenTrue : whenFalse`.
class Conditional extends EffectExpression {
  const Conditional(this.condition, this.whenTrue, this.whenFalse);
  final EffectExpression condition;
  final EffectExpression whenTrue;
  final EffectExpression whenFalse;

  @override
  num evaluate(EffectScope scope) => condition.evaluate(scope) != 0
      ? whenTrue.evaluate(scope)
      : whenFalse.evaluate(scope);

  @override
  Iterable<EffectRef> get references => [
    ...condition.references,
    ...whenTrue.references,
    ...whenFalse.references,
  ];
}

/// Built-in functions (expressionBuilder.js `standardBuiltIns`).
enum BuiltIn {
  floor(1),
  round(1),
  ceil(1),
  abs(1),
  min(2),
  max(2),
  clamp(3),
  rand(0),
  roll(1);

  const BuiltIn(this.arity);

  /// Number of arguments the function takes.
  final int arity;
}

/// A call to a [BuiltIn].
class Call extends EffectExpression {
  const Call(this.function, this.arguments);
  final BuiltIn function;
  final List<EffectExpression> arguments;

  @override
  num evaluate(EffectScope scope) {
    num arg(int i) => arguments[i].evaluate(scope);
    return switch (function) {
      BuiltIn.floor => arg(0).floor(),
      BuiltIn.round => arg(0).round(),
      BuiltIn.ceil => arg(0).ceil(),
      BuiltIn.abs => arg(0).abs(),
      BuiltIn.min => math.min(arg(0), arg(1)),
      BuiltIn.max => math.max(arg(0), arg(1)),
      BuiltIn.clamp => arg(0).clamp(arg(1), arg(2)),
      BuiltIn.rand => scope.nextDouble(),
      // rollPercentage(chance): true with chance% probability.
      BuiltIn.roll => scope.nextDouble() * 100 < arg(0) ? 1 : 0,
    };
  }

  @override
  Iterable<EffectRef> get references => [
    for (final argument in arguments) ...argument.references,
  ];
}

// --- Parsing ---------------------------------------------------------------

enum _TokenType { number, identifier, operator, end }

class _Token {
  const _Token(this.type, this.text, this.offset);
  final _TokenType type;
  final String text;
  final int offset;
}

List<_Token> _tokenize(String source) {
  const twoCharOperators = {'==', '!=', '<=', '>=', '&&', '||'};
  const oneCharOperators = '+-*/%<>!?:(),';
  final tokens = <_Token>[];
  var i = 0;
  bool isDigit(int c) => c >= 0x30 && c <= 0x39;
  bool isIdentStart(int c) =>
      (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || c == 0x5f;
  while (i < source.length) {
    final c = source.codeUnitAt(i);
    if (c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d) {
      i++;
      continue;
    }
    final start = i;
    if (isDigit(c) || (c == 0x2e && i + 1 < source.length)) {
      while (i < source.length &&
          (isDigit(source.codeUnitAt(i)) || source.codeUnitAt(i) == 0x2e)) {
        i++;
      }
      tokens.add(_Token(_TokenType.number, source.substring(start, i), start));
      continue;
    }
    if (isIdentStart(c)) {
      // Dotted names (`s.modifier.x`) are one token.
      while (i < source.length) {
        final d = source.codeUnitAt(i);
        if (isIdentStart(d) || isDigit(d) || d == 0x2e) {
          i++;
        } else {
          break;
        }
      }
      tokens.add(
        _Token(_TokenType.identifier, source.substring(start, i), start),
      );
      continue;
    }
    if (i + 1 < source.length &&
        twoCharOperators.contains(source.substring(i, i + 2))) {
      tokens.add(_Token(_TokenType.operator, source.substring(i, i + 2), i));
      i += 2;
      continue;
    }
    if (oneCharOperators.contains(source[i])) {
      tokens.add(_Token(_TokenType.operator, source[i], i));
      i++;
      continue;
    }
    throw FormatException('Unexpected character in expression', source, i);
  }
  tokens.add(_Token(_TokenType.end, '', source.length));
  return tokens;
}

/// Binding power of each binary operator, loosest first.
const _binaryPrecedence = <String, (int, BinaryOperator)>{
  '||': (1, BinaryOperator.or),
  '&&': (2, BinaryOperator.and),
  '==': (3, BinaryOperator.equal),
  '!=': (3, BinaryOperator.notEqual),
  '<': (4, BinaryOperator.less),
  '<=': (4, BinaryOperator.lessOrEqual),
  '>': (4, BinaryOperator.greater),
  '>=': (4, BinaryOperator.greaterOrEqual),
  '+': (5, BinaryOperator.add),
  '-': (5, BinaryOperator.subtract),
  '*': (6, BinaryOperator.multiply),
  '/': (6, BinaryOperator.divide),
  '%': (6, BinaryOperator.modulo),
};

class _Parser {
  _Parser(this.source) : _tokens = _tokenize(source);

  final String source;
  final List<_Token> _tokens;
  int _index = 0;

  _Token get _peek => _tokens[_index];

  _Token _next() => _tokens[_index++];

  Never _fail(String message, [_Token? token]) {
    throw FormatException(message, source, (token ?? _peek).offset);
  }

  void _expect(String operator) {
    final token = _next();
    if (token.type != _TokenType.operator || token.text != operator) {
      _fail('Expected "$operator"', token);
    }
  }

  EffectExpression parseExpression() {
    final expression = _parseConditional();
    if (_peek.type != _TokenType.end) _fail('Unexpected token');
    return expression;
  }

  EffectExpression _parseConditional() {
    final condition = _parseBinary(1);
    if (_peek.type == _TokenType.operator && _peek.text == '?') {
      _next();
      final whenTrue = _parseConditional();
      _expect(':');
      final whenFalse = _parseConditional();
      return Conditional(condition, whenTrue, whenFalse);
    }
    return condition;
  }

  EffectExpression _parseBinary(int minPrecedence) {
    var left = _parseUnary();
    while (_peek.type == _TokenType.operator) {
      final entry = _binaryPrecedence[_peek.text];
      if (entry == null || entry.$1 < minPrecedence) break;
      _next();
      final right = _parseBinary(entry.$1 + 1);
      left = Binary(left, entry.$2, right);
    }
    return left;
  }

  EffectExpression _parseUnary() {
    if (_peek.type == _TokenType.operator) {
      if (_peek.text == '-') {
        _next();
        return Unary(UnaryOperator.negate, _parseUnary());
      }
      if (_peek.text == '!') {
        _next();
        return Unary(UnaryOperator.not, _parseUnary());
      }
    }
    return _parsePrimary();
  }

  EffectExpression _parsePrimary() {
    final token = _next();
    switch (token.type) {
      case _TokenType.number:
        final value = num.tryParse(token.text);
        if (value == null) _fail('Bad number', token);
        return Literal(value);
      case _TokenType.identifier:
        if (_peek.type == _TokenType.operator && _peek.text == '(') {
          return _parseCall(token);
        }
        if (token.text == 'true') return const Literal(1);
        if (token.text == 'false') return const Literal(0);
        // Melvor's numberMultiplier, which the game mode sets.
        if (token.text == 'hpMultiplier') {
          return const Reference(NumberMultiplierRef());
        }
        return Reference(_resolveReference(token));
      case _TokenType.operator:
        if (token.text == '(') {
          final inner = _parseConditional();
          _expect(')');
          return inner;
        }
        _fail('Unexpected "${token.text}"', token);
      case _TokenType.end:
        _fail('Unexpected end of expression', token);
    }
  }

  EffectExpression _parseCall(_Token name) {
    final function = BuiltIn.values.asNameMap()[name.text];
    if (function == null) _fail('Unknown function "${name.text}"', name);
    _expect('(');
    final arguments = <EffectExpression>[];
    if (!(_peek.type == _TokenType.operator && _peek.text == ')')) {
      arguments.add(_parseConditional());
      while (_peek.type == _TokenType.operator && _peek.text == ',') {
        _next();
        arguments.add(_parseConditional());
      }
    }
    _expect(')');
    if (arguments.length != function.arity) {
      _fail('${function.name} takes ${function.arity} arguments', name);
    }
    return Call(function, arguments);
  }

  EffectRef _resolveReference(_Token token) {
    final parts = token.text.split('.');
    String single() {
      if (parts.length != 2) _fail('Expected "${parts[0]}.<name>"', token);
      return parts[1];
    }

    switch (parts[0]) {
      case 'ignoreChance':
        if (parts.length == 1) return const IgnoreChanceRef();
      case 'p' || 'param':
        return ParameterRef(single());
      case 'statGroup':
        return StatGroupRef(single());
      case 'applicatorParam':
        return ApplicatorParameterRef(single());
      case 'd' || 'damage':
        return DamageGroupRef(single());
      case 's' || 'self':
        return _characterRef(EffectCharacter.self, parts, token);
      case 't' || 'target':
        return _characterRef(EffectCharacter.target, parts, token);
      case 'sc' || 'sourceCharacter':
        return _characterRef(EffectCharacter.source, parts, token);
    }
    _fail('Unknown reference "${token.text}"', token);
  }

  CharacterRef _characterRef(
    EffectCharacter character,
    List<String> parts,
    _Token token,
  ) {
    final rest = parts.sublist(1);
    if (rest.length == 1) {
      switch (rest[0]) {
        case 'hitpoints':
          return CharacterRef(character, CharacterProperty.hitpoints);
        case 'isBoss':
          return CharacterRef(character, CharacterProperty.isBoss);
      }
    }
    if (rest.length >= 2) {
      // `modifier.ns.name` names a modifier in another namespace; modifiers
      // are keyed by local name here, so the namespace is dropped.
      final key = rest.last;
      switch (rest[0]) {
        case 'modifier':
          return CharacterRef(character, CharacterProperty.modifier, key);
        case 'stats':
          // `stats.evasion.melee` reads one evasion rating.
          final stat = rest.length == 3 ? '${rest[1]}.$key' : key;
          return CharacterRef(character, CharacterProperty.stat, stat);
        case 'levels':
          return CharacterRef(character, CharacterProperty.level, key);
        case 'abyssalLevels':
          return CharacterRef(character, CharacterProperty.abyssalLevel, key);
        case 'equipStats':
          return CharacterRef(character, CharacterProperty.equipStat, key);
      }
    }
    _fail('Unknown character reference "${token.text}"', token);
  }
}
