// cspell:ignore longtask
// Drives the built web app with a save and takes screenshots of it.
//
// Usage (from ui/, after `flutter build web --release`; the first time, run
// `npm ci && npx playwright install chromium-headless-shell` in this folder):
//
//   node tool/screenshot/screenshot.mjs --save save.json --out shots \
//     /farming "tap:Spend XP" shot:spend tap:210,400 shot
//
// Steps run in order:
//   /route       goes to a screen
//   tap:<text>   taps the first thing labelled <text>, exactly or in part
//   tap:<x>,<y>  taps a point
//   hover:...    points at a text or point as tap does, without tapping
//   film:...     taps as tap does, then saves 12 shots in a row, to see an
//                animation: <out>/film-<shot>.png
//   wait:<ms>    waits
//   shot[:name]  saves <out>/<name>.png (numbered when not named)
//
// Options:
//   --save <file>        the save to play: a GlobalState as JSON, such as
//                        logic/tool/late_game_save.dart prints. Default: a
//                        new game.
//   --out <folder>       where screenshots go. Default: build/screenshots.
//   --size <w>x<h>       the window. Default: 420x900, a phone.
//   --away <minutes>     how long ago the save was last played. Default: 0.
//   --pref <key>=<json>  a UiPreferences value, repeatable.
//
// Each tap and route prints the longest time the page was frozen after it.
// Exits 1 if the page threw an error or a step failed.

import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { chromium } from 'playwright';

const uiRoot = path.resolve(fileURLToPath(import.meta.url), '../../..');
const webRoot = path.join(uiRoot, 'build/web');

const { values: options, positionals: steps } = parseArgs({
  allowPositionals: true,
  options: {
    save: { type: 'string' },
    out: { type: 'string', default: path.join(uiRoot, 'build/screenshots') },
    size: { type: 'string', default: '420x900' },
    away: { type: 'string', default: '0' },
    pref: { type: 'string', multiple: true, default: [] },
  },
});

const contentTypes = {
  '.html': 'text/html',
  '.js': 'text/javascript',
  '.mjs': 'text/javascript',
  '.wasm': 'application/wasm',
  '.json': 'application/json',
  '.png': 'image/png',
  '.otf': 'font/otf',
  '.ttf': 'font/ttf',
};

function serveWebBuild() {
  const server = http.createServer((request, response) => {
    const url = new URL(request.url, 'http://localhost');
    const relative = decodeURIComponent(url.pathname).replace(/\/$/, '/index.html');
    const file = path.join(webRoot, relative);
    fs.readFile(file, (error, data) => {
      const type = contentTypes[path.extname(file)] ?? 'application/octet-stream';
      response.writeHead(error ? 404 : 200, { 'content-type': type });
      response.end(error ? undefined : data);
    });
  });
  return new Promise((resolve) => {
    server.listen(0, 'localhost', () => resolve(server));
  });
}

/** What the browser's storage holds when the app starts. */
function initialStorage() {
  const preferences = { onboardingTipsOff: true };
  for (const pref of options.pref) {
    const split = pref.indexOf('=');
    preferences[pref.slice(0, split)] = JSON.parse(pref.slice(split + 1));
  }
  const storage = {
    game_persist_melvor_ui_preferences: JSON.stringify(preferences),
  };
  if (options.save) {
    const save = JSON.parse(fs.readFileSync(options.save, 'utf8'));
    const lastPlayed = Date.now() - Number(options.away) * 60_000;
    save.updatedAt = new Date(lastPlayed).toISOString();
    storage.game_persist_melvor_slot_0 = JSON.stringify(save);
  }
  return storage;
}

/** The longest the page has been frozen since last asked, in ms. */
const longestFreeze = (page) =>
  page.evaluate(async () => {
    // Let a freeze that just ended be recorded.
    await new Promise((resolve) => { setTimeout(resolve, 100); });
    const longest = Math.max(0, ...globalThis.freezes);
    globalThis.freezes = [];
    return Math.round(longest);
  });

/** Where on the page [target] is: a point, or something's label. */
async function locate(page, target) {
  const point = target.match(/^(\d+),(\d+)$/);
  if (point) return [Number(point[1]), Number(point[2])];
  // Flutter draws to a canvas; its accessibility tree says where text is.
  const labelled = (exact) =>
    page.getByText(target, { exact }).or(page.getByLabel(target, { exact }));
  const exact = labelled(true);
  const found = (await exact.count()) > 0 ? exact : labelled(false);
  const box = await found.first().boundingBox({ timeout: 5000 });
  if (!box) throw new Error(`"${target}" is not on screen`);
  return [box.x + box.width / 2, box.y + box.height / 2];
}

if (!fs.existsSync(path.join(webRoot, 'index.html'))) {
  console.error('No web build: run `flutter build web --release` in ui/.');
  process.exit(1);
}

const [width, height] = options.size.split('x').map(Number);
const server = await serveWebBuild();
const browser = await chromium.launch();
const errors = [];
try {
  const context = await browser.newContext({ viewport: { width, height } });
  await context.addInitScript((storage) => {
    for (const [key, value] of Object.entries(storage)) {
      localStorage.setItem(key, value);
    }
    globalThis.freezes = [];
    new PerformanceObserver((list) => {
      globalThis.freezes.push(...list.getEntries().map((e) => e.duration));
    }).observe({ type: 'longtask' });
  }, initialStorage());
  const page = await context.newPage();
  page.on('pageerror', (error) => errors.push(String(error)));
  page.on('console', (message) => {
    if (message.type() === 'error') errors.push(message.text());
  });

  await page.goto(`http://localhost:${server.address().port}/`);
  const accessibility = page.locator('flt-semantics-placeholder');
  await accessibility.waitFor({ state: 'attached', timeout: 60_000 });
  await page.waitForTimeout(3000);
  await accessibility.evaluate((element) => element.click());
  await page.waitForTimeout(1000);
  await longestFreeze(page);

  fs.mkdirSync(options.out, { recursive: true });
  let shots = 0;
  for (const step of steps) {
    const [, kind, value] = step.match(/^(tap|hover|film|wait|shot)(?::(.*))?$/) ?? [];
    if (step.startsWith('/') || kind === 'tap' || kind === 'hover') {
      if (kind === 'tap') {
        await page.mouse.click(...(await locate(page, value)));
      } else if (kind === 'hover') {
        await page.mouse.move(...(await locate(page, value)));
      } else {
        await page.evaluate((route) => { location.hash = route; }, step);
      }
      await page.waitForTimeout(1500);
      console.log(`${step}: longest freeze ${await longestFreeze(page)} ms`);
    } else if (kind === 'film') {
      await page.mouse.click(...(await locate(page, value)));
      const started = Date.now();
      for (let frame = 0; frame < 12; frame++) {
        const at = Date.now() - started;
        const file = path.join(options.out, `film-${shots++}.png`);
        await page.screenshot({ path: file });
        console.log(`${file} at ${at} ms`);
      }
    } else if (kind === 'wait') {
      await page.waitForTimeout(Number(value));
    } else if (kind === 'shot') {
      const file = path.join(options.out, `${value ?? shots}.png`);
      shots++;
      await page.screenshot({ path: file });
      console.log(file);
    } else {
      throw new Error(`Unknown step "${step}"`);
    }
  }
} catch (error) {
  errors.push(String(error));
} finally {
  await browser.close();
  server.close();
}
for (const error of errors) console.error(error);
process.exit(errors.length > 0 ? 1 : 0);
