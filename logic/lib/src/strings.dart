import 'dart:math';

import 'package:intl/intl.dart';

String _rounded(int whole, int part, int units, String unitName) {
  var absWhole = whole.abs();
  final partial = part / units;
  final sign = whole.sign;
  if (partial >= 0.5) {
    absWhole += 1;
  }
  // zero uses pluralization in english
  final plural = absWhole == 1 ? '' : 's';
  return '${sign * absWhole} $unitName$plural';
}

/// Create an approximate string for the given tick count.
///
/// This is a convenience wrapper around [approximateDuration] that converts
/// ticks to a Duration first. One tick = 100ms.
String approximateDurationFromTicks(int ticks) {
  // 1 tick = 100ms, so ticks * 100 = milliseconds
  return approximateDuration(Duration(milliseconds: ticks * 100));
}

/// Formats a tick count as duration with ticks in parentheses.
///
/// Example: "29 days (24,933,018 ticks)"
String durationStringWithTicks(int ticks) {
  final duration = approximateDurationFromTicks(ticks);
  final tickStr = preciseNumberString(ticks);
  return '$duration ($tickStr ticks)';
}

/// Formats a signed tick delta as duration with ticks in parentheses.
///
/// Example: "+11 minutes (+6,601 ticks)" or "-11 minutes (-6,601 ticks)"
String signedDurationStringWithTicks(int ticks) {
  final duration = approximateDurationFromTicks(ticks.abs());
  final sign = ticks >= 0 ? '+' : '-';
  final tickStr = preciseNumberString(ticks.abs());
  return '$sign$duration ($sign$tickStr ticks)';
}

/// Create an approximate string for the given [duration].
/// Rounds to the nearest unit and shows a single unit (e.g., "2 days").
String approximateDuration(Duration duration) {
  final d = duration; // Save some typing.
  if (d.inDays.abs() > 0) {
    final absDays = d.inDays.abs();
    final absHours = d.inHours.abs() - (absDays * 24);
    return _rounded(d.inDays, absHours, 24, 'day');
  } else if (d.inHours.abs() > 0) {
    final absHours = d.inHours.abs();
    final absMinutes = d.inMinutes.abs() - (absHours * 60);
    return _rounded(d.inHours, absMinutes, 60, 'hour');
  } else if (d.inMinutes.abs() > 0) {
    final absMinutes = d.inMinutes.abs();
    final absSeconds = d.inSeconds.abs() - (absMinutes * 60);
    return _rounded(d.inMinutes, absSeconds, 60, 'minute');
  } else {
    final absSeconds = d.inSeconds.abs();
    final absMilliseconds = d.inMilliseconds.abs() - (absSeconds * 1000);
    return _rounded(d.inSeconds, absMilliseconds, 1000, 'second');
  }
}

/// Formats a duration as a compact string showing two units of precision.
/// Examples: "3d 12h", "5h 30m", "45m", "30s"
String compactDuration(Duration duration) {
  final days = duration.inDays;
  final hours = duration.inHours % 24;
  final minutes = duration.inMinutes % 60;
  final seconds = duration.inSeconds % 60;

  if (days > 0) {
    return hours > 0 ? '${days}d ${hours}h' : '${days}d';
  } else if (hours > 0) {
    return minutes > 0 ? '${hours}h ${minutes}m' : '${hours}h';
  } else if (minutes > 0) {
    return seconds > 0 ? '${minutes}m ${seconds}s' : '${minutes}m';
  } else {
    return '${seconds}s';
  }
}

/// Formats a tick count as a compact duration string.
/// Examples: "3d 12h", "5h 30m", "45m"
String compactDurationFromTicks(int ticks) {
  return compactDuration(Duration(milliseconds: ticks * 100));
}

/// How [approximateCountString] shortens large numbers (Melvor's
/// `formatNumberSetting`, `formatNumber` in utils.js).
enum CountStyle {
  /// K from 10,000 and M from 1,000,000: short enough for a bank cell.
  compact('Compact', '12K, 3M'),

  /// Melvor's default (`ShowThousands`): K from 100,000, M from 10 million,
  /// B from 10 billion, T from 10 trillion.
  thousands('Melvor', '12,345, 123K, 12M'),

  /// Every digit, never shortened.
  full('Full', '12,345,678');

  const CountStyle(this.label, this.example);

  /// A short name to show the player.
  final String label;

  /// What numbers look like in this style.
  final String example;
}

