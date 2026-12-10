import 'dart:math';

/// Draws from the distributions batched completions need, using a [Random].
///
/// Resolving n completions at once (logic/doc/batching.md) replaces n
/// Bernoulli rolls with one draw from their sum's distribution. The draws
/// here are exact, not approximations, so a drop with a 1 in 10,000 chance
/// over 3,000 batched completions comes out 0 most of the time and
/// occasionally 1 or 2, exactly as stepping would; only the random sequence
/// differs.
///
/// Each draw costs O(log n) uniforms at most, whatever n is.
class Sampler {
  Sampler(this.random);

  final Random random;

  /// Below this many trials a binomial is drawn by inversion directly.
  static const _inversionLimit = 64;

  /// The number of successes in [n] independent trials that each succeed
  /// with probability [p]: `Binomial(n, p)`.
  int binomial(int n, double p) {
    if (n < 0) throw ArgumentError.value(n, 'n', 'must not be negative');
    if (n == 0 || p <= 0) return 0;
    if (p >= 1) return n;
    // Knuth's reduction (TAOCP 3.4.1, exercise 25): the a-th smallest of n
    // uniforms is Beta(a, n + 1 - a). Comparing it with p tells which side
    // of it the successes lie, leaving a binomial on about half the trials.
    var trials = n;
    var chance = p;
    var successes = 0;
    while (trials > _inversionLimit) {
      final a = 1 + trials ~/ 2;
      final b = trials + 1 - a;
      final x = beta(a.toDouble(), b.toDouble());
      if (x >= chance) {
        // All a-1 uniforms below the a-th could succeed; the rest fail.
        trials = a - 1;
        chance /= x;
      } else {
        // The a uniforms up to the a-th succeed; the rest may.
        successes += a;
        trials = b - 1;
        chance = (chance - x) / (1 - x);
      }
    }
    return successes + _binomialByInversion(trials, chance);
  }

  /// Exact inversion of the binomial CDF, for small [n].
  int _binomialByInversion(int n, double p) {
    if (n == 0 || p <= 0) return 0;
    if (p >= 1) return n;
    // Count failures instead when they are rarer, so the search from zero
    // stays short and q^n does not underflow.
    if (p > 0.5) return n - _binomialByInversion(n, 1 - p);
    final q = 1 - p;
    final ratio = p / q;
    var probability = pow(q, n).toDouble();
    var cumulative = probability;
    final u = random.nextDouble();
    var k = 0;
    while (u >= cumulative && k < n) {
      probability *= ratio * (n - k) / (k + 1);
      k++;
      cumulative += probability;
    }
    return k;
  }

  /// The number of failures before the first success, in trials that each
  /// succeed with probability [p]: `Geometric(p)` on {0, 1, 2, ...}.
  ///
  /// With [p] zero it never succeeds and the result is [cap]. The result is
  /// at most [cap] (by default 2^52, which a double holds exactly; written
  /// out because dart2js shifts in 32 bits, where `1 << 52` is 0).
  int geometric(double p, {int cap = 4503599627370496}) {
    if (p >= 1) return 0;
    if (p <= 0) return cap;
    // 1 - nextDouble() is in (0, 1], so the log is finite.
    final u = 1 - random.nextDouble();
    final failures = (log(u) / _log1p(-p)).floor();
    return failures > cap ? cap : failures;
  }

  /// How many of [n] independent trials land in each outcome, where each
  /// trial lands in outcome i with probability `weights[i]` / total weight:
  /// `Multinomial(n, weights)`. The counts sum to [n].
  List<int> multinomial(int n, List<double> weights) {
    final counts = List<int>.filled(weights.length, 0);
    var remainingWeight = weights.fold<double>(0, (sum, w) => sum + w);
    var remaining = n;
    for (var i = 0; i < weights.length && remaining > 0; i++) {
      if (i == weights.length - 1) {
        counts[i] = remaining;
        break;
      }
      final share = remainingWeight <= 0 ? 0.0 : weights[i] / remainingWeight;
      final count = binomial(remaining, share.clamp(0.0, 1.0));
      counts[i] = count;
      remaining -= count;
      remainingWeight -= weights[i];
    }
    return counts;
  }

  /// The sum of [n] independent integers each uniform on [min]..[max]
  /// inclusive, as stepping `min + random.nextInt(max - min + 1)` [n] times
  /// would give.
  int sumOfUniformInts(int n, int min, int max) {
    if (n <= 0) return 0;
    if (max <= min) return n * min;
    final span = max - min + 1;
    // Few picks: roll them. Many: draw how many land on each value, which
    // costs O(span) binomials rather than n rolls.
    if (n <= span) {
      var total = 0;
      for (var i = 0; i < n; i++) {
        total += random.nextInt(span);
      }
      return n * min + total;
    }
    final perValue = multinomial(n, List<double>.filled(span, 1));
    var total = 0;
    for (var value = 0; value < span; value++) {
      total += value * perValue[value];
    }
    return n * min + total;
  }

  /// `Gamma(shape, 1)`, by Marsaglia and Tsang's method (2000).
  double gamma(double shape) {
    if (shape <= 0) throw ArgumentError.value(shape, 'shape', 'must be > 0');
    if (shape < 1) {
      // Gamma(a) = Gamma(a + 1) * U^(1/a).
      final u = 1 - random.nextDouble();
      return gamma(shape + 1) * pow(u, 1 / shape);
    }
    final d = shape - 1 / 3;
    final c = 1 / sqrt(9 * d);
    while (true) {
      double x;
      double v;
      do {
        x = normal();
        v = 1 + c * x;
      } while (v <= 0);
      v = v * v * v;
      final u = 1 - random.nextDouble();
      if (u < 1 - 0.0331 * x * x * x * x) return d * v;
      if (log(u) < 0.5 * x * x + d * (1 - v + log(v))) return d * v;
    }
  }

  /// `Beta(a, b)`.
  double beta(double a, double b) {
    final x = gamma(a);
    final y = gamma(b);
    return x / (x + y);
  }

  /// A standard normal draw, by the polar Box-Muller method.
  double normal() {
    while (true) {
      final u = 2 * random.nextDouble() - 1;
      final v = 2 * random.nextDouble() - 1;
      final s = u * u + v * v;
      if (s > 0 && s < 1) return u * sqrt(-2 * log(s) / s);
    }
  }

  /// log(1 + x), accurate for small x (no log1p in dart:math).
  static double _log1p(double x) {
    final u = 1 + x;
    if (u == 1) return x;
    return log(u) * x / (u - 1);
  }
}
