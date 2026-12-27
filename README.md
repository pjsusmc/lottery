# Lottery Picker

Flutter app that downloads Powerball, Mega Millions and Millionaire for Life
results from nclottery.com, shows the patterns in them, and generates picks.

## Set up (once)

1. Install Flutter (https://docs.flutter.dev/get-started/install/windows) and
   Android Studio, then run `flutter doctor` until Android shows a green check.
2. In PowerShell, from this folder:

   ```powershell
   .\setup.ps1
   ```

   (If scripts are blocked: `powershell -ExecutionPolicy Bypass -File .\setup.ps1`)

3. On your Android phone turn on Developer options → USB debugging, plug it in, then:

   ```powershell
   flutter run --release
   ```

   Or build an installable file with `flutter build apk --release` and copy
   `build\app\outputs\flutter-apk\app-release.apk` to the phone.

iPhone: building for iOS needs a Mac with Xcode; the code itself works on iOS.

## App icon

Source art is in `assets/icon/` (`icon.svg`, plus PNGs). `setup.ps1` installs it;
after editing the PNGs run `dart run flutter_launcher_icons`.

## How far back the app looks

Default is **every draw since the game's current number pools began**:

| Game | Pools | Since | Draws (Nov 2026) |
|---|---|---|---|
| Powerball | 5 of 69 + 1 of 26 | Oct 7, 2015 | ~1,430 (Double Play excluded by default) |
| Mega Millions | 5 of 70 + 1 of 24 | Apr 8, 2025 | ~165 |
| Millionaire for Life | 5 of 58 + 1 of 5 | Feb 22, 2026 | ~255 (daily) |

Older draws used different ball sets, so mixing them in skews the counts.
Shorter windows (last 50/100/200 draws, last 12 months) are available but give
each number only a few appearances, so "hot/cold" there is mostly noise.

## Pick modes

- **Pure random**, **Hot** (weighted toward frequent numbers) or **Due**
  (weighted toward numbers not seen lately).
- **Match typical draw patterns** (on by default): keeps the odd/even split,
  low/high split and sum within the range ~75–80% of past draws fall in, and
  skips any combination already drawn.

- **Codex**: Lottery Codex-style combinatorial templates. Main numbers are split
  into low-odd, low-even, high-odd and high-even groups; the 56 ways 5 numbers
  can fall into those groups are ranked by exact probability and tiered
  Best (~50% of all tickets, 12 templates) / Good / Occasional / Rare. Picks come
  only from Best (or Best + Good) templates, never repeating a past combination.
  The Codex tab lists all 56 templates with odds, expected count and actual NC count.
  Every ticket shows its template and tier.

The Patterns tab runs a chi-square test on the window; for all three games the
counts are consistent with pure chance. No method changes the odds — the app is
for organizing picks you'd make anyway.

## Scratch-offs tab

Pulls every active game from nclottery.com/scratch-off-prizes-remaining (prize
tiers, original odds, prizes left) and ticket prices from nclottery.com/scratch-off.

- **Return now**: estimated prize dollars left per $1 of unsold tickets. Tickets
  sold is estimated from claimed mid-size prizes (2x–20x the price, tiers with
  1,000+ prizes); prizes under 2x the price are assumed unchanged because many
  are cashed late. Checked against all 89 games: the estimate is unbiased
  (median change vs. launch about 0).
- Sort by return now, improvement since launch, top prizes vs. tickets left, or price.
- Filter by price; games with no top prize left are hidden by default.
- Tap a game for every prize tier with odds, prizes left and % left.

## Scratch-offs in other states

The Scratch-offs tab has a state picker: NC, SC, GA, FL, MS, TX. The daily
GitHub job collects every state (`tool/collectors.dart`) and publishes
`data/scratch_<state>.json`; the phone, Windows and web apps all read those
files (NC on phone/Windows still reads nclottery.com directly).

| State | Source | Notes |
|---|---|---|
| SC | sceducationlottery.com game pages | tickets = overall odds x prizes |
| GA | galottery.com top-prizes page | top prizes only, no return estimate |
| FL | floridalottery.com game pages | tables are built by JavaScript, read with a headless browser (`tool/florida/florida.mjs`) |
| MS | mslottery.com game pages | odds per prize level |
| TX | texaslottery.com CSV + game pages | ticket counts published |

Games whose launch payout comes out below 40% or above 100% are dropped as
parsing errors (the job log lists them).

## Default state and location

The Scratch-offs tab opens on North Carolina. If location is allowed, it
switches to the state you're in (when that state is supported); the 📍 button
checks again. Location is approximate and is looked up on the device against
`assets/us_states.json` (US Census state borders, public domain, simplified);
it is never sent anywhere.

## Web version (iPhone and any browser)

Published at https://pjsusmc.github.io/lottery/ by the GitHub workflow
`.github/workflows/web.yml`, which runs on every push and three times a day.

- Browsers can't read nclottery.com directly, so the workflow runs
  `tool/fetch_data.dart`, which downloads the NC draw files and scratch-off data
  and publishes them in the site's `data/` folder. The web app reads those.
- If a download fails, the last published copy is kept (`data/status.json`
  shows which files are fresh).
- iPhone: open the link in Safari, tap Share -> Add to Home Screen.
- Test locally: `dart run tool/fetch_data.dart web/data`, then
  `flutter run -d chrome` (web/data is not committed).
- Note: GitHub pauses scheduled workflows after 60 days with no commits;
  re-enable from the Actions tab if that happens.

## Code

- `lib/games.dart` – game rules, CSV columns, lookback advice
- `lib/draw.dart` – CSV parsing and lookback windows
- `lib/stats.dart` – frequencies, gaps, patterns, chi-square
- `lib/codex.dart` – Codex template math
- `lib/generator.dart` – pick generation
- `lib/repository.dart` – download + on-phone cache (refreshes every 3 h) and saved picks
- `lib/scratchers.dart` – scratch-off parsing and estimates
- `tool/fetch_data.dart` – data collector for the web version and other states
- `tool/collectors.dart` – SC, GA, FL, MS, TX parsers
- `lib/states.dart` – list of states
- `lib/screens/` – UI
