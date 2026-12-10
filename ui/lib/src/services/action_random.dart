import 'dart:math';

import 'package:scoped_deps/scoped_deps.dart';

/// The randomness a UI action rolls with when it isn't given its own: a
/// raid offer drawn, a chest opened, an item stolen.
///
/// The app uses an unseeded [Random]; the widget-test harness provides a
/// seeded one, so a tap that rolls does the same thing every run.
final ScopedRef<Random> actionRandomRef = create(Random.new);

/// [actionRandomRef] in the current scope, or a fresh unseeded [Random]
/// outside one (an action built by a unit test).
Random get actionRandom => read(actionRandomRef, orElse: Random.new);
