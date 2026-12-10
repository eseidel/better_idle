// cspell:ignore Herblore Runecrafting thieving Realmed acion rescoped
// Computes the skill numbers Melvor Idle would give for each setup in
// test/skill_crosscheck/setups.json by running Melvor's own skill code, and
// writes them to test/skill_crosscheck/expected.json for
// test/skill_crosscheck/skill_crosscheck_test.dart to compare against.
//
// Usage (from logic/, with a warm .cache):
//   node tool/skill_crosscheck.mjs [path/to/melvor/web_archive]
//
// The Skill, SkillWithMastery, GatheringSkill, CraftingSkill and
// ArtisanSkill classes (skill.js, artisanSkill.js), each skill's own class
// and MasteryLevelBonus are loaded from the web archive and run as-is. Only
// the game around them is stubbed: the modifier table (summed from gear,
// item synergies, pets, the potion, mastery level bonuses and mastery pool
// bonuses, with the scope-subset matching of
// ModifierTable.doesEntryMatchSet) and the skill's mastery state.
//
// A setup's `modifiers` adds modifier data of its own, for modifiers no
// gear gives (halveSkillInterval) or to reach limits (the 250ms interval).
//
// Not modelled (setups avoid them): shop purchases, Astrology's
// constellation modifiers, built Agility obstacles, Township, summoning
// familiars and synergies, conditional modifiers, and game modes other
// than Standard.

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {
  SparseNumericMap,
  extract,
  loadGameData,
  logicDir,
  lookup,
  modifierEntries,
  own,
  readArchive,
  ScopedModifierTable,
} from './melvor_harness.mjs';

const fixtureDir = path.join(logicDir, 'test/skill_crosscheck');
const data = loadGameData(['items', 'pets', 'modifiers']);

/** Each skill's class, the source file holding it, and its actions' key. */
const skillClasses = {
  Woodcutting: { file: 'woodcutting.js', actions: 'trees', actionClass: 'WoodcuttingTree' },
  Fishing: { file: 'fishing.js', actions: 'fish', actionClass: 'Fish' },
  Mining: { file: 'rockTicking.js', actions: 'rockData', actionClass: 'MiningRock' },
  Thieving: { file: 'thieving2.js', actions: 'npcs', actionClass: 'ThievingNPC' },
  Smithing: { file: 'smithing.js', actions: 'recipes', actionClass: 'SmithingRecipe' },
  Fletching: { file: 'fletching.js', actions: 'recipes', actionClass: 'FletchingRecipe' },
  Crafting: { file: 'crafting.js', actions: 'recipes', actionClass: 'CraftingRecipe' },
  Herblore: { file: 'herblore.js', actions: 'recipes', actionClass: 'HerbloreRecipe' },
  Runecrafting: { file: 'runecrafting.js', actions: 'recipes', actionClass: 'RunecraftingRecipe' },
  Cooking: { file: 'cooking.js', actions: 'recipes', actionClass: 'CookingRecipe' },
  Firemaking: { file: 'firemakingTicks.js', actions: 'logs', actionClass: 'FiremakingLog' },
  Agility: { file: 'agility.js', actions: 'obstacles', actionClass: 'AgilityObstacle' },
  Astrology: { file: 'astrology.js', actions: 'recipes', actionClass: 'AstrologyRecipe' },
  Summoning: { file: 'summoning.js', actions: 'recipes', actionClass: 'SummoningRecipe' },
  Farming: { file: 'farming2.js', actions: 'recipes', actionClass: 'FarmingRecipe' },
};

