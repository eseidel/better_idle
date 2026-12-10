import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:meta/meta.dart';

// Generated with tool/xp_table.dart
// From https://wiki.melvoridle.com/w/Experience_Table
final _xpTable = <int>[
  0,
  83,
  174,
  276,
  388,
  512,
  650,
  801,
  969,
  1154,
  1358,
  1584,
  1833,
  2107,
  2411,
  2746,
  3115,
  3523,
  3973,
  4470,
  5018,
  5624,
  6291,
  7028,
  7842,
  8740,
  9730,
  10824,
  12031,
  13363,
  14833,
  16456,
  18247,
  20224,
  22406,
  24815,
  27473,
  30408,
  33648,
  37224,
  41171,
  45529,
  50339,
  55649,
  61512,
  67983,
  75127,
  83014,
  91721,
  101333,
  111945,
  123660,
  136594,
  150872,
  166636,
  184040,
  203254,
  224466,
  247886,
  273742,
  302288,
  333804,
  368599,
  407015,
  449428,
  496254,
  547953,
  605032,
  668051,
  737627,
  814445,
  899257,
  992895,
  1096278,
  1210421,
  1336443,
  1475581,
  1629200,
  1798808,
  1986068,
  2192818,
  2421087,
  2673114,
  2951373,
  3258594,
  3597792,
  3972294,
  4385776,
  4842295,
  5346332,
  5902831,
  6517253,
  7195629,
  7944614,
  8771558,
  9684577,
  10692629,
  11805606,
  13034431,
  14391160,
  15889109,
  17542976,
  19368992,
  21385073,
  23611006,
  26068632,
  28782069,
  31777943,
  35085654,
  38737661,
  42769801,
  47221641,
  52136869,
  57563718,
  63555443,
  70170840,
  77474828,
  85539082,
  94442737,
  104273167,
];

final int maxLevel = _xpTable.length;

/// The highest level a skill reaches in the base game.
const int baseSkillLevelCap = 99;

/// The highest level a skill reaches with Throne of the Herald.
const int throneOfTheHeraldSkillLevelCap = 120;

/// The highest mastery level an action reaches, expansions or not
/// (`Skill.masteryLevelCap` in skill.js).
const int masteryLevelCap = 99;

// Each action stops accumulating mastery xp at level 99.
final int maxMasteryXp = _xpTable[99];

/// Maximum mastery pool XP for a skill is 500,000 multiplied by the total
/// number of actions in that skill.
///
/// Each realm has its own pool, sized by that realm's actions.
int maxMasteryPoolXpForSkill(
  Registries registries,
  Skill skill, {
  Realm realm = Realm.melvor,
}) {
  final actionCount = registries
      .masteryActionsForSkill(skill, realm: realm)
      .length;
  return actionCount * 500000;
}

class XpProgress {
  const XpProgress({
    required this.level,
    required this.progress,
    required this.lastLevelXp,
    required this.nextLevelXp,
  });
  final int level;
  final double progress;
  final int lastLevelXp;
  final int? nextLevelXp;
}

/// How far below a level's start XP still counts as reaching it. Skill and
/// mastery XP are fractional sums, and adding a grant k times drifts from
/// multiplying it by k by about this much, so without the allowance a sum
/// that should land exactly on a level could miss it by a float rounding
/// and level one completion late (and batched play would differ from
/// stepped play).
const double levelXpTolerance = 1e-6;

