// cspell:ignore resistanc perc DAMAGETYPE Maxhit
// Computes the combat stats Melvor Idle would show for each setup in
// test/combat_crosscheck/setups.json by running Melvor's own stat code, and
// writes them to test/combat_crosscheck/expected.json for
// test/combat_crosscheck/combat_crosscheck_test.dart to compare against.
//
// Usage (from logic/, with a warm .cache):
//   node tool/combat_crosscheck.mjs [path/to/melvor/web_archive]
//
// The Character, Player and Enemy classes (character.js, player.js,
// enemy.js), EquipmentStats, the stat containers, the combat triangle and
// the applyModifier/clampValue/roundToTickInterval helpers are loaded from
// the web archive and run as-is. Only the game around them is stubbed: the
// modifier table (summed from item, prayer, potion, attack style and passive
// data with Melvor's scope-subset matching, ModifierTable.doesEntryMatchSet),
// equipment, skills and the combat manager.
//
// Not modelled (setups avoid them): item synergies, summoning synergies,
// conditional modifiers, combat effects, unholy prayer multipliers, auroras
// and curses, game modes other than Standard, and the data packages'
// `modifications` other than damage type immunities.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const logicDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const archive =
  process.argv[2] ?? path.join(os.homedir(), 'Code/personal/melvor_data/web_archive');
const dataDir = path.join(logicDir, '.cache/assets/data');
const fixtureDir = path.join(logicDir, 'test/combat_crosscheck');

// ---------------------------------------------------------------------------
// Game data

function lookup(map, id, what) {
  const value = map.get(id);
  if (value === undefined) throw new Error(`Unknown ${what}: ${id}`);
  return value;
}

const packages = ['melvorDemo', 'melvorFull', 'melvorTotH', 'melvorItA'];
const data = {
  items: new Map(),
  monsters: new Map(),
  prayers: new Map(),
  attackSpells: new Map(),
  attackSpellbooks: new Map(),
  attackStyles: new Map(),
  combatPassives: new Map(),
  damageTypes: new Map(),
};
// Normal damage is built into the game (game.js), not in the data.
data.damageTypes.set('melvorD:Normal', { id: 'Normal', resistanceCap: 95, immuneTo: [] });
for (const name of packages) {
  const json = JSON.parse(fs.readFileSync(path.join(dataDir, `${name}.json`), 'utf8'));
  const ns = json.namespace;
  for (const key of Object.keys(data)) {
    for (const entry of json.data[key] ?? []) {
      data[key].set(`${ns}:${entry.id}`, entry);
    }
  }
  // Into the Abyss makes Normal immune to Abyssal (DamageType.applyDataModification).
  for (const mod of json.modifications?.damageTypes ?? []) {
    const type = lookup(data.damageTypes, mod.id, 'damage type');
    type.immuneTo = [...(type.immuneTo ?? []), ...(mod.immuneTo?.add ?? [])];
  }
}


// ---------------------------------------------------------------------------
// Melvor's code

function readArchive(file) {
  return fs.readFileSync(path.join(archive, file), 'utf8');
}

/** The source of the top-level `class name` or `function name` in src. */
function extract(src, kind, name) {
  const header = new RegExp(`^${kind} ${name}\\b`, 'm');
  const match = header.exec(src);
  if (match === null) throw new Error(`${kind} ${name} not found`);
  let depth = 0;
  let quote = null;
  for (let i = src.indexOf('{', match.index); i < src.length; i++) {
    const c = src[i];
    if (quote !== null) {
      if (c === '\\') i++;
      else if (c === quote) quote = null;
      continue;
    }
    if (c === '/' && src[i + 1] === '/') {
      i = src.indexOf('\n', i);
      continue;
    }
    if (c === '/' && src[i + 1] === '*') {
      i = src.indexOf('*/', i) + 1;
      continue;
    }
    if (c === '"' || c === "'") quote = c;
    else if (c === '{') depth++;
    else if (c === '}' && --depth === 0) return src.slice(match.index, i + 1);
  }
  throw new Error(`${kind} ${name} is unterminated`);
}

const utils = readArchive('utils.js');
const character = readArchive('character.js');
const player = readArchive('player.js');
const enemy = readArchive('enemy.js');
const triangle = readArchive('combatTriangle.js');

/** Melvor's SparseNumericMap, keyed by object or id. */
class SparseNumericMap {
  constructor() {
    this.map = new Map();
  }
  key(k) {
    return typeof k === 'string' ? k : k.fullID;
  }
  get(k) {
    return this.map.get(this.key(k)) ?? 0;
  }
  add(k, v) {
    this.map.set(this.key(k), this.get(k) + v);
  }
  sub(k, v) {
    this.map.set(this.key(k), this.get(k) - v);
  }
  clear() {
    this.map.clear();
  }
  get isEmpty() {
    return this.map.size === 0;
  }
}

