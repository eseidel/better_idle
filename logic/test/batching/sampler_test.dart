import 'dart:math';

import 'package:logic/src/batching/sampler.dart';
import 'package:test/test.dart';

/// Binomial(n, p) probabilities for 0..n, by the pmf recurrence in log
/// space so large n does not underflow.
List<double> binomialPmf(int n, double p) {
  final logs = List<double>.filled(n + 1, 0);
  logs[0] = n * log(1 - p);
  for (var k = 0; k < n; k++) {
    logs[k + 1] = logs[k] + log((n - k) / (k + 1)) + log(p / (1 - p));
  }
  return [for (final l in logs) exp(l)];
}

/// Pearson's chi-squared test that [observed] counts come from
/// [probabilities], merging sparse bins. Fails only at the 0.1% level, and
/// every test uses a fixed seed, so these are deterministic.
void expectFits(List<int> observed, List<double> probabilities) {
  final total = observed.fold<int>(0, (a, b) => a + b);
  final bins = <(double, int)>[];
  var expected = 0.0;
  var count = 0;
  for (var i = 0; i < observed.length; i++) {
    expected += probabilities[i] * total;
    count += observed[i];
    if (expected >= 5) {
      bins.add((expected, count));
      expected = 0;
      count = 0;
    }
  }
  if (bins.isEmpty) {
    bins.add((expected, count));
  } else if (expected > 0 || count > 0) {
    final (e, c) = bins.removeLast();
    bins.add((e + expected, c + count));
  }
  var statistic = 0.0;
  for (final (e, c) in bins) {
    statistic += (c - e) * (c - e) / e;
  }
  final df = max(1, bins.length - 1);
  // Wilson-Hilferty approximation of the chi-squared 99.9th percentile.
  final h = 2 / (9 * df);
  final critical = df * pow(1 - h + 3.09 * sqrt(h), 3);
  expect(
    statistic,
    lessThan(critical),
    reason: 'chi-squared $statistic over $df degrees of freedom',
  );
}

List<int> histogram(Iterable<int> values, int size) {
  final counts = List<int>.filled(size, 0);
  for (final v in values) {
    counts[v]++;
  }
  return counts;
}

void main() {
  const draws = 20000;

  group('binomial', () {
    for (final (n, p) in [
      (10, 0.3),
      (50, 0.9),
      (1000, 0.3),
      (5000, 0.02),
      (100000, 0.5),
      // A rare drop over a long stretch: mostly 0, sometimes 1 or 2.
      (3000, 1e-4),
    ]) {
      test('matches Binomial($n, $p)', () {
        final sampler = Sampler(Random(n));
        final samples = List.generate(draws, (_) => sampler.binomial(n, p));
        for (final s in samples) {
          expect(s, inInclusiveRange(0, n));
        }
        expectFits(histogram(samples, n + 1), binomialPmf(n, p));
      });
    }

    test('handles the edges', () {
      final sampler = Sampler(Random(1));
      expect(sampler.binomial(0, 0.5), 0);
      expect(sampler.binomial(100, 0), 0);
      expect(sampler.binomial(100, 1), 100);
      expect(sampler.binomial(1 << 40, 0), 0);
      expect(() => sampler.binomial(-1, 0.5), throwsArgumentError);
    });

    test('a huge n keeps the right mean', () {
      final sampler = Sampler(Random(7));
      const n = 1 << 40;
      const p = 1e-6;
      final mean =
          List.generate(
            200,
            (_) => sampler.binomial(n, p),
          ).reduce((a, b) => a + b) /
          200;
      // Standard error of the mean is sqrt(n p / 200), about 74.
      expect(mean, closeTo(n * p, 400));
    });
  });

  group('geometric', () {
    for (final p in [0.5, 0.1, 0.001]) {
      test('matches Geometric($p)', () {
        final sampler = Sampler(Random((1 / p).round()));
        const size = 20000;
        final samples = List.generate(draws, (_) => sampler.geometric(p));
        final capped = [for (final s in samples) min(s, size - 1)];
        final probabilities = [
          for (var k = 0; k < size - 1; k++) pow(1 - p, k) * p,
          pow(1 - p, size - 1).toDouble(),
        ];
        expectFits(histogram(capped, size), probabilities);
      });
    }

    test('handles the edges', () {
      final sampler = Sampler(Random(1));
      expect(sampler.geometric(1), 0);
      expect(sampler.geometric(0, cap: 99), 99);
      // The default cap is 2^52 on every platform (not `1 << 52`, which
      // is 0 under dart2js).
      expect(sampler.geometric(0), 4503599627370496);
      expect(sampler.geometric(1e-12, cap: 10), lessThanOrEqualTo(10));
    });
  });

  group('multinomial', () {
    test("counts sum to n and match each outcome's binomial", () {
      final sampler = Sampler(Random(3));
      const weights = [1.0, 2.0, 0.0, 7.0];
      const n = 40;
      final firsts = <int>[];
      final lasts = <int>[];
      for (var i = 0; i < draws; i++) {
        final counts = sampler.multinomial(n, weights);
        expect(counts.reduce((a, b) => a + b), n);
        expect(counts[2], 0);
        firsts.add(counts[0]);
        lasts.add(counts[3]);
      }
      expectFits(histogram(firsts, n + 1), binomialPmf(n, 0.1));
      expectFits(histogram(lasts, n + 1), binomialPmf(n, 0.7));
    });
  });

  group('sumOfUniformInts', () {
    List<double> exactSumPmf(int n, int min, int max) {
      // Convolve n uniforms on min..max.
      final span = max - min + 1;
      var pmf = [1.0];
      for (var i = 0; i < n; i++) {
        final next = List<double>.filled(pmf.length + span - 1, 0);
        for (var j = 0; j < pmf.length; j++) {
          for (var v = 0; v < span; v++) {
            next[j + v] += pmf[j] / span;
          }
        }
        pmf = next;
      }
      return pmf;
    }

    for (final (n, lo, hi) in [(3, 1, 6), (40, 1, 4), (200, 0, 2)]) {
      test('matches the sum of $n uniforms on $lo..$hi', () {
        final sampler = Sampler(Random(n));
        final samples = List.generate(
          draws,
          (_) => sampler.sumOfUniformInts(n, lo, hi) - n * lo,
        );
        final pmf = exactSumPmf(n, lo, hi);
        expectFits(histogram(samples, pmf.length), pmf);
      });
    }

    test('handles a fixed value', () {
      expect(Sampler(Random(1)).sumOfUniformInts(10, 3, 3), 30);
      expect(Sampler(Random(1)).sumOfUniformInts(0, 1, 9), 0);
    });
  });

  test('gamma and beta have the right means', () {
    final sampler = Sampler(Random(11));
    double meanOf(double Function() draw) =>
        List.generate(draws, (_) => draw()).reduce((a, b) => a + b) / draws;
    // Gamma(k) has mean k and variance k; Beta(a, b) mean a / (a + b).
    expect(meanOf(() => sampler.gamma(0.5)), closeTo(0.5, 0.03));
    expect(meanOf(() => sampler.gamma(30)), closeTo(30, 0.2));
    expect(meanOf(() => sampler.beta(3, 7)), closeTo(0.3, 0.01));
  });
}
