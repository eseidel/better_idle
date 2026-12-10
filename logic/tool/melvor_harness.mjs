// Shared pieces of the harnesses that run Melvor Idle's own code
// (tool/combat_crosscheck.mjs, tool/skill_crosscheck.mjs): reading the web
// archive (the first command-line argument, else
// ~/Code/personal/melvor_data/web_archive), extracting classes from it, the
// cached game data and a modifier table with Melvor's scope matching.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const logicDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const archive =
  process.argv[2] ?? path.join(os.homedir(), 'Code/personal/melvor_data/web_archive');
const dataDir = path.join(logicDir, '.cache/assets/data');

/** The data packages, in load order. */
const packageNames = ['melvorDemo', 'melvorFull', 'melvorTotH', 'melvorExpansion2', 'melvorItA'];

export function lookup(map, id, what) {
  const value = map.get(id);
  if (value === undefined) throw new Error(`Unknown ${what}: ${id}`);
  return value;
}

/**
 * The data packages (`{namespace, json}`) and, for each key of [keys], a map
 * from full id to that key's entries across them.
 */
export function loadGameData(keys) {
  const packages = packageNames.map((name) => {
    const json = JSON.parse(fs.readFileSync(path.join(dataDir, `${name}.json`), 'utf8'));
    return { namespace: json.namespace, json };
  });
  const result = { packages };
  for (const key of keys) {
    result[key] = new Map();
    for (const { namespace, json } of packages) {
      for (const entry of json.data[key] ?? []) {
        result[key].set(`${namespace}:${entry.id}`, entry);
      }
    }
  }
  return result;
}

export function readArchive(file) {
  return fs.readFileSync(path.join(archive, file), 'utf8');
}

/** The source of the top-level `class name` or `function name` in src. */
export function extract(src, kind, name) {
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
    if (c === '"' || c === "'" || c === '`') quote = c;
    else if (c === '{') depth++;
    else if (c === '}' && --depth === 0) return src.slice(match.index, i + 1);
  }
  throw new Error(`${kind} ${name} is unterminated`);
}

/** Sets fields as own properties, shadowing the class's getters. */
export function own(target, fields) {
  for (const [key, value] of Object.entries(fields)) {
    Object.defineProperty(target, key, { value, writable: true, enumerable: true });
  }
}

/** Melvor's SparseNumericMap, keyed by object or id. */
export class SparseNumericMap {
  constructor() {
    this.map = new Map();
  }
  key(k) {
    return typeof k === 'string' ? k : (k.fullID ?? k.id);
  }
  get(k) {
    return this.map.get(this.key(k)) ?? 0;
  }
  add(k, v) {
    this.map.set(this.key(k), this.get(k) + v);
  }
  inc(k) {
    this.add(k, 1);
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

/**
 * Modifier data `{name: value | [{value, <scope>ID}]}` as table entries
 * `{name, value, scope: {<scope>: id}}`.
 */
export function modifierEntries(modifiers) {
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
 * A modifier table over [entries]: property reads total the unscoped
 * entries; a query totals the entries whose every scope is in it
 * (ModifierTable.doesEntryMatchSet). [scopesOf] turns a query into
 * `{<scope>: id | id[] | '*'}`.
 */
export class ScopedModifierTable {
  constructor(entries, scopesOf = (query) => query ?? {}) {
    this.entries = entries;
    this.scopesOf = scopesOf;
    return new Proxy(this, {
      get(target, prop) {
        if (prop in target || typeof prop !== 'string') return target[prop];
        return target.getValue(prop, undefined);
      },
    });
  }
  matching(key, query) {
    const name = key.replace(/^.*:/, '');
    const scopes = this.scopesOf(query);
    return this.entries.filter(
      (e) =>
        e.name === name &&
        Object.entries(e.scope).every(([k, v]) => {
          const q = scopes[k];
          return q === v || q === '*' || (Array.isArray(q) && q.includes(v));
        }),
    );
  }
  getValue(key, query) {
    return this.matching(key, query).reduce((sum, e) => sum + e.value, 0);
  }
}
