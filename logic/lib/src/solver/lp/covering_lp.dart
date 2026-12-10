/// A small dense solver for covering linear programs.
///
/// The solver's allocation questions ("how long to spend on each activity to
/// reach these levels with these items") are all of the form
///
///     minimize   sum_j cost_j * x_j
///     subject to sum_j a_ij * x_j >= demand_i   for each row i
///                x_j >= 0
///
/// with every `cost_j > 0` (time spent on an activity). See
/// doc/solver/redesign.md, section 3.
///
/// Positive costs make the dual's origin feasible, so this solves the dual
///
///     maximize   sum_i demand_i * y_i
///     subject to sum_i a_ij * y_i <= cost_j   for each column j
///                y_i >= 0
///
/// with a single-phase tableau simplex and reads the primal solution off the
/// dual's reduced costs. An unbounded dual means the primal is infeasible.
/// The duals `y_i` are the shadow prices: ticks per unit of each row's
/// demand, which is what a policy needs to value XP and items.
///
/// Problems are tens of rows and at most a few hundred columns, so a dense
/// tableau with Bland's rule (which cannot cycle) is fast enough and keeps
/// the code short.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// The result of [solveCoveringLp].
@immutable
sealed class CoveringLpResult {
  const CoveringLpResult();
}

/// No allocation meets every demand: some row has positive demand and no
/// column that contributes to it, after trading off the others.
@immutable
class CoveringLpInfeasible extends CoveringLpResult {
  const CoveringLpInfeasible();
}

/// An optimal allocation.
@immutable
class CoveringLpSolution extends CoveringLpResult {
  const CoveringLpSolution({
    required this.objective,
    required this.allocation,
    required this.shadowPrices,
  });

  /// The minimum total cost.
  final double objective;

  /// The amount of each column in an optimal solution (x_j).
  final List<double> allocation;

  /// Cost per unit of each row's demand at the optimum (the dual y_i).
  final List<double> shadowPrices;
}

const double _eps = 1e-9;

/// Degenerate pivots in a row before the solver falls back to Bland's rule.
const _maxStalledPivots = 50;

/// Solves the covering LP: minimize `costs . x` subject to
/// `rows[i] . x >= demands[i]` and `x >= 0`.
///
/// [rows] is row-major: `rows[i][j]` is `a_ij`. Every row must have
/// `costs.length` entries and every cost must be positive.
CoveringLpResult solveCoveringLp({
  required List<double> costs,
  required List<List<double>> rows,
  required List<double> demands,
}) {
  if (demands.length != rows.length) {
    throw ArgumentError(
      'demands has ${demands.length} entries, expected ${rows.length}',
    );
  }
  for (final row in rows) {
    if (row.length != costs.length) {
      throw ArgumentError(
        'row has ${row.length} entries, expected ${costs.length}',
      );
    }
  }
  return solveSparseCoveringLp(
    costs: costs,
    columns: [
      for (var j = 0; j < costs.length; j++)
        {
          for (var i = 0; i < rows.length; i++)
            if (rows[i][j] != 0) i: rows[i][j],
        },
    ],
    demands: demands,
  );
}

