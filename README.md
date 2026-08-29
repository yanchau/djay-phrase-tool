# djay-phrase-tool

A read-only companion tool for [Algoriddim djay Pro](https://www.algoriddim.com/djay-pro-mac) on macOS that adds **live phrase analysis** — a feature DJs have been [asking for since 2016](https://community.algoriddim.com/t/can-we-have-phrase-analysis/23688) and djay has never shipped.

**Just want to install and run it? → Jump to [Setup](#setup).**

> This README describes the current independent-panel version (v1.2.0+) — one small floating panel per deck, auto-positioned above that deck in djay Pro, each freely movable and resizable on its own. Prefer an earlier version instead?
> - **v1.1.0** — a single combined banner (both decks stacked in one panel), also includes a suggested mix-out point and an auto-detected-change countdown that v1.2.0 dropped. Preserved as-is at the [`v1.1.0` tag](https://github.com/yanchau/djay-phrase-tool/tree/v1.1.0) and the [v1.1.0 release](https://github.com/yanchau/djay-phrase-tool/releases/tag/v1.1.0).
> - **v1.0.0** — the original, more visual version: full scrolling waveform, energy scale, tall side-by-side columns. Preserved as-is at the [`v1.0.0` tag](https://github.com/yanchau/djay-phrase-tool/tree/v1.0.0) and the [v1.0.0 release](https://github.com/yanchau/djay-phrase-tool/releases/tag/v1.0.0).

It shows, per deck, in its own small floating panel positioned above that deck in djay Pro (freely movable and resizable, independently of the other deck's panel): which beat/bar/phrase you're in, a countdown to the next phrase boundary (in bars, not just seconds), detected track structure (intro/groove/break/drop/outro), and a countdown to your own next cue point — all without ever writing to djay's database or touching your audio files. Every number is colour-coded by what it means, and hovering any of them shows a plain-language explanation (see [Reading the panel](#reading-the-panel) below).

It's built from three layers, each usable independently:

1. **Live phrase counter** — reads djay Pro's UI in real time via the macOS Accessibility API and computes phrase position from it.
2. **Library reader** — reads djay's own analysis cache (BPM, beatgrid, cue points, waveform) directly, so the phrase counter needs zero manual calibration for any track djay has already analyzed.
3. **Structure & energy detection** — turns djay's cached waveform data into intro/build/drop/break/outro labels and an energy curve, entirely from data djay already computed (no audio file access needed — this works on streamed Apple Music/Spotify/SoundCloud tracks too, not just local files). The panel surfaces this as compact badges and countdowns rather than a full waveform view — a full-size scrolling waveform was tried in an earlier version and dropped after community feedback that it blocked too much of djay Pro's own screen during a live set.

## Why this exists

djay Pro doesn't expose a phrase/structure view anywhere in its UI, on any platform, despite rekordbox (Pioneer) having shipped one for years. This project reverse-engineers djay's own on-disk data — its live accessibility tree, its SQLite library database, and its per-track analysis cache — to build the feature externally, without modifying djay or its data in any way.

Read [`docs/TECHNICAL.md`](docs/TECHNICAL.md) for the full reverse-engineering writeup: the binary formats, the extraction techniques, what's confirmed vs. still a hypothesis, and what didn't work.

## Screenshot

![Two independent floating panels above djay Pro's own waveform view, one per deck: deck number, source icon, title, artist, phrase number in violet, bar/beat position, a countdown to the next phrase boundary, a section badge (INTRO here on both decks), a cue-point countdown, and the 16/32 picker.](docs/images/screenshot.png)

Shown in French here — the panel's own text automatically follows your Mac's system language (French or English), nothing to configure. djay Pro itself is read correctly regardless of which language *it's* set to, independently of this.

Earlier versions of the panel are kept for reference: the single combined banner (v1.1.0) at [`docs/images/screenshot-v1.1-combined-banner.png`](docs/images/screenshot-v1.1-combined-banner.png), and the original tall columns with a full scrolling waveform and energy scale (v1.0.0) at [`docs/images/screenshot-v1-tall-columns.png`](docs/images/screenshot-v1-tall-columns.png).

### Reading the panel

The panel packs a lot into a small space, so **every number and badge you see has its own hover tooltip** — move your mouse over any of them (the phrase number, the countdown, a badge, the deck title) and a small black tooltip pops up explaining exactly what that one thing means, in plain language. You don't need to memorize the table below to use the app; it's there for when you want the full picture at once, or before you've hovered anything yet.

Colour is the other fast read — nothing here is decorative, every colour always means the same thing everywhere in the panel:

| | Colour | Element | Meaning |
|---|---|---|---|
| 🟣 | Violet | Big number | Current phrase number |
| ⚪→🔴 | White, turns red | Phrase countdown (`↓ M17·6.0s`) | Bar + time until the next phrase boundary — red means it's imminent, act now |
| 🟡 | Yellow | `▶ D1·M97 (4.6s)→D2·M1` | Press play on the paused deck in X seconds to land in phase with the other deck |
| 🔵 | Cyan | Small square + countdown | Your own next cue point in djay — ground truth, not a detection |
| 🟠 | Orange | **BREAK** badge | Kick has dropped out |
| ⚪ | Gray | **GROOVE**, **INTRO**, **OUTRO** badges | Normal state, nothing to report |
| 🟢 | Mint/turquoise | **DROP** badge | Detected energy peak (kick back after a break) |

(The emoji above are a stand-in for a quick visual match at a glance — the app's own colours are more muted/desaturated than the raw emoji, matching a dark HUD rather than a traffic light. See the [screenshot](#screenshot) above for the real thing.)

## Safety

**Strictly read-only.** This tool never writes to djay's database, never modifies your audio files, and never sends djay any commands. It only *reads*:

- djay Pro's live accessibility tree (the same UI text macOS's Accessibility Inspector or VoiceOver can already read from any app)
- djay's own SQLite library database, in read-only mode, while djay is running (SQLite's WAL mode is designed for exactly this and was verified safe empirically)
- djay's per-track `.djayMetadata` analysis cache files

If you're uneasy about the SQLite access specifically, quit djay Pro first — reading the database only requires djay to have analyzed a track at some point in the past, not to be running right now (with the one exception that the *live* phrase counter needs djay open, since it reads the UI).

## Project layout

```
PhraseCounterApp/       Swift package — the live HUD app (built on a fork of
                         kyleawayan/djay-pro-bridge, see Credits)
analysis-scripts/       Python reference implementations for the structure/
                         energy detection, and the original binary-format
                         exploration scripts
docs/TECHNICAL.md        Full technical writeup — binary formats, extraction
                         methodology, validation, open questions
```

## Setup

Requires macOS. There are three ways to get it running — pick one:

| | What it is | Best for |
|---|---|---|
| **[① Compile from source](#option-1-compile-from-source-recommended)** | A few Terminal commands you paste in yourself, no account needed | Recommended default — see [Safety](#safety) for why |
| **[② Prebuilt app](#option-2-prebuilt-app-no-compiling)** | Download a ready-to-run `.app`, no Terminal needed | Fastest way to just try it |
| **[③ Claude Code](#option-3-claude-code-no-terminal-experience-needed)** | An AI assistant runs the setup for you and explains each step | Never used Terminal before, want it hand-held |

### Option 1: Compile from source (recommended)

Requires Xcode Command Line Tools — a full Xcode install is not needed to build and run the app, only to run its test suite. No paid account or subscription of any kind is needed for the steps below.

1. **Open Terminal**: press `Cmd + Space`, type `Terminal`, press `Enter`. A plain window with text will open — this is normal.
2. **Install the Xcode Command Line Tools** (skip if you've already installed them before): copy the line below (select it, `Cmd+C`), click inside the Terminal window, paste it (`Cmd+V`), then press `Enter`:
   ```bash
   xcode-select --install
   ```
   A macOS installer window will pop up — click through its prompts to install. This only downloads Apple's own command-line developer tools, nothing from this project.
3. Grant Accessibility permission to whatever terminal app you'll run this from (System Settings → Privacy & Security → Accessibility).
4. Open djay Pro and load a track on at least one deck.
5. Build and run — either:
   - copy, paste (`Cmd+V`), and run these lines in Terminal, one at a time (press `Enter` after each):
     ```bash
     cd PhraseCounterApp
     ```
     ```bash
     ./scripts/build-app.sh
     ```
     ```bash
     open build/PhraseCounterApp.app
     ```
     (`./scripts/build-app.sh` builds a proper `.app` with a fixed identity, rather than `swift run`'s bare binary — see the note below on why that matters. Re-run these same three lines any time you want to rebuild after pulling updates.)
   - or, simpler: just double-click **`Launch PhraseCounterApp.command`** at the repo root — no copying or typing at all (first double-click may show a macOS security prompt — right-click it → Open → Open once instead, then double-click works normally after that). It runs the same build script for you.

   > **Why not just `swift run PhraseCounterApp`?** It works, but it recompiles a bare binary with a *new* code signature every single time — and macOS ties the permissions you grant (Accessibility, access to djay's library data) to that signature. So every rebuild looks like a "new app" and asks you to re-grant permission again, in a loop, each time you pull an update and recompile. `scripts/build-app.sh` builds a real `.app` bundle with a fixed identity instead, so permissions you've already granted keep working across rebuilds. If you're just poking at the Swift code directly, `swift run` is still fine for a quick check — just don't expect it to remember permissions between runs.
   >
   > **"Signed" vs. "signed by Apple"** — two different things, easy to mix up: `scripts/build-app.sh` *does* sign the app (an **ad-hoc** signature, `codesign --sign -`, with a fixed identifier) — that's what gives it a stable identity so macOS remembers your permissions across rebuilds. What it does *not* have is a paid **Apple Developer ID** signature or notarization, which is what actually satisfies Gatekeeper — there's no such certificate behind this project. So you'll still see the "unidentified developer" warning on first launch (Option 2 below walks through it) even though the app is, in the narrower sense, signed. If you still hit permission trouble after that first approval, see [Troubleshooting](#troubleshooting-stuck-on-a-permission-error-or-the-panel-never-shows-real-data) below.
6. Two floating panels appear, one auto-positioned above each deck in djay Pro. For a track djay has already analyzed, the phrase counter starts automatically — no calibration needed. For a track djay hasn't analyzed yet (or if its automatic beatgrid is wrong), press `⌃⌥1` (deck 1) or `⌃⌥2` (deck 2) on the first kick to calibrate manually; djay Pro's own "Edit Grid" corrections are also read and take priority automatically when present.

Each panel is independently resizable (drag any edge/corner, everything in it scales together) and freely movable (drag anywhere on its background) — the auto-positioning above each deck is a best-effort starting point, not a lock; move either one wherever you'd rather have it, it stays there until you quit. Each panel has a close button (×) in its top-left corner — closing either one quits the whole app (it's one process driving both panels, not two separate programs). Panel text follows your Mac's system language — French if your system is set to French, English otherwise (this is about the panel's *own* text; djay Pro's UI itself can be in whatever language you already have it in, read separately — see [`docs/TECHNICAL.md`](docs/TECHNICAL.md#reading-djays-live-ui-accessibility-api)).

### Option 2: Prebuilt app (no compiling)

A prebuilt `.app` — no Xcode Command Line Tools, no Terminal at all. It carries the same fixed ad-hoc signature described in Option 1, but not an Apple Developer ID (see the note there for why those are two different things) — this is a convenience option, not the primary path (see [Safety](#safety) for why source-compile is the documented default) — but if you'd rather just try it first, here's every click, nothing assumed:

> ⚠️ **djay Pro must already be open, with a track loaded on at least one deck, *before* you launch this app** (step 6 below) — the app only checks once, at launch, and doesn't wait or retry. Skip this and it'll show a clear "djay Pro doesn't appear to be running" error when you open it — not silent failure, but easy to avoid by doing djay Pro first.

1. **Go to the Releases page.** Click here: [Releases page](https://github.com/yanchau/djay-phrase-tool/releases/latest). This is GitHub's page for finished, downloadable versions of the project (as opposed to the source code you'd need to compile yourself in Option 1).

2. **Download the app.** Scroll down slightly to a section called **Assets**, and click on `PhraseCounterApp-macOS.zip` to download it. It'll land in your Downloads folder, like any other download.

3. **Unzip it.** Find `PhraseCounterApp-macOS.zip` in Finder (or click it in your browser's download bar) and double-click it. This creates a new file next to it named `PhraseCounterApp.app` — that's the actual app.

4. **Move it somewhere permanent** (optional but recommended): drag `PhraseCounterApp.app` into your **Applications** folder, the same place all your other apps live. You can skip this and run it straight from Downloads too, it'll still work.

5. **Open djay Pro and load a track** on at least one deck — do this now, before the next step (see the warning above).

6. **Open the app for the first time — this needs one extra click because it's not signed by an Apple Developer ID** (there's no such certificate behind this project, so macOS doesn't recognize it yet — see the note in Option 1 above if you're wondering how that squares with "signed"):
   - **Don't** just double-click it — macOS will refuse and show a warning that it's "from an unidentified developer." This is normal and expected, not an error on your end.
   - Instead, **right-click** (or hold `Ctrl` and click) on `PhraseCounterApp.app`
   - Choose **Open** from the menu that appears
   - A dialog pops up warning that the app is from an unidentified developer — click **Open** again on that dialog
   - It only asks this once. From now on, a normal double-click opens it directly.
   - If macOS instead says the app **"is damaged and can't be opened"** (a different, unsigned-app-specific Gatekeeper quirk — moving it to the Trash is *not* actually required, despite what the dialog suggests): open Terminal (`Cmd+Space`, type `Terminal`, `Enter`), type `xattr -cr ` (with a trailing space, don't press Enter yet), drag `PhraseCounterApp.app` into the Terminal window so its path fills in, then press `Enter`. Try opening it again with right-click → Open as above.

7. **Grant Accessibility permission.** The first time it actually runs, macOS will ask for permission to control your Mac's accessibility features — this is what lets the app read djay Pro's on-screen info. Either click **Open System Settings** in that prompt and turn on the toggle for **PhraseCounterApp**, or go there yourself: Apple menu (top-left corner) → System Settings → Privacy & Security → Accessibility. If you already went through this once for an earlier download of the app and it's still not working — a duplicate entry from an older version, a stuck toggle, the panel staying on "not calibrated" — don't guess, follow the exact fix in **[Troubleshooting](#troubleshooting-stuck-on-a-permission-error-or-the-panel-never-shows-real-data)** below, it walks through removing the stale entry and re-granting cleanly.

8. Two floating panels appear, one above each deck in djay Pro, same as Option 1 — phrase counter, bar/beat/phrase position, structure badge, and cue countdown. Same calibration behavior too (`⌃⌥1`/`⌃⌥2` on the first kick for any track djay hasn't auto-analyzed yet).

### Option 3: Claude Code (no Terminal experience needed)

An AI assistant (Claude Code) reads this repo's README and runs the setup for you, explaining each step in plain language and asking permission before anything that changes your Mac. Requires a paid Claude plan or API credits (Claude Code isn't free), but zero coding knowledge.

Full walkthrough: [`docs/GETTING-STARTED-FOR-BEGINNERS.md`](docs/GETTING-STARTED-FOR-BEGINNERS.md) — click it, it opens straight in your browser, nicely formatted, nothing to download first.

## Troubleshooting permission errors or a panel stuck on "Searching"

The app needs two separate macOS permissions. Accessibility lets it read djay's live deck text. Files & Folders / App Data lets it read djay's SQLite library and analysis cache. Use the message in the panel to choose the fix:

- **"Can't start"** means Accessibility is missing. Follow the reset sequence below.
- **"Access to djay's data denied"** means the second permission is missing. Enable PhraseCounterApp under **System Settings → Privacy & Security → Files & Folders**, then quit and relaunch the same app bundle.
- **"Searching djay's database…" while track names are visible** means Accessibility works. The app retries a failed database lookup every five seconds. It also supports djay layouts that expose only remaining time by deriving elapsed time from an unambiguous analyzed track duration. If duplicate library entries share the same title and artist, expose elapsed time once so the app can disambiguate them. If djay hides both time fields, collapse its library browser so a deck time becomes visible.

To reset a stale Accessibility grant:

1. **Open System Settings.** Either click the Apple menu (top-left corner) → **System Settings**, or press `Cmd + Space`, type `System Settings`, and press `Enter`.
2. **Navigate to Accessibility.** In the sidebar on the left, click **Privacy & Security**, then scroll down the right-hand list and click **Accessibility**.
3. **Remove the old entry.** Find **PhraseCounterApp** in the list, click it once to select it, then click the **−** (minus) button just below the list to remove it — do this even if its toggle already looks "on": a stale entry can look enabled without actually being granted.
4. **Launch the app** — double-click `Launch PhraseCounterApp.command`, or however you normally open it.
5. **Click OK on the alert.** An error dialog will appear ("Can't start" / "Impossible de démarrer") — this is expected at this point, not a bug. Click **OK** to dismiss it.
6. **Go back to Accessibility** — same path as step 2: **System Settings → Privacy & Security → Accessibility**. **PhraseCounterApp** should now be listed again (macOS re-adds it automatically the moment the app tries to use Accessibility and gets refused).
7. **Grant the permission.** Turn the toggle next to **PhraseCounterApp** **on**.
8. **Reopen the launcher** — double-click `Launch PhraseCounterApp.command` again. It should now show real data from djay Pro.

macOS ties each permission to the app's exact signed identity. The source-build and release builders both use `com.yanchau.djay-phrase-tool`; switching to a differently signed copy can still require one fresh approval.

## What's read-only vs. what's stored locally

The *only* thing this tool ever writes is your own manual calibrations (if you use `⌃⌥1`/`⌃⌥2`), saved to `~/djay-phrase-tool/data/downbeat-offsets.json` — never inside djay's own data. Nothing about your library ever leaves your machine.

## Known limitations

- The auto-positioning that places each panel above its own deck at launch is a best-effort read of djay's own on-screen layout, not a guarantee — it can land a little off (particularly right after djay's own window is resized or moved), and it only runs once, at launch. Drag either panel to wherever you'd rather have it; it won't reposition itself again on its own.
- djay's Accessibility tree is view-dependent. Elapsed and remaining time can disappear when djay changes panels, especially with the library browser expanded. The app caches prior readings and can derive elapsed time when only remaining time is visible and the matching library entry is unambiguous. If duplicate entries share a title and artist, or if both fields are hidden before the first reading, collapse the library browser until elapsed time is exposed.
- djay only exposes BPM to one decimal place in its UI, which limits the precision of anything derived from the *live* BPM reading over long time spans (this is why a "continuous phase offset between two synced decks" feature was tried and removed — it would have shown drift that doesn't actually exist in djay's own audio engine, which stays phase-locked internally at full precision).
- The automatic structure/transition detection (break/drop/intro/outro boundaries) is a heuristic over djay's own *cached, low-resolution* waveform (~2–11 samples/second, not the real audio) — validated to high precision on some tracks, with real false positives/negatives on others. Your own cue points (read directly, ground truth) are shown alongside it, not as a replacement.
- Two things were investigated and explicitly abandoned after real effort — documented in `docs/TECHNICAL.md` in case someone wants to pick them back up: decoding the musical key from djay's analysis blob (found a plausible field, couldn't find a consistent mapping across test tracks), and decoding per-cue-point custom colors (found the field that appears/disappears with custom colors, couldn't decode its value format).

## Credits

- Built on top of [kyleawayan/djay-pro-bridge](https://github.com/kyleawayan/djay-pro-bridge) (MIT), which did the original Accessibility API groundwork for reading djay Pro's live deck state.
- The competitive-research section of `docs/TECHNICAL.md` also references [parabolala/djtools](https://github.com/parabolala/djtools) and [xsaardo/Djay-Pro-2-Export-Tools](https://github.com/xsaardo/Djay-Pro-2-Export-Tools), earlier projects that explored djay Pro 2's older database format.

## License

MIT — see [`PhraseCounterApp/LICENSE`](PhraseCounterApp/LICENSE).
