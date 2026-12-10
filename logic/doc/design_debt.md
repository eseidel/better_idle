# Design debt after the parallel-lane night (Dec 9-10)

About 300 PRs from 14 parallel lanes landed in one night. Each lane kept its
own diff small, but across lanes the same idea often got built twice. This
note lists what that left behind, where it is, the proposed fix and the
order to fix it in. Each item has an issue. Line numbers are approximate:
the files are moving.

Growth that night (lines added minus removed, `logic/lib` and `ui/lib`):
`state.dart` +2,300 (now about 7,700 lines), `consume_ticks.dart` +1,900
(about 4,900), `golbin_raid/raid_engine.dart` +1,500 (new), `skill_batch.dart`
+1,100 (new), `combat_stats.dart` +850.

## Already fixed

| what | PR |
| --- | --- |
| Archaeology and Cartography paid GP without counting it as GP spent: a second payment path that bypassed `addCurrency` | #953 |
| 14 data parsers each had their own `[{id, quantity}]` loop; they now share `parseItemQuantities` (`data/item_costs.dart`) | #957 |
| The spell selector re-derived `canCastSpell` in the UI; logic now returns a typed `SpellBlocker` | #960 |
| Dead code (`applyMiningTicks`, `ownedPurchasesAffectingSkill`, `resetPlayerHealth`); string modifier lookups that now have typed accessors | #962 |

## Open, in proposed order

Bugs come first, because the duplication has already let the copies drift
apart. Behavior-preserving refactors come next, cheapest first.

1. **Batched skilling drops Melvor mastery tokens for abyssal actions**
   (#965). `skill_batch.dart` re-derives the token odds and lacks
   `rollMasteryToken`'s realm check. Fix: share one `masteryTokenOdds`
   helper between the two paths.
2. **Attack timers round to ticks two ways** (#964). Some sites use
   `ticksFromDuration` (floor) and others `secondsToTicks` (nearest), so a
   2.28 s attack is 22 or 23 ticks depending on which path resets it. Fix:
   one `attackIntervalTicks`, matched to Melvor's timer.
3. **One item-and-currency cost type** (#967). `AgilityBuildCosts` has the
   same shape as `ItemCurrencyCosts` but its own afford and pay code.
   `ItemCurrencyCosts` itself lives in `data/archaeology.dart`. Fix: move it
   to `data/item_costs.dart`, then have agility use it. #953 has already
   made the two payment paths agree.
4. **Requirement parsing** (#968). There are four ways to parse a
   requirement list. Some sites drop requirement types we don't implement,
   which makes the gated thing free. Fix: route every site through
   `parseEntryRequirements`. The behavior-preserving sites go first; the
   sites that currently drop types get one PR each.
5. **UI re-implements unlock checks** (#969). This covers level locks,
   alt-magic locks, farming plot unlock, agility slot unlock and hard-coded
   tick lengths. Fix: logic exposes the query and the UI words the answer,
   as #960 did for spells.
6. **Combat round recomputation** (#966). The combat triangle is computed
   three times per round, and damage-dealt percent twice. Fix: compute
   them once on `CombatRound`.
7. **Golbin Raid's second combat engine** (#963). The raid copies hit
   chance, damage-dealt percent, the combatant views, auto-eat and the ammo
   roll, and its copies have lost rules (protection prayers, dodge, crit,
   reflect, resistance cap). Fix: lift the pure helpers out of
   `consume_ticks.dart` into a shared rules file (behavior-preserving),
   then switch the raid to them one rule per PR, each with a test.
8. **One provider helper** (#972). About 30 call sites build the same
   `createActionModifierProvider(action, ConditionContext.empty, null)`.
   Fix: add `skillModifiers(action)`. It also becomes the single place to
   cache the provider for tick-loop performance.
9. **Per-skill `is` chains and triplicated input checks** (#971). The
   chains are in `completeAction`, `effectiveInputs` and
   `cannotStartReason`. This is the action/skill-state design problem in
   [action_capabilities.md](action_capabilities.md) showing up again. Fix:
   a start-blocker hook on `SkillAction`, and a shared input check.
10. **Split `GlobalState`** (#970). Move feature groups into
    `extension ... on GlobalState` in feature files, following the existing
    archaeology, cartography and harvesting pattern. Start with agility,
    then potions, farming, township and equipment, each when no open PR
    touches that region. This is the main fix for the merge conflicts:
    nearly every lane edits `state.dart`.
11. **Naming** (#973). `can*` methods that return a reason should be
    `cannot...Reason`; settle `xxxOf` vs `xxxFor`.
12. **Small duplications** (#974). The tablet XP formula, the woodcutting
    to firemaking XP, the "give item or mark bank full" sequence and
    test-only public API.

## Patterns behind the debt

- **No shared home for a cross-cutting helper, so the first lane put it
  in its own feature file**, for example `parseItemQuantities` and
  `ItemCurrencyCosts` in archaeology. The next lane didn't find it and
  wrote its own copy. When a helper isn't about the feature it sits in,
  move it to a neutral file (`data/item_costs.dart`, `json.dart`) as soon
  as a second user shows up.
- **The UI deciding game rules.** Whenever the UI needs to know why
  something is locked, logic should return a typed reason and the UI
  should only turn it into words. The UI should never re-check levels,
  costs or requirements itself.
- **A second engine copies a rule's formula instead of calling it.** The
  batch path and Golbin Raid both did this. Once a rule is a pure
  function, both engines can call it. When it is buried in
  `consume_ticks.dart` with a `CombatRound` or builder argument, it gets
  copied. Extract pure rule functions before writing a second caller.