/// [solveCoveringLp] with the constraint matrix given by column:
/// `columns[j][i]` is `a_ij`, listing only the nonzero entries. The stage
/// LP's columns each touch a few of its hundreds of rows, so this skips
/// building and reading a mostly-zero matrix.
CoveringLpResult solveSparseCoveringLp({
  required List<double> costs,
  required List<Map<int, double>> columns,
  required List<double> demands,
}) {
  final columnCount = costs.length;
  final rowCount = demands.length;
  if (columns.length != columnCount) {
    throw ArgumentError(
      'columns has ${columns.length} entries, expected $columnCount',
    );
  }
  for (final cost in costs) {
    if (!(cost > 0)) throw ArgumentError('costs must be positive, got $cost');
  }

  // Dual tableau: one constraint per primal column j, variables are the
  // duals y_i (rowCount of them) then one slack per constraint.
  //   sum_i a_ij y_i + s_j = cost_j
  final width = rowCount + columnCount + 1; // + right-hand side
  final rhs = width - 1;
  final tableau = List.generate(columnCount, (j) {
    final line = Float64List(width);
    for (final MapEntry(key: i, value: a) in columns[j].entries) {
      if (i < 0 || i >= rowCount) {
        throw ArgumentError(
          'column $j has row $i, expected 0..${rowCount - 1}',
        );
      }
      line[i] = a;
    }
    line[rowCount + j] = 1;
    line[rhs] = costs[j];
    return line;
  });
  // Objective row holds reduced costs for maximizing demands . y. The LP
  // is homogeneous in the demands (scaling them scales x and leaves y), so
  // solve with demands scaled to at most 1: the tolerances are absolute,
  // and pivoting noise on demands in the millions (XP to 99) would
  // otherwise pass for an improving column and end in a false
  // "unbounded".
  //
  // Scale by the largest positive demand, what the LP must earn. A
  // negative demand is something already held (a banked item, the GP in
  // hand) and can be far larger: scaling by 1.4 billion GP shrank 93 XP to
  // 6e-8, the item rows' shortfalls fell under the tolerances, and the LP
  // "solved" by cooking soup with no chicken (#937).
  final scale = demands.fold<double>(0, max);
  final unit = scale > 0 ? scale : 1.0;
  final objective = Float64List(width);
  for (var i = 0; i < rowCount; i++) {
    objective[i] = -demands[i] / unit;
  }
  final basis = List<int>.generate(columnCount, (j) => rowCount + j);

  // Dantzig's rule (the most improving column enters) takes far fewer
  // pivots than Bland's on the stage LP's hundreds of columns, but can
  // cycle on a degenerate vertex; after a run of pivots that don't improve
  // the objective, switch to Bland's rule, which cannot.
  var stalled = 0;
  while (true) {
    var entering = -1;
    if (stalled < _maxStalledPivots) {
      var mostNegative = -_eps;
      for (var k = 0; k < rhs; k++) {
        if (objective[k] < mostNegative) {
          mostNegative = objective[k];
          entering = k;
        }
      }
    } else {
      for (var k = 0; k < rhs; k++) {
        if (objective[k] < -_eps) {
          entering = k;
          break;
        }
      }
    }
    if (entering == -1) break;

    // Ratio test; ties go to the lowest basis index (Bland).
    var leaving = -1;
    var bestRatio = double.infinity;
    for (var r = 0; r < columnCount; r++) {
      final coefficient = tableau[r][entering];
      if (coefficient <= _eps) continue;
      final ratio = tableau[r][rhs] / coefficient;
      if (ratio < bestRatio - _eps ||
          (ratio < bestRatio + _eps &&
              leaving != -1 &&
              basis[r] < basis[leaving])) {
        bestRatio = ratio;
        leaving = r;
      }
    }
    // The dual is unbounded, so the primal has no feasible point.
    if (leaving == -1) return const CoveringLpInfeasible();

    stalled = bestRatio > _eps ? 0 : stalled + 1;
    _pivot(tableau, objective, leaving, entering);
    basis[leaving] = entering;
  }

  return CoveringLpSolution(
    objective: objective[rhs] * unit,
    // Primal x_j is the reduced cost of the dual's slack for column j.
    allocation: [
      for (var j = 0; j < columnCount; j++)
        _clean(objective[rowCount + j]) * unit,
    ],
    shadowPrices: _duals(tableau, basis, rowCount, rhs),
  );
}

void _pivot(
  List<Float64List> tableau,
  Float64List objective,
  int pivotRow,
  int pivotColumn,
) {
  final row = tableau[pivotRow];
  final scale = row[pivotColumn];
  // The pivot row stays sparse (each primal column touches a few rows), so
  // eliminate only where it has entries: the same arithmetic, a fraction
  // of the work.
  final nonzero = <int>[];
  for (var k = 0; k < row.length; k++) {
    if (row[k] != 0) {
      row[k] /= scale;
      nonzero.add(k);
    }
  }
  void eliminate(Float64List other) {
    final factor = other[pivotColumn];
    if (factor == 0) return;
    for (final k in nonzero) {
      other[k] -= factor * row[k];
    }
  }

  for (var r = 0; r < tableau.length; r++) {
    if (r != pivotRow) eliminate(tableau[r]);
  }
  eliminate(objective);
}

List<double> _duals(
  List<List<double>> tableau,
  List<int> basis,
  int rowCount,
  int rhs,
) {
  final y = List<double>.filled(rowCount, 0);
  for (var r = 0; r < basis.length; r++) {
    final variable = basis[r];
    if (variable < rowCount) y[variable] = _clean(tableau[r][rhs]);
  }
  return y;
}

/// Rounds pivoting noise around zero to zero.
double _clean(double value) => value.abs() < _eps ? 0 : value;