const context = vm.createContext({
  console,
  Math,
  Map,
  Set,
  Object,
  Error,
  numberMultiplier: 10,
  TICK_INTERVAL: 50,
  SparseNumericMap,
  NamespacedObject: class {},
  CharacterRenderQueue: class {},
  WeaponItem: class {},
  HitpointsChangedEvent: class {},
  BarrierChangedEvent: class {},
  CombatAreaType: { Combat: 0, Slayer: 1, Dungeon: 2 },
  cloudManager: { hasItAEntitlementAndIsEnabled: true },
});
vm.runInContext(
  [
    extract(utils, 'function', 'applyModifier'),
    extract(utils, 'function', 'clampValue'),
    extract(utils, 'function', 'roundToTickInterval'),
    extract(character, 'class', 'Character'),
    extract(character, 'class', 'EquipmentStats'),
    extract(character, 'class', 'CharacterCombatStats'),
    extract(player, 'class', 'PlayerCombatStats'),
    extract(player, 'class', 'Player'),
    extract(enemy, 'class', 'Enemy'),
    extract(triangle, 'class', 'CombatTriangleSet'),
    triangle.match(/^CombatTriangleSet\.normalSetData = \{[\s\S]*?^\};/m)[0],
    'globalThis.melvor = { Character, Player, Enemy, EquipmentStats, CharacterCombatStats, PlayerCombatStats, CombatTriangleSet };',
  ].join('\n'),
  context,
);
const melvor = context.melvor;

// ---------------------------------------------------------------------------
// Stubs for the game around the stat code

const damageTypes = new Map(
  [...data.damageTypes].map(([id, d]) => [
    id,
    {
      id,
      fullID: id,
      resistancCap: d.resistanceCap,
      immuneTo: new Set(),
      immuneToIDs: d.immuneTo ?? [],
      modQuery: { damageType: id },
    },
  ]),
);
for (const type of damageTypes.values()) {
  type.immuneTo = new Set(type.immuneToIDs.map((id) => damageTypes.get(id)));
}

/** Modifier data `{name: value | [{value, <scope>ID}]}` as table entries. */
function modifierEntries(modifiers) {
  const entries = [];
  for (const [rawName, raw] of Object.entries(modifiers ?? {})) {
    const name = rawName.replace(/^.*:/, '');
    for (const entry of typeof raw === 'number' ? [{ value: raw }] : raw) {
      const scope = {};
      for (const [k, v] of Object.entries(entry)) {
        if (k !== 'value') scope[k.replace(/ID$/, '')] = v;
      }
      entries.push({ name, value: entry.value, scope });
    }
  }
  return entries;
}

/**
 * CharacterModifierTable: property reads total the unscoped entries; a
 * query totals the entries whose every scope is in it
 * (ModifierTable.doesEntryMatchSet).
 */
class ModifierTable {
  constructor(entries, skills) {
    this.entries = entries;
    this.skills = skills;
    return new Proxy(this, {
      get(target, prop) {
        if (prop in target || typeof prop !== 'string') return target[prop];
        return target.getValue(prop, {});
      },
    });
  }
  matching(key, query) {
    const name = key.replace(/^.*:/, '');
    return this.entries.filter(
      (e) =>
        e.name === name &&
        Object.entries(e.scope).every(([k, v]) => {
          const q = query[k];
          return q === v || q === '*' || (Array.isArray(q) && q.includes(v));
        }),
    );
  }
  getValue(key, query) {
    return this.matching(key, query ?? {}).reduce((sum, e) => sum + e.value, 0);
  }
  query(key, query) {
    return this.matching(key, query).map((e) => ({
      value: e.value,
      scope: { skill: this.skills[e.scope.skill], damageType: damageTypes.get(e.scope.damageType) },
    }));
  }
  forEachDamageType(key, fn) {
    for (const e of this.matching(key, { damageType: '*' })) {
      if (e.scope.damageType !== undefined) fn(e.value, damageTypes.get(e.scope.damageType));
    }
  }
  forEachCurrency() {}
  getHiddenSkillLevels(skill) {
    // ModifierTable.getHiddenSkillLevels (modifierTable.js).
    const per2Levels = Math.floor(
      skill.level * (this.getValue('flatHiddenSkillLevelPer2Levels', skill.modQuery) / 2),
    );
    const per3Levels = Math.floor(
      skill.level * (this.getValue('flatHiddenSkillLevelPer3Levels', skill.modQuery) / 3),
    );
    const percLevels = Math.floor(
      (this.getValue('flatHiddenSkillLevelBasedOnLevels', skill.modQuery) / 100) * skill.level,
    );
    return per2Levels + per3Levels + percLevels + this.getValue('flatHiddenSkillLevel', skill.modQuery);
  }
  getProtectionValue(type) {
    return this.getValue(`${type}Protection`, {});
  }
}

