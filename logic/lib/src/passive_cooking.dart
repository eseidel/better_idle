import 'package:logic/src/tick.dart';

/// The fewest ticks a passive cook takes: Melvor's 250ms floor
/// (`Cooking.getRecipePassiveCookingInterval`), rounded up to whole ticks.
const Tick minPassiveCookingTicks = 3;