/// The correct string for a credit value.  Does not include the "GP" suffix.
String approximateCreditString(
  int value, {
  CountStyle style = CountStyle.compact,
}) {
  // For now these are identical, but they may diverge in the future.
  return approximateCountString(value, style: style);
}

final _grouped = NumberFormat('#,###');

/// The correct string for a count value, shortened per [style]. Values
/// are truncated, never rounded up, so "999K" is never really a million.
String approximateCountString(
  int value, {
  CountStyle style = CountStyle.compact,
}) {
  String unit(int divisor, String suffix) =>
      '${_grouped.format(value ~/ divisor)}$suffix';
  switch (style) {
    case CountStyle.compact:
      if (value >= 1000000) return unit(1000000, 'M');
      if (value >= 10000) return unit(1000, 'K');
    case CountStyle.thousands:
      // Melvor caps at ">999T"; its T band divides by a billion, a bug we
      // don't copy.
      if (value >= 1000000000000000) return '>999T';
      if (value >= 10000000000000) return unit(1000000000000, 'T');
      if (value >= 10000000000) return unit(1000000000, 'B');
      if (value >= 10000000) return unit(1000000, 'M');
      if (value >= 100000) return unit(1000, 'K');
    case CountStyle.full:
      break;
  }
  return _grouped.format(value);
}

/// The correct string for a precise number value.
String preciseNumberString(int value) => NumberFormat('#,##0').format(value);

/// [value] to at most two decimal places, for fractional amounts such as
/// the mastery XP one action grants.
String fractionalNumberString(double value) =>
    NumberFormat('#,##0.##').format(value);

String signedCountString(int value) {
  if (value == 0) {
    return '0';
  }
  if (value > 0) {
    return '+${approximateCountString(value)}';
  }
  // Negative values already have a minus sign.
  return approximateCountString(value);
}

/// Formats a decimal value (0.0-1.0) as a percentage string.
/// Example: 0.5 → "50%"
String percentToString(double value) {
  return '${(value * 100).toStringAsFixed(0)}%';
}

/// Formats progress toward a goal (0.0-1.0) as a percentage string, cutting
/// off extra digits rather than rounding, so a goal never looks reached early.
/// Example: 0.499 → "49%"
String progressPercentString(double progress, {int decimals = 0}) {
  final scale = pow(10, decimals);
  // The nudge undoes floating point error: 0.29 * 100 is 28.999999999999996.
  final truncated = (progress * 100 * scale + 1e-6).floor() / scale;
  return '${truncated.toStringAsFixed(decimals)}%';
}

/// Formats a percentage value (0-100) as a percentage string.
/// Example: 80.0 → "80%"
String percentValueToString(num value) {
  return '${value.toStringAsFixed(0)}%';
}

/// Formats a percentage value with up to [maxDecimals] decimals, dropping
/// trailing zeros: 30.0 → "30%", 2.5 → "2.5%", 0.05 → "0.05%".
String compactPercentString(num value, {int maxDecimals = 2}) {
  var text = value.toStringAsFixed(maxDecimals);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
  return '$text%';
}

/// Formats a percentage value (0-100) as a chance string.
/// Whole numbers omit the decimal: 5.0 → "5%", 0.0 → "0%".
/// Fractional values show one decimal: 2.5 → "2.5%".
String formatChance(double percent) {
  if (percent == percent.roundToDouble()) {
    return '${percent.round()}%';
  }
  return '${percent.toStringAsFixed(1)}%';
}

String signedPercentToString(double value) {
  if (value > 0) {
    return '+${percentToString(value)}';
  }
  return percentToString(value);
}

/// Formats a modifier name from camelCase to readable format.
///
/// Examples:
/// - "skillXP" → "Skill XP"
/// - "currencyGain" → "Currency Gain"
/// - "masteryXP" → "Mastery XP"
String formatModifierName(String name) {
  final result = StringBuffer();
  for (var i = 0; i < name.length; i++) {
    final char = name[i];
    // Add space before uppercase letters (but not at the start)
    if (i > 0 && char.toUpperCase() == char && char.toLowerCase() != char) {
      result.write(' ');
    }
    result.write(i == 0 ? char.toUpperCase() : char);
  }
  return result.toString();
}

/// Formats a DateTime as a human-readable "time ago" string.
///
/// Examples: "Just now", "5 minutes ago", "2 hours ago", "3 days ago"
String timeAgo(DateTime dateTime, {DateTime? now}) {
  now ??= DateTime.timestamp();
  final diff = now.difference(dateTime);

  if (diff.inSeconds < 60) {
    return 'Just now';
  }
  return '${approximateDuration(diff)} ago';
}