const quiet = { emit() {} };

/** Sets fields as own properties, shadowing the class's getters. */
function own(target, fields) {
  for (const [key, value] of Object.entries(fields)) {
    Object.defineProperty(target, key, { value, writable: true, enumerable: true });
  }
}
const anySkill = { skill: '*' };
context.ModifierQuery = { EMPTY: {}, ANY_SKILL: anySkill, ANY_DAMAGETYPE: { damageType: '*' } };

/** Game.getEquipStatsFromData (game.js). */
function equipStats(statsData) {
  return (statsData ?? []).map((stat) => {
    switch (stat.key) {
      case 'damageReduction':
        return { key: 'resistance', value: stat.value, damageType: damageTypes.get('melvorD:Normal') };
      case 'resistance':
      case 'summoningMaxhit':
        return {
          key: stat.key,
          value: stat.value,
          damageType: damageTypes.get(stat.damageType ?? 'melvorD:Normal'),
        };
      default:
        return { key: stat.key, value: stat.value };
    }
  });
}

function spellOf(id) {
  if (id === undefined) return undefined;
  const spell = lookup(data.attackSpells, id, 'spell');
  const book = lookup(data.attackSpellbooks, spell.spellbook, 'spellbook');
  return {
    id,
    maxHit: spell.maxHit,
    spellbook: { allowDamageModifiers: book.allowDamageModifiers ?? true },
    // AttackSpell's modQuery (spells.js): the spell, its spellbook and its
    // categories.
    modQuery: { action: id, category: spell.spellbook, subcategory: spell.categories ?? [] },
  };
}

function equipmentOf(slots) {
  const items = Object.entries(slots ?? {}).map(([slot, id]) => ({
    slot,
    id,
    data: lookup(data.items, id, 'item'),
  }));
  const weapon = items.find((i) => i.slot === 'Weapon');
  return {
    items,
    isWeapon2H: weapon?.data.occupiesSlots?.includes('Shield') ?? false,
    checkForItemID: (id) => items.some((i) => i.id === id),
    checkForItem: (item) => items.some((i) => i.id === item.id),
    getItemInSlot: (slot) => ({ id: items.find((i) => `melvorD:${i.slot}` === slot)?.id ?? 'melvorD:Empty_Equipment' }),
  };
}

const skillNames = ['Attack', 'Strength', 'Defence', 'Hitpoints', 'Ranged', 'Magic', 'Prayer'];

