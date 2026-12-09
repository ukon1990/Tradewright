# AGENTS.md — Tradewright (Forever)

## Product

**Tradewright** — multi-module auction / profession / inventory helper pack, adapted for **WoW Forever** (`Interface 16xxx`, game type `camelot`). Prices come from the classic auction house when retail replicate APIs are missing; profession recipes and craft profit still drive the dashboard.

## Runnable pieces

| Piece | Path | Notes |
| --- | --- | --- |
| Core | `src/Tradewright/` | Shared runtime, flags, export, events |
| Auction | `src/Tradewright_AuctionData/` | Snapshot / full scan / AH panel |
| Professions | `src/Tradewright_Professions/` | Scan, crafts engine (orders stay retail-only) |
| Inventory | `src/Tradewright_Inventory/` | Bags/bank snapshot, ledger |
| UI | `src/Tradewright_UI/` | Tradewright window, craft panel, mail |
| Bags (optional) | `src/Tradewright_Bags/` | Bag and bank window grouped by category, other characters as tabs, multi-select; own on/off switches |
| Data (optional) | `src/Tradewright_Data/` | Files the Tradewright desktop app writes from the website (`Data_Market.lua`, `Data_History.lua`, `Data_Community.lua`, `Data_Personal.lua`, `Data_Cart.lua`, shipped empty) and the `TradewrightData` API that reads them. The pack reads it through `src/Tradewright/src/modules/Tradewright_ServerData.lua` (`ServerDataLogic`, `PersonalRestoreLogic`): the fresher of own and server prices, server history filling days without scans, community sightings, a restore merged once at login; nothing from it is saved, and everything works without it. Contract: `docs/desktop-app.md` in the website repository |
| Cart | `src/Tradewright/src/modules/Tradewright_Cart.lua`, `src/Tradewright/src/util/Tradewright_CartLogic.lua` (+ `Tradewright_CartStringLogic.lua`: copy strings, paste), `src/Tradewright_UI/src/ui/Tradewright_Cart*.lua` | The shopping cart shared with the website (`TradewrightCartDB`): merged at login with `Data_Cart.lua`, Cart tab, paste from website, bought by the auction house side panel's Cart; see `docs/development.md#cart` |
| Controller | `src/Tradewright_UI/src/ui/Tradewright_Gamepad.lua` (buttons, marker), `Tradewright_GamepadTargets.lua` (what can be reached), `src/Tradewright/src/util/Tradewright_GamepadLogic.lua` | Controller navigation in the Tradewright window and its popups; see `docs/development.md#controller` |
| Sightings | `src/Tradewright/src/modules/Tradewright_Sources.lua`, `Tradewright_LootSightings.lua`, `src/Tradewright/src/data/Tradewright_SourceData.lua` | Own record of vendors, trainers and loot sources (`TradewrightSourcesDB`), read together with the shipped data file and the community sightings of `Tradewright_Data` |
| Pure helpers | `src/Tradewright/src/util/Tradewright_*Logic.lua` | No WoW API, offline-testable: `ForeverLogic` (client flags, storage keys, export encoding), `AuctionLogic`, `MarketLogic`, `MailLogic`, `IncomeLogic`, `FlipLogic` (flips, the plan that fits the player's gold), `FlipResultLogic` (what bought flips made), `FilterLogic`, `MaterialLogic`, `SkillUpLogic`, `LevelingRouteLogic`, `StartLogic` (Get started steps), `ThemeLogic` (theme palettes, contrast), `VersionLogic` (version comparison, version message), `SourceLogic` (sightings store; shipping and pruning in `SourceShipping`), `RouteLogic` (farming routes, worth per loot, browsing in `RouteBrowseLogic`), `DensityLogic` (mobs seen at once, dungeon runs), `MapTileLogic` (side pane map tiles), `ProtectionLogic` (protected items rules, keep amounts, restock), `SalvageLogLogic` (salvage log, prices from the nearest full scan, history totals), `SalvageQueueLogic` (disenchant list, next bag slot, button macro), `ExpansionLogic` (expansion filter tags, item and recipe tier lookup), `SavedFormatLogic` (format versions and migration steps of the saved files, constants against the load limit), `AuctionFormatLogic` / `InventoryFormatLogic` (their files' steps), `DailyPackLogic` (an item's daily prices as one string), … |
| Tests | `src/Tradewright/tests/run_tests.py` | Offline Lua 5.1 (no WoW client) |
| Lint | `scripts/lint.py`, `.luacheckrc`, `scripts/lint-baseline.json` | luacheck + file/function size + complexity, ratcheted |
| Specs | `docs/specifications/` | Issues / backlog |
| Deploy | `scripts/deploy.mjs`, `deploy.config.json` | Copies `src/*` into the game AddOns folders |
| Release | `scripts/release.mjs`, `scripts/interface.mjs`, `scripts/package.mjs`, `scripts/changelog.mjs`, `scripts/curseforge-versions.mjs`, `scripts/addon-files.mjs`, `scripts/release-manifest.mjs`, `.github/workflows/release.yml`, `CHANGELOG.md` | The version lives in `package.json`; `npm run release -- <version>` writes it into every TOC, tests, commits and tags. `npm run package` builds the plain and the `-app` zip with the files a deploy copies; `scripts/release-manifest.mjs` writes the desktop app's `manifest.json` for both; steps in `docs/development.md#release` |
| Saved data | `src/Tradewright/src/core/Tradewright_SavedFormat.lua`, `Tradewright_SavedSize.lua`, `scripts/storage-report.lua` (+ `scripts/storage-report/`), `npm run storage:report` | Each saved global has a `formatVersion`; loading runs every migration step after it. The report shows how full each saved file is against what the game loads, checks migrations on a copy (`--migrate`) and projects growth (`--project <days>`); see `docs/development.md#saved-data` |
| Saved-data move | `scripts/migrate-saved-data.mjs` | One-time: carries saved data from the old name (AuctionHelper) over to Tradewright |
| Shipped sightings | `scripts/build-source-data.mjs` (+ `.lua`), `npm run sources:build` | Builds sealed sightings from saved data into `Tradewright_SourceData.lua`; in game first: `/tradewright sources seal`, then log out |
| Enchant scrolls | `scripts/build-enchant-scroll-data.mjs`, `npm run enchants:build` | Builds `Tradewright_EnchantScrollData.lua` (enchant spell → the scroll it makes on a vellum) from the game's SpellEffect table; rerun after a patch adds enchants |
| Expansions | `scripts/build-expansion-data.mjs`, `npm run expansions:build` | Builds `Tradewright_ExpansionData.lua` (expansion of every item from ItemSparse, of every profession tier from SkillLine) from the retail client's tables on wago.tools; rerun after a patch adds items |
| Profession steps | `scripts/fetch-npc-pages.mjs`, `scripts/build-profession-data.mjs`, `npm run professions:build` | Builds `Tradewright_ProfessionStepData.lua` (trainer, book or quest behind each skill cap) and `Tradewright_VendorRecipeData.lua` (recipe vendors) for Forever from saved web pages; retail is by hand in `Tradewright_ProfessionStepDataRetail.lua`. Rules in `ProfessionStepLogic`; sources and gaps in `docs/research/profession-steps.md` |
| Minimap tiles | `scripts/build-minimap-tiles.mjs`, `npm run minimap:build` | Builds `Tradewright_MinimapTileData.lua` (minimap tile textures of each Forever continent) from the game's Map table and map files on wago.tools; rerun after a patch changes the world |
| Not disenchantable | `scripts/build-no-disenchant-data.mjs`, `npm run nodisenchant:build` | Builds `Tradewright_NoDisenchantData.lua` (gear the game will not disenchant, e.g. enchanter wands) from the game's ItemSparse flags, Forever plus Classic Era; rerun after a patch adds items |

## Repo layout

- `src/` holds only the addon folders; each `src/<Addon>/` is copied verbatim into `Interface/AddOns/<Addon>/`.
- Repo tooling (agents, skills, scripts, `package.json`) lives at the root and is never deployed.
- Documentation lives in `docs/` at the root: specifications, development guide, export format, research.
- `tests/`, `docs/`, dotfiles and `*.md` inside addon folders are excluded from deploy (see `deploy.config.json`). Licence and notice files (`LICENSE*`, `COPYING*`, `NOTICE*`, `THIRD-PARTY-NOTICES*`) always ship, also as `.md`, unless they sit inside an excluded folder.

## Dependencies

| Dep | TOC | Usage |
| --- | --- | --- |
| Blizzard_Professions | `OptionalDeps` | Soft; Forever may ship a subset of DF profession UI |
| Questie, QuestieDB | `OptionalDeps` (AuctionData) | Soft; vendor places for vendors not visited yet |
| Tradewright_Data | `OptionalDeps` (core, AuctionData, Professions) | Soft; data from the desktop app, read through `Tradewright_ServerData.lua` |
| TomTom | none | Soft; waypoint arrow when the game's own is unavailable |
| LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0 | bundled in `src/Tradewright_UI/Libs/` | Minimap button. Kept as published: never edited, not linted; licences in `src/Tradewright_UI/THIRD-PARTY-NOTICES.md` |

Load order: `Tradewright_Data` (optional, standalone) → `Tradewright` → `Tradewright_AuctionData` + `Tradewright_Professions` → `Tradewright_Inventory` → `Tradewright_UI` → `Tradewright_Bags` (optional; the pack works without it).

## Hard rules

- **Code must be maintainable by a human**: a developer new to a file can read, understand and safely change it. Lint limits, names, comments and tests serve this; passing lint is not enough. Details: `.agents/skills/wow-addon-issue-work/focus/code-quality.md`.
- Clear names, one word per concept (see the glossary in `focus/code-quality.md`). Comments explain why, API quirks or invariants; no feature or epic ids in code comments (they belong in commit messages and issue files).
- Tests guard behaviour that could break (math, selection, saved formats, Forever-vs-retail branches); no tests for their own sake.
- Forever detection is by **interface version** `16000–16999`, not `WOW_PROJECT_ID` alone (Forever shares mainline project id).
- `IS_RETAIL` = true mainline only; `IS_SUPPORTED` = retail **or** Forever.
- Midnight-only systems (crafting orders, concentration, commodity auto-buy, warband when API missing) stay behind `IS_RETAIL` / capability checks.
- No protected API automation (ToS). AH scan and profession craft clicks use public APIs only.
- KISS / DRY / minimal LOC — see `.agents/skills/wow-addon-issue-work/focus/code-quality.md`.
- Quality gate (enforced by `npm test`): files ≤ 700 lines, functions ≤ 40 lines, complexity ≤ 10, ≤ 5 params, luacheck clean. Existing debt is frozen in `scripts/lint-baseline.json`; new code must meet the limits and legacy offenders may not grow. Fix failures in code, never by loosening the baseline; run `npm run lint:baseline` only when lint reports debt went down.
- Copper is saved as whole numbers: round averages and per-unit prices before they go into SavedVariables. Each different number is a constant of its own in the saved file, and the game refuses to load a file with more than 262 143 of them ("constant table overflow"). Check new saved data with `npm run storage:report`.
- A change to a saved shape is a new migration step at the end of that file's list in `SavedFormatLogic.STEPS` (pure, safe to run twice, tested with a saved table from before it). Released steps are never changed or removed, so data from any earlier version still comes up to date.
- Text the player sees is written as `L["..."]` (`Tradewright_Locale.lua`); logic never depends on English game text: use IDs and the game's own strings. `npm test` checks translation files against the texts in code (`scripts/locale-keys.py`).
- New WoW API / SavedVariable / slash command → add it to `.luacheckrc` (`read_globals` / `globals`).
- Everything in the Tradewright window and its popups must work with a controller: clickable things are `Button`, `CheckButton` or `EditBox` with `OnClick`, never a plain frame with `OnMouseDown`, and nothing needs dragging, hovering or a modifier key without another way to do it. A new popup goes in `POPUP_NAMES`. Details: `docs/development.md#controller`.
- `Tradewright_Bags` must stay optional: nothing outside it may require it (check `pe.ApplyBagTakeover ~= nil`), and it replaces no game global, so its switch works without `/reload`.
- Each addon ships **four TOCs**: `<Addon>_Mainline.toc` (retail / `standard`), `<Addon>_Forever.toc` + `<Addon>_Camelot.toc` (Forever / `camelot`), and `<Addon>.toc` (fallback, Forever headers). The client loads the flavor-suffixed one. The `Interface` numbers live only in `package.json` (`interface`: the live retail and Forever patch); after a game patch change them there and run `npm run interface`. When adding/removing a `.lua` or changing a header, edit **all four** — only `Interface` and `AllowLoadGameType` may differ (`npm test` enforces this).
- New `.lua` files need a **full client restart**; `/reload` only reloads already-listed TOC files.
- `CHANGELOG.md` entries become the GitHub and CurseForge release notes: one short, calm line per change (`- Area: what changed.`), simple and straight to the point. Each line names what the player can now do or what works now (e.g. "You can now bind a key to post or buy auctions"). No mechanics, file paths, error texts or warnings about what could go wrong; that detail belongs in commit messages and the in-game Help tab.

## Agent skills

Load from `.agents/skills/` (`.claude/skills` is a symlink to the same folder):

- `wow-addon-dev` — TOC, SavedVariables, Forever vs retail flags
- `wow-addon-issue-planning` — draft → confirm → write issues
- `wow-addon-issue-work` — implement + review + verify
- `focus/code-quality.md`, `focus/lua-wow.md`, `focus/auction-forever.md`

## Verify

```bash
npm test             # offline Lua tests, then lint
npm run lint         # lint only (luacheck + size/complexity ratchet)
npm run lint:baseline  # lock in reduced debt after a cleanup
```

Lint requires `luacheck` on PATH (`sudo pacman -S luacheck`, or `luarocks install luacheck`; `LUACHECK=/path` overrides). Full tool setup: [docs/development.md](docs/development.md#setup).

## Deploy

```bash
npm run deploy:local     # all targets
npm run deploy:forever   # Forever only
npm run deploy:retail    # retail only
npm run deploy:dry       # show what would be replaced
```

Each deploy deletes and recopies every addon folder found in `src/` in the target `Interface/AddOns` (keeping the `Tradewright_Data/Data_*.lua` files the desktop app wrote, `keep` in `deploy.config.json`), and removes the folders listed under `retired` in `deploy.config.json` (the pack's earlier name). Target paths are per machine and live in untracked `deploy.config.local.json` (`{"targets": {"forever": "..."}}`; template in `deploy.config.local.example.json`).

In-game: enable the five core modules (and `Tradewright_Bags` for the bag window), `/reload` (or restart if TOC changed), `/tw` (or `/tradewright`) opens UI, full AH scan with house open fills prices, profession Scan stores recipes/reagents, Crafts tab shows profit.
