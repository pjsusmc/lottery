// Reads Florida Lottery scratch-off prize tables.
//
//   node tool/florida/florida.mjs <output.json>
//
// floridalottery.com builds each game's "Odds & Prizes" table with
// JavaScript, so a plain download doesn't contain it. This opens each game's
// public page in a headless browser (Playwright), waits for the table, and
// saves the rows. tool/fetch_data.dart turns the result into scratch_fl.json.
import { chromium } from 'playwright';
import { writeFileSync } from 'node:fs';

const out = process.argv[2];
if (!out) {
  console.error('usage: node florida.mjs <output.json>');
  process.exit(64);
}

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/124.0 Safari/537.36';
const LIST = 'https://floridalottery.com/content/flalottery-web/us/en/games/scratch-offs.scratch-offs.json';

const list = (await (await fetch(LIST, { headers: { 'User-Agent': UA } })).json()).data;
console.log(`Florida lists ${list.length} games`);

const browser = await chromium.launch();
const context = await browser.newContext({ userAgent: UA });
// Skip images, fonts and trackers: only the page's own scripts and data matter.
await context.route('**/*', (route) => {
  const type = route.request().resourceType();
  const url = route.request().url();
  if (['image', 'media', 'font'].includes(type) ||
      !/floridalottery\.com|azure-api\.net/.test(url)) return route.abort();
  return route.continue();
});

const queue = [...list];
const games = [];
const failed = [];

async function worker() {
  const page = await context.newPage();
  while (queue.length) {
    const g = queue.shift();
    let ok = false;
    for (let attempt = 1; attempt <= 2 && !ok; attempt++) {
      try {
        await page.goto(`https://floridalottery.com/games/scratch-offs/view?id=${g.id}`,
          { waitUntil: 'domcontentloaded', timeout: 60000 });
        await page.waitForFunction(() => /1-in-[\d,]+/.test(document.body.innerText), null,
          { timeout: 30000 });
        const data = await page.evaluate(() => {
          const rows = [...document.querySelectorAll('table tr')]
            .map((r) => [...r.querySelectorAll('td')].map((c) => c.innerText.trim()))
            .filter((c) => c.length >= 3 && c[0].startsWith('$') && /1-in-/.test(c[1]));
          const m = document.body.innerText.match(/OVERALL ODDS\s*1\s*:\s*([\d.]+)/i);
          return { rows, overall: m ? Number(m[1]) : null };
        });
        if (data.rows.length) {
          games.push({ id: g.id, name: g.name, price: g.price, overall: data.overall, rows: data.rows });
          ok = true;
        }
      } catch (e) {
        if (attempt === 2) console.log(`FAILED ${g.id} ${g.name}: ${e.message.split('\n')[0]}`);
      }
    }
    if (!ok) failed.push(g.id);
  }
  await page.close();
}

await Promise.all([1, 2, 3, 4].map(worker));
await browser.close();

console.log(`Florida: read ${games.length} of ${list.length} games` +
  (failed.length ? `, failed: ${failed.join(', ')}` : ''));
writeFileSync(out, JSON.stringify({ generated: new Date().toISOString(), listed: list.length, games }));
// Fail only if most games couldn't be read; fetch_data.dart then keeps the
// last good copy.
if (games.length < list.length / 2) process.exit(1);