/** Runs Melvor's stat code for one setup. */
function evaluate(setup) {
  const equipment = equipmentOf(setup.equipment);
  const weapon = equipment.items.find((i) => i.slot === 'Weapon')?.data;
  const attackType = weapon?.attackType ?? 'melee';
  const playerDamageType = damageTypes.get(weapon?.damageType ?? 'melvorD:Normal');
  const style = lookup(data.attackStyles, setup.attackStyle, 'attack style');
  if (style.attackType !== attackType) throw new Error(`${setup.id}: style mismatch`);
  const prayers = (setup.prayers ?? []).map((id) => lookup(data.prayers, id, 'prayer'));
  const potion = setup.potion === undefined ? undefined : lookup(data.items, setup.potion, 'potion');
  const monster = lookup(data.monsters, setup.monster, 'monster');
  const passives = (monster.passives ?? []).map((id) => lookup(data.combatPassives, id, 'passive'));

  const skills = {};
  for (const name of skillNames) {
    const id = `melvorD:${name}`;
    skills[id] = {
      level: setup.levels[name] ?? 1,
      // Skill._abyssalLevel starts at 1 (skill.js).
      abyssalLevel: setup.abyssalLevels?.[name] ?? 1,
      modQuery: { skill: id },
    };
  }

  // Player.computeModifiers: equipment, food, attack style, passives' player
  // side, prayers; potions are stat providers.
  const playerEntries = [
    ...equipment.items.flatMap((i) => modifierEntries(i.data.modifiers)),
    ...modifierEntries(style.modifiers),
    ...passives.flatMap((p) => modifierEntries(p.enemyModifiers)),
    ...prayers.flatMap((p) => modifierEntries(p.modifiers)),
    ...modifierEntries(potion?.modifiers),
  ];
  // Enemy.computeModifiers: passives, and the player's enemy modifiers.
  const enemyEntries = [
    ...passives.flatMap((p) => modifierEntries(p.modifiers)),
    ...modifierEntries(style.enemyModifiers),
    ...equipment.items.flatMap((i) => modifierEntries(i.data.enemyModifiers)),
    ...prayers.flatMap((p) => modifierEntries(p.enemyModifiers)),
  ];

  const manager = {
    fightInProgress: true,
    onSlayerTask: false,
    areaType: 0,
    combatTriangle: melvor.CombatTriangleSet.normalSetData.Standard,
  };
  const game = {
    currentGamemode: {},
    renderQueue: {},
    damageTypes: [...damageTypes.values()],
    normalDamage: damageTypes.get('melvorD:Normal'),
  };

  const p = Object.create(melvor.Player.prototype);
  own(p, {
    game,
    manager,
    _events: quiet,
    renderQueue: {},
    attackType,
    damageType: playerDamageType,
    levels: {},
    abyssalLevels: Object.fromEntries([...skillNames, 'Corruption'].map((n) => [n, 0])),
    equipment,
    equipmentStats: new melvor.EquipmentStats(),
    activeItemSynergies: new Set(),
    attackStyles: { [attackType]: { id: setup.attackStyle } },
    activePrayers: new Set(prayers.map((pr) => ({ ...pr, isAbyssal: false }))),
    spellSelection: { attack: spellOf(setup.spell) },
    modifiers: new ModifierTable(playerEntries, skills),
    hitpoints: 1e9,
    barrier: 0,
  });
  p.spellModifierQuery = p.spellSelection.attack?.modQuery ?? {};
  p.stats = new melvor.PlayerCombatStats(p);
  p.game.hitpoints = skills['melvorD:Hitpoints'];
  p.game.attack = skills['melvorD:Attack'];
  p.game.strength = skills['melvorD:Strength'];
  p.game.defence = skills['melvorD:Defence'];
  p.game.ranged = skills['melvorD:Ranged'];
  p.game.altMagic = skills['melvorD:Magic'];
  p.game.prayer = skills['melvorD:Prayer'];
  manager.statProviders = [];

  const e = Object.create(melvor.Enemy.prototype);
  const monsterEquipment = new melvor.EquipmentStats();
  monsterEquipment.addStats(equipStats(monster.equipmentStats));
  own(e, {
    game,
    manager,
    _events: quiet,
    renderQueue: {},
    monster: { ...monster, levels: { Corruption: 0, ...monster.levels }, equipmentStats: [] },
    attackType: monster.attackType,
    damageType: damageTypes.get(monster.damageType ?? 'melvorD:Normal'),
    levels: {},
    abyssalLevels: Object.fromEntries([...skillNames, 'Corruption'].map((n) => [n, 0])),
    equipmentStats: monsterEquipment,
    spellSelection: { attack: spellOf(monster.selectedSpell) ?? spellOf('melvorD:WindStrike') },
    spellModifierQuery: {},
    modifiers: new ModifierTable(enemyEntries, {}),
    hitpoints: 1e9,
    barrier: 0,
    isBoss: monster.isBoss ?? false,
  });
  e.stats = new melvor.CharacterCombatStats(e);
  e.computeEquipmentStats = () => {};
  manager.enemy = e;
  manager.player = p;
  p.target = e;
  e.target = p;

  p.computeLevels();
  p.computeAbyssalLevels();
  e.computeLevels();
  // Each side's stats read the other's, so compute twice to settle.
  for (let i = 0; i < 2; i++) {
    p.equipmentStats.resetStats();
    for (const item of equipment.items) {
      p.equipmentStats.addStats(equipStats(item.data.equipmentStats));
    }
    e.computeCombatStats();
    p.computeCombatStats();
  }
  const resistance = (c, type) => c.stats.getResistance(type);
  const side = (c) => ({
    accuracy: c.stats.accuracy,
    evasion: { ...c.stats.evasion },
    maxHit: c.stats.maxHit,
    minHit: c.stats.minHit,
    attackInterval: c.stats.attackInterval,
    maxHitpoints: c.stats.maxHitpoints,
    hitChance: Math.round(c.stats.hitChance * 1e6) / 1e6,
  });
  return {
    id: setup.id,
    player: { ...side(p), resistance: resistance(p, e.damageType) },
    monster: { ...side(e), resistance: resistance(e, p.damageType) },
  };
}

const setups = JSON.parse(fs.readFileSync(path.join(fixtureDir, 'setups.json'), 'utf8'));
const expected = setups.map(evaluate);
fs.writeFileSync(
  path.join(fixtureDir, 'expected.json'),
  `${JSON.stringify(expected, null, 2)}\n`,
);
console.log(`Wrote ${expected.length} setups to test/combat_crosscheck/expected.json`);