/** Per skill: its actions, mastery level bonuses and mastery pool bonuses. */
const skills = new Map();
const itemSynergies = [];
/** Agility's obstacle slots by course realm, which set obstacle levels. */
const agilitySlots = new Map();
/** Farming's categories by id, which divide a harvest's mastery XP. */
const farmingCategories = new Map();
for (const { namespace, json } of data.packages) {
  itemSynergies.push(...(json.data.itemSynergies ?? []));
  for (const skillData of json.data.skillData ?? []) {
    const name = skillData.skillID.replace(/^.*:/, '');
    if (skillClasses[name] === undefined) continue;
    const skill = skills.get(name) ?? { actions: [], levelBonuses: [], poolBonuses: [] };
    skills.set(name, skill);
    for (const action of skillData.data[skillClasses[name].actions] ?? []) {
      skill.actions.push({ ...action, id: `${namespace}:${action.id}` });
    }
    skill.levelBonuses.push(...(skillData.data.masteryLevelBonuses ?? []));
    skill.poolBonuses.push(...(skillData.data.masteryPoolBonuses ?? []));
    for (const course of skillData.data.courses ?? []) agilitySlots.set(course.realm, course.obstacleSlots);
    if (name === 'Farming') {
      for (const category of skillData.data.categories ?? []) {
        farmingCategories.set(`${namespace}:${category.id}`, { ...category, id: `${namespace}:${category.id}` });
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Melvor's code

const skillSource = readArchive('skill.js');
const utils = readArchive('utils.js');
const context = vm.createContext({
  console,
  Math,
  Map,
  Set,
  Object,
  Error,
  TICK_INTERVAL: 50,
  SparseNumericMap,
  NamespacedObject: class {},
  GameEvent: class {},
  StatProvider: class {},
  NamespaceRegistry: class {},
  CompletionMap: class {},
  checkFileVersion() {},
});
context.ModifierQuery = class {
  constructor(params) {
    this.params = { ...params };
  }
  clone() {
    return new context.ModifierQuery(this.params);
  }
  add(params) {
    Object.assign(this.params, params);
  }
};
vm.runInContext(
  [
    // The action classes skill code checks with instanceof; actions are
    // built from data below.
    'class RealmedObject {}',
    'class EquipmentItem {}',
    ...Object.values(skillClasses).map(({ actionClass }) => `class ${actionClass} extends RealmedObject {}`),
    extract(utils, 'function', 'clampValue'),
    extract(utils, 'function', 'roundToTickInterval'),
    extract(skillSource, 'class', 'Skill'),
    extract(skillSource, 'class', 'MasteryLevelBonus'),
    extract(skillSource, 'class', 'SkillWithMastery'),
    extract(skillSource, 'class', 'GatheringSkill'),
    extract(skillSource, 'class', 'CraftingSkill'),
    extract(readArchive('artisanSkill.js'), 'class', 'ArtisanSkill'),
    ...Object.entries(skillClasses).map(([name, { file }]) =>
      extract(readArchive(file), 'class', name),
    ),
    `globalThis.melvor = { MasteryLevelBonus, EquipmentItem, ${[
      ...Object.keys(skillClasses),
      ...Object.values(skillClasses).map((c) => c.actionClass),
    ].join(', ')} };`,
  ].join('\n'),
  context,
);
const melvor = context.melvor;
// Set after Astrology's class body in astrology.js.
melvor.Astrology.baseInterval = 3000;

// ---------------------------------------------------------------------------
// Stubs for the game around the skill code

const idOf = (value) => (typeof value === 'string' ? value : value?.id);

/** A query's scopes as ids, the way ScopedModifierTable matches them. */
function queryScopes(query) {
  const scopes = {};
  for (const [key, value] of Object.entries(query?.params ?? {})) {
    if (value === undefined) continue;
    scopes[key] = Array.isArray(value) ? value.map(idOf) : idOf(value);
  }
  return scopes;
}

/** The item [id] makes, an EquipmentItem when it can be worn. */
function productOf(id) {
  if (id === undefined) return undefined;
  const item = lookup(data.items, id, 'item');
  const wearable = item.itemType === 'Equipment' || item.itemType === 'Weapon';
  return Object.assign(Object.create(wearable ? melvor.EquipmentItem.prototype : {}), { id });
}

/** Modifier definitions by local id. */
const modifierDefs = new Map([...data.modifiers.values()].map((m) => [m.id, m]));

/**
 * Whether modifier data has an entry that is bad for the player
 * (ModifierValue.isNegative), as BaseAgilityObject.hasNegativeModifiers asks.
 */
function hasNegativeModifiers(modifiers) {
  return modifierEntries(modifiers).some((e) => {
    const def = lookup(modifierDefs, e.name, 'modifier');
    return (def.inverted ?? false) !== e.value < 0;
  });
}

/** Melvor's view of an action from its data. */
function actionOf(skillName, raw) {
  const ref = (id) => (id === undefined ? undefined : { id });
  const action = Object.create(melvor[skillClasses[skillName].actionClass].prototype);
  Object.assign(action, {
    ...raw,
    level: raw.level ?? 1,
    abyssalLevel: raw.abyssalLevel ?? 0,
    totalMasteryRequired: raw.totalMasteryRequired ?? 0,
    realm: ref(raw.realm ?? 'melvorD:Melvor'),
    category: ref(raw.categoryID ?? raw.category),
    subcategory: ref(raw.subcategoryID),
    subcategories: (raw.subcategoryIDs ?? []).map((id) => ({ id })),
    hasMastery: raw.noMastery !== true,
    // Runecrafting's 'Equipment' mastery bonus filter checks the product.
    product: productOf(raw.productID),
    // Fishing's area (Fishing.getActionModifierQueryParams).
    area: undefined,
  });
  if (skillName === 'Agility') {
    // An obstacle's levels are its course slot's; no obstacle is built.
    const slot = lookup(agilitySlots, action.realm.id, 'course')[raw.category];
    Object.assign(action, {
      level: slot.level,
      abyssalLevel: slot.abyssalLevel ?? 0,
      hasNegativeModifiers: hasNegativeModifiers(raw.modifiers),
      course: { activeObstacleCount: 0 },
    });
  }
  if (skillName === 'Farming') action.category = lookup(farmingCategories, raw.categoryID, 'category');
  return action;
}

/** Fishing areas by fish id: a fish's query's category is its area. */
const fishingAreas = new Map();
for (const { json } of data.packages) {
  for (const skillData of json.data.skillData ?? []) {
    if (skillData.skillID !== 'melvorD:Fishing') continue;
    for (const area of skillData.data.areas ?? []) {
      for (const fishId of area.fishIDs ?? []) fishingAreas.set(fishId, { id: `${json.namespace}:${area.id}` });
    }
  }
}

/** Runs Melvor's skill code for one setup. */
function evaluate(setup) {
  const name = setup.skill;
  const skillData = skills.get(name);
  const SkillClass = melvor[name];
  if (skillData === undefined || SkillClass === undefined) throw new Error(`Unknown skill ${name}`);
  const actions = skillData.actions.map((raw) => actionOf(name, raw));
  for (const action of actions) {
    if (name === 'Fishing') action.area = fishingAreas.get(action.id);
  }
  const action = lookup(new Map(actions.map((a) => [a.id, a])), setup.action, 'action');
  const masteryLevel = setup.masteryLevel ?? 1;
  const masteryOf = (a) => (a === action ? masteryLevel : 1);

  const skill = Object.create(SkillClass.prototype);
  const skillId = `melvorD:${name}`;
  const level = setup.level ?? 99;
  const entries = [];
  const modifiers = new ScopedModifierTable(entries, queryScopes);
  own(skill, {
    id: skillId,
    _level: level,
    _abyssalLevel: setup.abyssalLevel ?? 1,
    _hasAbyssalLevels: true,
    actionQueryCache: new Map(),
    acionItemQueryCache: new Map(),
    itemQueryCache: new Map(),
    game: {
      modifiers,
      currentGamemode: {},
      defaultRealm: { id: 'melvorD:Melvor' },
      astrology: { masteryXPConstellations: [] },
    },
  });
  // Skill.getMasteryLevel and the realm totals SkillWithMastery keeps.
  // Mining.isMasteryActionUnlocked also needs the skill's total mastery.
  own(skill, { totalCurrentMasteryLevel: actions.reduce((sum, a) => sum + masteryOf(a), 0) });
  const realmActions = actions.filter((a) => a.realm.id === action.realm.id && a.hasMastery);
  const unlocked = realmActions.filter((a) => skill.isMasteryActionUnlocked(a));
  own(skill, {
    getMasteryLevel: masteryOf,
    totalUnlockedMasteryActionsInRealm: { get: () => unlocked.length },
    getTotalCurrentMasteryLevelInRealm: () => realmActions.reduce((sum, a) => sum + masteryOf(a), 0),
    getTrueTotalMasteryActionsInRealm: () => realmActions.length,
    getTrueMaxTotalMasteryLevelInRealm: () => realmActions.length * 99,
  });

  // The modifier table: gear and its synergies, pets, the potion, then
  // SkillWithMastery.addMasteryLevelBonusStats and addMasteryPoolBonusStats.
  const worn = Object.values(setup.equipment ?? {}).map((id) => lookup(data.items, id, 'item'));
  entries.push(...worn.flatMap((item) => modifierEntries(item.modifiers)));
  for (const synergy of itemSynergies) {
    if (synergy.itemIDs.every((id) => Object.values(setup.equipment ?? {}).includes(id))) {
      entries.push(...modifierEntries(synergy.playerModifiers));
    }
  }
  for (const pet of setup.pets ?? []) {
    entries.push(...modifierEntries(lookup(data.pets, pet, 'pet').modifiers));
  }
  entries.push(...modifierEntries(setup.modifiers));
  if (setup.potion !== undefined) {
    entries.push(...modifierEntries(lookup(data.items, setup.potion, 'potion').modifiers));
  }
  const bonuses = skillData.levelBonuses
    .map((bonusData) => {
      const bonus = new melvor.MasteryLevelBonus(bonusData, { queueForSoftDependencyReg() {} });
      bonus.data = bonusData;
      return bonus;
    })
    .sort((a, b) => a.level - b.level);
  for (const bonus of bonuses) {
    if (bonus.filter !== undefined && !skill.checkMasteryLevelBonusFilter(action, bonus.filter)) continue;
    const { scale } = bonus.getBonusScale(masteryLevel);
    if (scale === 0) break;
    // MasteryLevelBonus.getScopedModifiers: entries scoped to an action are
    // rescoped to this one.
    for (const entry of modifierEntries(bonus.data.modifiers)) {
      if (bonus.autoScopeToAction && entry.scope.action !== undefined) entry.scope.action = action.id;
      entries.push({ ...entry, value: entry.value * scale });
    }
  }
  const poolPercent = setup.poolPercent ?? 0;
  for (const bonus of skillData.poolBonuses) {
    if (bonus.realm === action.realm.id && poolPercent >= bonus.percent) {
      entries.push(...modifierEntries(bonus.modifiers));
    }
  }

  // Each skill's interval for the action (its actionInterval getter).
  const interval = (base) => skill.modifyInterval(base, action);
  const intervals = {
    Woodcutting: () => ({ interval: skill.getTreeInterval(action) }),
    Fishing: () => ({
      intervalMin: skill.getMinFishInterval(action),
      intervalMax: skill.getMaxFishInterval(action),
    }),
    Mining: () => ({ interval: interval(3000) }),
    Thieving: () => ({ interval: interval(3000) }),
    Smithing: () => ({ interval: interval(2000) }),
    Fletching: () => ({ interval: interval(2000) }),
    Crafting: () => ({ interval: interval(3000) }),
    Herblore: () => ({ interval: interval(2000) }),
    Runecrafting: () => ({ interval: interval(2000) }),
    Cooking: () => ({ interval: skill.getRecipeCookingInterval(action) }),
    Firemaking: () => ({ interval: interval(action.baseInterval) }),
    Agility: () => ({ interval: skill.getObstacleInterval(action) }),
    Astrology: () => ({ interval: skill.getConstellationInterval(action) }),
    Summoning: () => ({ interval: interval(5000) }),
    Farming: () => ({ interval: skill.getRecipeInterval(action) }),
  };
  const times = intervals[name]();
  // masteryModifiedInterval: the action's interval for gathering skills, a
  // fixed time for artisan ones. Fishing charges the interval it rolled;
  // mastery XP is linear in it, so the mean of the range stands in. A
  // Farming setup's mastery XP is for one item harvested.
  own(skill, { activeRecipe: action, masteryAction: action });
  const masteryInterval = {
    Woodcutting: times.interval,
    Fishing: (times.intervalMin + times.intervalMax) / 2,
    Mining: times.interval,
    Thieving: times.interval,
    Agility: times.interval,
    // Farming.harvestPlot, for each item harvested: the plot's growthTime,
    // which is in seconds (Farming.plantRecipe), over the category's
    // divider.
    Farming: times.interval / 1000 / action.category?.masteryXPDivider,
    Astrology: times.interval,
    Cooking: skill.getRecipeMasteryModifiedInterval?.(action),
  }[name] ?? skill.masteryModifiedInterval;

  const result = {
    id: setup.id,
    ...times,
    xpModifier: skill.getXPModifier(action),
    masteryXpModifier: skill.getMasteryXPModifier(action),
    doublingChance: skill.getDoublingChance(action),
    preservationChance: skill.getPreservationChance(action),
    gpFrom1000: skill.modifyCurrencyReward({ id: 'melvorD:GP' }, 1000, action),
    masteryXp: round(skill.getMasteryXPToAddForAction(action, masteryInterval)),
  };
  if (name === 'Farming') {
    // A harvest's quantity and currency take their own paths
    // (Farming.harvestPlot); nothing is preserved.
    delete result.doublingChance;
    delete result.preservationChance;
    delete result.gpFrom1000;
  }
  if (action.realm.id !== 'melvorD:Melvor') result.abyssalXpModifier = skill.getAbyssalXPModifier(action);
  if (name === 'Thieving') result.stealth = skill.getStealthAgainstNPC(action);
  return result;
}

const round = (value) => Math.round(value * 1e6) / 1e6;

const setups = JSON.parse(fs.readFileSync(path.join(fixtureDir, 'setups.json'), 'utf8'));
const expected = setups.map(evaluate);
fs.writeFileSync(path.join(fixtureDir, 'expected.json'), `${JSON.stringify(expected, null, 2)}\n`);
console.log(`Wrote ${expected.length} setups to test/skill_crosscheck/expected.json`);