/// The level [xp] has reached, within [levelXpTolerance]. Skill and mastery
/// XP are fractional (Melvor keeps them as floats), so this takes any
/// number.
int levelForXp(num xp) {
  // Binary search for the last index where _xpTable[index] <= xp.
  var lo = 0;
  var hi = _xpTable.length;
  while (lo < hi) {
    final mid = (lo + hi) >>> 1;
    if (_xpTable[mid] <= xp + levelXpTolerance) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  // lo is now the first index where _xpTable[lo] > xp, so lo-1 is the
  // last index where _xpTable[index] <= xp. Levels are 1-based.
  if (lo == 0) throw StateError('XP is less than all values in table');
  return lo;
}

int startXpForLevel(int level) {
  if (level < 1 || level > maxLevel) {
    throw StateError('Invalid level: $level');
  }
  return _xpTable[level - 1];
}

/// Mastery XP progress, capped at level 99.
XpProgress masteryProgressForXp(num xp) =>
    _progressForXp(xp, maxLevel: masteryLevelCap);

/// Skill XP progress toward [levelCap]; XP past the cap still counts, but
/// the level stops there.
XpProgress skillProgressForXp(num xp, {required int levelCap}) =>
    _progressForXp(xp, maxLevel: levelCap);

XpProgress _progressForXp(num xp, {int? maxLevel}) {
  final effectiveMaxLevel = maxLevel ?? _xpTable.length;
  final level = levelForXp(xp);

  if (level >= effectiveMaxLevel) {
    return XpProgress(
      level: effectiveMaxLevel,
      progress: 1,
      lastLevelXp: startXpForLevel(effectiveMaxLevel),
      nextLevelXp: null,
    );
  }

  final startXp = startXpForLevel(level);
  final nextLevelXp = startXpForLevel(level + 1);
  final progress =
      (xp - startXp).toDouble() / (nextLevelXp - startXp).toDouble();
  return XpProgress(
    level: level,
    progress: progress.clamp(0.0, 1.0),
    lastLevelXp: startXp,
    nextLevelXp: nextLevelXp,
  );
}

/// The highest abyssal level a skill reaches with Into the Abyss
/// (`Skill.maxAbyssalLevelCap` in skill.js). Without it the cap is 1.
const int intoTheAbyssAbyssalLevelCap = 60;

/// The highest level [virtualLevelForXp] reports. Level 200 takes about
/// 270 billion XP, far past anything a save reaches, and the curve must
/// reach abyssal level [intoTheAbyssAbyssalLevelCap] (normal level 158).
const int maxVirtualLevel = 200;

/// Melvor's XP curve continued past the static table, from the formula
/// `ExperienceCalculator` (utils.js) uses: each level adds
/// `floor(level + 300 * 2^(level / 7))`, and the table is a quarter of the
/// running sum. Index `i` is the XP that starts level `i + 1`.
final List<int> _extendedXpTable = () {
  const levels = maxVirtualLevel;
  final table = <int>[0];
  var sum = 0;
  for (var level = 1; level < levels; level++) {
    sum += (level + 300 * pow(2, level / 7)).floor();
    table.add(sum ~/ 4);
  }
  return table;
}();

/// The XP that starts [level] on Melvor's curve, for levels past the static
/// table. Exposed so tests can check the formula against that table.
@visibleForTesting
int formulaXpForLevel(int level) => _extendedXpTable[level - 1];

/// Abyssal levels continue the normal curve from level 99: abyssal level
/// `n` starts at the XP between normal levels 99 and `n + 98`
/// (`AbyssalExperienceCalculator` in utils.js).
const int _abyssalLevelOffset = 98;

/// The abyssal XP that starts abyssal [level], from 1 to
/// [intoTheAbyssAbyssalLevelCap].
int startXpForAbyssalLevel(int level) {
  if (level < 1 || level > intoTheAbyssAbyssalLevelCap) {
    throw StateError('Invalid abyssal level: $level');
  }
  return _extendedXpTable[level + _abyssalLevelOffset - 1] -
      _extendedXpTable[_abyssalLevelOffset];
}

/// The abyssal level [abyssalXp] has earned, up to
/// [intoTheAbyssAbyssalLevelCap]. Within [levelXpTolerance], like
/// [levelForXp].
int abyssalLevelForXp(num abyssalXp) {
  var level = 1;
  while (level < intoTheAbyssAbyssalLevelCap &&
      startXpForAbyssalLevel(level + 1) <= abyssalXp + levelXpTolerance) {
    level++;
  }
  return level;
}

/// The level [xp] has earned with no level cap (`Skill.virtualLevel` in
/// skill.js, `ExperienceCalculator.xpToLevel`), up to [maxVirtualLevel].
/// Within [levelXpTolerance], like [levelForXp]. Shown in place of the
/// capped level when the player asks for virtual levels.
int virtualLevelForXp(num xp) {
  // Binary search for the last level whose start XP is <= xp.
  var lo = 0;
  var hi = _extendedXpTable.length;
  while (lo < hi) {
    final mid = (lo + hi) >>> 1;
    if (_extendedXpTable[mid] <= xp + levelXpTolerance) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return max(lo, 1);
}

/// The abyssal level [abyssalXp] has earned with no level cap
/// (`Skill.virtualAbyssalLevel`), on the same curve as
/// [virtualLevelForXp].
int virtualAbyssalLevelForXp(num abyssalXp) =>
    virtualLevelForXp(abyssalXp + _extendedXpTable[_abyssalLevelOffset]) -
    _abyssalLevelOffset;

/// Abyssal XP progress toward [levelCap].
XpProgress abyssalProgressForXp(num abyssalXp, {required int levelCap}) {
  final level = min(abyssalLevelForXp(abyssalXp), levelCap);
  final start = startXpForAbyssalLevel(level);
  if (level >= levelCap) {
    return XpProgress(
      level: level,
      progress: 1,
      lastLevelXp: start,
      nextLevelXp: null,
    );
  }
  final next = startXpForAbyssalLevel(level + 1);
  return XpProgress(
    level: level,
    progress: ((abyssalXp - start) / (next - start)).clamp(0.0, 1.0),
    lastLevelXp: start,
    nextLevelXp: next,
  );
}

/// Returns the mastery pool XP earned alongside [masteryXp] for one action
/// of a skill at [skillLevel]: 25% of the action's mastery XP, or 50% once
/// the skill is level 99 (Melvor: `Skill.getMasteryXPToAddToPool`), kept
/// fractional like Melvor's float pool.
double masteryPoolXpForMasteryXp(double masteryXp, {required int skillLevel}) =>
    masteryXp * (skillLevel >= 99 ? 0.5 : 0.25);

/// Calculates the amount of mastery XP gained per action from raw values.
/// [actionTime] (seconds) replaces `action.masteryActionTime` when given;
/// [multiplier] is what modifiers scale the result by
/// (`GlobalState.masteryXpMultiplier`).
/// Derived from https://wiki.melvoridle.com/w/Mastery.
///
/// The formula uses mastery **levels** (1-99), not mastery XP values:
/// - playerTotalMasteryLevel: sum of mastery levels across all actions in skill
/// - totalMasteryForSkill: totalItems × 99 (max mastery level)
double calculateMasteryXpPerAction({
  required Registries registries,
  required Masterable action,
  required int unlockedActions,
  required int playerTotalMasteryLevel,
  required int itemMasteryLevel,
  double multiplier = 1, // e.g. 1.1 for +10%
  double? actionTime,
}) {
  // A noMastery recipe earns none (`Cooking.addMasteryXPReward`).
  if (!action.hasMastery) return 0;
  // Every term is over the action's own realm (`Skill.
  // getBaseMasteryXPToAddForAction`).
  final masteryActions = registries.masteryActionsForSkill(
    action.skill,
    realm: action.placement.realm,
  );
  final totalItemsInSkill = masteryActions.length;
  // A skill with no registered actions has no mastery to spread; bail out
  // rather than dividing by zero below.
  if (totalItemsInSkill == 0) return 0;
  final time = actionTime ?? action.masteryActionTime;
  // Total Mastery for Skill = number of items × 99 (max mastery level per item)
  final totalMasteryForSkill = totalItemsInSkill * 99;
  final masteryPortion =
      unlockedActions * (playerTotalMasteryLevel / totalMasteryForSkill);
  final itemPortion = itemMasteryLevel * (totalItemsInSkill / 10);
  final baseValue = masteryPortion + itemPortion;
  // Fractional, neither rounded nor floored, like
  // `Skill.getMasteryXPToAddForAction`.
  return baseValue * time * 0.5 * multiplier;
}
