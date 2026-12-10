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
| Attack timers rounded to ticks two ways; now one `attackIntervalTicks` (#964) | #994 |
| Batched skilling re-derived the mastery token odds and dropped the realm check (#965) | #1001 |
| Requirement lists were parsed four ways and some dropped unknown types (#968); unknown requirements now fail closed | #1010 |
| Golbin Raid's second combat engine (#963): the raid calls the shared `combat_rules.dart` (hit chance, crit, reflect, preservation rolls, auto-eat), `flatAttackDamageBonus`, `prayerPointsForDamageTaken`, `HpRegenParams` and `EffectRound.situationalDamageModifier`; all four combatant views share `CombatantStatsView` | #1022, #1069, #1073, #1062, #1083, #1098 |
| Township's `can*` checks returned a reason; now `cannot...Reason`. `categoryOf`/`inputsOf`/`outputsOf` are `...For` like the rest, and unknown ids fall back to `MelvorId.name` (#973) | #1136 |
| Agility had its own build-cost type and afford/pay code; it now uses `ItemCurrencyCosts` (`data/item_costs.dart`) and `ItemCurrencyPayments` (`item_currency_payments.dart`, which adds `canAfford`) (#967) | #1118 |
| The combat triangle was looked up separately by the player's, the monster's and the familiars' attacks in one event, and the player's damage modifier against the monster was written out four times (two in the raid); now `CombatRound.triangle` and `CombatRound`/`RaidRound.playerDamageModifier` (#966) | #1126 |
| About 35 call sites built the same `createActionModifierProvider(action, ConditionContext.empty, null)`; they now call `GlobalState.skillModifiers(action)`, the one place to cache it later (#972) | #1129 |
| The UI's action lock labels and Alt. Magic's spell locks re-checked levels (and skipped the realm); logic now returns a typed `ActionLock` (`GlobalState.actionLock`) that `levelRequirementText` words. The farming screen re-checked plot costs; logic has `cannotUnlockPlotReason`. Hard-coded tick lengths use `msPerTick` (#969, part) | #1134, #1135 |
| Public API only tests used: `applyPercentBonus` and `AttackStyle.isMelee`/`isRanged`/`isMagic` are gone; `nextBankSlotCost`, `hasAbyssalProgress` and `setAllItemsLocked` are `@visibleForTesting`. consume_ticks wrote "add to bank, count it gained" five times, Excavation's action XP by hand and the preservation spend twice; now `addSkillProduct`, `addActionXp` and `_spendInputs` (#974, part) | #1139, #1142 |
| The player's attack interval skipped Melvor's 50 ms rounding and 250 ms floor that monsters used; both share `computeAttackIntervalMs` | #1056 |

## Open, in proposed order

Bugs come first, because the duplication has already let the copies drift
apart. Behavior-preserving refactors come next, cheapest first.

1. **Township and shop costs** (#967, step 3). `canAffordTownshipCosts`
   and `ResolvedShopCost` (`List<(Currency,int)>`) are still their own
   cost shapes; decide whether they fit `ItemCurrencyCosts`.
2. **Agility slot unlock in the UI** (#969, last part). The obstacle slot
   card compares Agility and abyssal levels by hand; logic keeps
   `_agilitySlotRequirements` private and only exposes the pillar version.
3. **Per-skill `is` chains and triplicated input checks** (#971). The
   chains are in `completeAction`, `effectiveInputs` and
   `cannotStartReason`. This is the action/skill-state design problem in
   [action_capabilities.md](action_capabilities.md) showing up again. Fix:
   a start-blocker hook on `SkillAction`, and a shared input check.
4. **Split `GlobalState`** (#970). Move feature groups into
   `extension ... on GlobalState` in feature files, following the existing
   archaeology, cartography and harvesting pattern. Start with agility,
   then potions, farming, township and equipment, each when no open PR
   touches that region. This is the main fix for the merge conflicts:
   nearly every lane edits `state.dart`.
5. **Small duplications** (#974). Left: the tablet XP formula copied in
   `skill_batch.dart` (the woodcutting to firemaking XP is #1140).
6. **Reflect damage skips the situational modifiers** (#1127), a drift
   bug found while doing #966.
7. **Rename `parseEntryRequirements`** (#1037) once #936 has landed.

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
