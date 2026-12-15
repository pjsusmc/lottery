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
const context = await browser.newContext({ userAgent: UA, locale: 'en-US' });
// Skip pictures and fonts; everything else loads as in a normal browser.
await context.route('**/*', (route) =>
  ['image', 'media', 'font'].includes(route.request().resourceType()) ? route.abort() : route.continue());

const queue = [...list];
const games = [];
const failed = [];
const noTable = []; // games Florida shows without a prize table (no data to read)
const started = Date.now();
const BUDGET_MS = 12 * 60 * 1000; // never spend more than 12 minutes
let diagnosed = false;

async function worker() {
  const page = await context.newPage();
  // Remember what Florida's data service answered, to explain failures.
  const apiAnswers = [];
  page.on('response', (r) => {
    if (/azure-api\.net|scratch/i.test(r.url())) apiAnswers.push(`${r.status()} ${r.url().slice(0, 110)}`);
  });
  while (queue.length) {
    if (Date.now() - started > BUDGET_MS) {
      console.log('Time budget used up; stopping.');
      queue.length = 0;
      break;
    }
    // If the first dozen games all fail, the rest will too: stop early.
    if (games.length === 0 && failed.length >= 12) {
      console.log('No Florida table could be read; stopping early.');
      queue.length = 0;
      break;
    }
    const g = queue.shift();
    apiAnswers.length = 0;
    try {
      // The prize table is filled in from Florida's data service.
      const answered = page.waitForResponse((r) => /getscratchinfo/i.test(r.url()), { timeout: 30000 });
      await page.goto(`https://floridalottery.com/games/scratch-offs/view?id=${g.id}`,
        { waitUntil: 'domcontentloaded', timeout: 45000 });
      await answered;
      // Give the page a moment to draw the table, then read it. The prize
      // amount is a <th> in each row, the odds and counts are <td>s.
      const read = () => page.evaluate(() => {
        const rows = [...document.querySelectorAll('table tr')]
          .map((r) => [...r.querySelectorAll('th, td')].map((c) => c.textContent.trim()))
          .filter((c) => c.length >= 3 && c[0].startsWith('$') && /1-in-/.test(c[1]));
        const m = document.body.textContent.match(/OVERALL ODDS\s*1\s*:\s*([\d.]+)/i);
        return { rows, overall: m ? Number(m[1]) : null };
      });
      let data = await read();
      for (let i = 0; i < 10 && !data.rows.length; i++) {
        await page.waitForTimeout(500);
        data = await read();
      }
      if (!data.rows.length) {
        noTable.push(g.id); // some games have no prize data on the site
        continue;
      }
      games.push({ id: g.id, name: g.name, price: g.price, overall: data.overall, rows: data.rows });
    } catch (e) {
      failed.push(g.id);
      console.log(`FAILED ${g.id} ${g.name}: ${e.message.split('\n')[0]}`);
      if (!diagnosed) {
        diagnosed = true;
        const text = await page.evaluate(() => document.body?.innerText ?? '').catch(() => '');
        console.log('--- diagnosis for the first failure ---');
        console.log(`page title: ${await page.title().catch(() => '?')}`);
        console.log(`data service answers: ${apiAnswers.join(' | ') || 'none'}`);
        console.log(`page text: ${text.replace(/\s+/g, ' ').slice(0, 400)}`);
        console.log('---------------------------------------');
      }
    }
  }
  await page.close();
}

await Promise.all([1, 2, 3, 4].map(worker));
await browser.close();

console.log(`Florida: read ${games.length} of ${list.length} games` +
  (noTable.length ? `; ${noTable.length} have no prize table on the site` : '') +
  (failed.length ? `; failed: ${failed.join(', ')}` : ''));
writeFileSync(out, JSON.stringify({ generated: new Date().toISOString(), listed: list.length, games }));
// Fail only if most games couldn't be read; fetch_data.dart then keeps the
// last good copy.
if (games.length < (list.length - noTable.length) / 2) process.exit(1);
