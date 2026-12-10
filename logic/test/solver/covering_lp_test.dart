import 'package:logic/src/solver/lp/covering_lp.dart';
import 'package:test/test.dart';

CoveringLpSolution _solve(
  List<double> costs,
  List<List<double>> rows,
  List<double> demands,
) {
  final result = solveCoveringLp(costs: costs, rows: rows, demands: demands);
  return result as CoveringLpSolution;
}

void main() {
  group('solveCoveringLp', () {
    test('one row, picks the cheapest column per unit', () {
      // Column 0 gives 2 per unit cost, column 1 gives 3: use column 1.
      final s = _solve(
        [1, 1],
        [
          [2, 3],
        ],
        [12],
      );
      expect(s.objective, closeTo(4, 1e-9));
      expect(s.allocation, [closeTo(0, 1e-9), closeTo(4, 1e-9)]);
      expect(s.shadowPrices.single, closeTo(1 / 3, 1e-9));
    });

    test('two rows that one column covers together', () {
      // x0 covers row 0 only, x1 row 1 only, x2 both at half the rate.
      // Rows need 10 each: x0 + x1 = 20, x2 alone = 20 (10 / 0.5 each),
      // mixing is no better; the optimum is 20.
      final s = _solve(
        [1, 1, 1],
        [
          [1, 0, 0.5],
          [0, 1, 0.5],
        ],
        [10, 10],
      );
      expect(s.objective, closeTo(20, 1e-9));
    });

    test('a shared column beats separate ones', () {
      // Chopping (x1) gives logs and WC XP; burning (x0) eats a log for FM
      // XP. Woodcutting 10 XP and Firemaking 10 XP from no logs.
      //   rows: FM xp, WC xp, logs >= 0
      final s = _solve(
        [1, 1],
        [
          [2, 0], // FM xp per tick
          [0, 1], // WC xp per tick
          [-1, 1], // logs: burning uses 1, chopping makes 1
        ],
        [10, 10, 0],
      );
      // Burn 5 ticks (10 FM xp, 5 logs) needs 5 logs; chop 10 ticks (10 WC
      // xp, 10 logs) covers it. Total 15.
      expect(s.objective, closeTo(15, 1e-9));
      expect(s.allocation[0], closeTo(5, 1e-9));
      expect(s.allocation[1], closeTo(10, 1e-9));
    });

    test('item rows force producers when nothing is in stock', () {
      // Only burning earns the goal XP, and it needs logs.
      final s = _solve(
        [1, 1],
        [
          [2, 0],
          [-1, 1],
        ],
        [10, 0],
      );
      expect(s.objective, closeTo(10, 1e-9));
    });

    test('stock in hand lowers the bound', () {
      // Same, with 5 logs already banked: chop nothing.
      final s = _solve(
        [1, 1],
        [
          [2, 0],
          [-1, 1],
        ],
        [10, -5],
      );
      expect(s.objective, closeTo(5, 1e-9));
      expect(s.allocation[1], closeTo(0, 1e-9));
    });

    test('zero demand needs nothing', () {
      final s = _solve(
        [1],
        [
          [1],
        ],
        [0],
      );
      expect(s.objective, 0);
      expect(s.allocation, [0]);
    });

    test('reports infeasible when no column meets a demand', () {
      final result = solveCoveringLp(
        costs: [1],
        rows: [
          [1],
          [0],
        ],
        demands: [1, 1],
      );
      expect(result, isA<CoveringLpInfeasible>());
    });

    test('reports infeasible when an input can only be consumed', () {
      final result = solveCoveringLp(
        costs: [1],
        rows: [
          [1],
          [-1],
        ],
        demands: [1, 0],
      );
      expect(result, isA<CoveringLpInfeasible>());
    });

    test('rejects non-positive costs and ragged rows', () {
      expect(
        () => solveCoveringLp(
          costs: [0],
          rows: [
            [1],
          ],
          demands: [1],
        ),
        throwsArgumentError,
      );
      expect(
        () => solveCoveringLp(
          costs: [1, 1],
          rows: [
            [1],
          ],
          demands: [1],
        ),
        throwsArgumentError,
      );
      expect(
        () => solveCoveringLp(
          costs: [1],
          rows: [
            [1],
          ],
          demands: [1, 2],
        ),
        throwsArgumentError,
      );
    });

    test('degenerate problems terminate', () {
      // Several identical columns and redundant rows.
      final s = _solve(
        [1, 1, 1, 1],
        [
          [1, 1, 1, 1],
          [1, 1, 1, 1],
          [2, 2, 2, 2],
        ],
        [4, 4, 8],
      );
      expect(s.objective, closeTo(4, 1e-9));
    });
  });
}
