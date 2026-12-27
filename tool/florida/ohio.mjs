// Reads Ohio Lottery scratch-off prize data.
//
//   node tool/florida/ohio.mjs <output.json>
//
// ohiolottery.com loads its "Prizes Remaining" list (printed and remaining
// prizes for every level of every game) with JavaScript, so this opens the
// public pages in a headless browser and saves the data those pages load:
// the prize list, and the game list (overall odds, page addresses).
// tool/fetch_data.dart turns the result into scratch_oh.json.
// (Lives next to florida.mjs to share its Playwright install.)
import { chromium } from 'playwright';
import { writeFileSync } from 'node:fs';

const out = process.argv[2];
if (!out) {
  console.error('usage: node ohio.mjs <output.json>');
  process.exit(64);
}

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/124.0 Safari/537.36';
const SITE = 'https://www.ohiolottery.com/games/scratch-offs';

const browser = await chromium.launch();
const page = await browser.newPage({ userAgent: UA, locale: 'en-US' });

async function dataFrom(url, pattern) {
  const response = page.waitForResponse((r) => pattern.test(r.url()) && r.ok(), { timeout: 90000 });
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 90000 });
  return JSON.parse(await (await response).text()).data;
}

try {
  const prizes = await dataFrom(`${SITE}/prizes-remaining`, /GetFullPrizesRemainingList/);
  const games = await dataFrom(`${SITE}/$50-games/billion`, /GetAllGames/);
  const listed = Object.values(games).reduce((n, list) => n + list.length, 0);
  console.log(`Ohio: prize lists for ${prizes.length} games, ${listed} games listed`);
  if (!prizes.length) throw new Error('no prize lists');
  writeFileSync(out, JSON.stringify({ prizes, games }));
} finally {
  await browser.close();
}
