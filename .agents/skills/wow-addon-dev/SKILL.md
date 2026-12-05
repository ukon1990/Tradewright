---
name: wow-addon-dev
description: WoW Forever addon development basics for Tradewright — TOC camelot flavor, SavedVariables, Forever vs retail flags, protected API / ToS, reload vs restart.
---

# WoW addon development (Tradewright)

## Client

- Ships for **Forever** (`## AllowLoadGameType: camelot`) and **retail** (`## AllowLoadGameType: standard`); the `Interface` numbers of both are the live patches, kept in `package.json` and written by `npm run interface` from the same code.
- Per-flavor TOCs in every addon: `_Mainline.toc` (retail), `_Forever.toc` + `_Camelot.toc` (Forever), plain `.toc` (fallback). Keep all four identical except `Interface` / `AllowLoadGameType`.
- Detect Forever with interface `16000–16999` via `ForeverLogic.DetectClientFlags` — do **not** use `WOW_PROJECT_ID == MAINLINE` alone.

## TOC & load order

- Five core addons: `Tradewright`, `Tradewright_AuctionData`, `Tradewright_Professions`, `Tradewright_Inventory`, `Tradewright_UI`, plus the optional `Tradewright_Bags` (bag window; loads last).
- List every `.lua` in each TOC (all four flavor variants). **New files need a full client restart**; `/reload` only reloads files already in the TOC.
- `Blizzard_Professions` is **OptionalDeps** so auction modules still load if it is disabled.

## Flags

| Flag | Meaning |
| --- | --- |
| `IS_FOREVER` | Interface 16000–16999 |
| `IS_RETAIL` | True mainline (not Forever) |
| `IS_SUPPORTED` | Retail or Forever — scan, inventory, craft profit, AH dump |

Keep Midnight-only hooks on `IS_RETAIL` (crafting orders UI/materials, concentration, commodity purchase).

## Protected API / ToS

- **Never** automate movement or unlock protected functions.
- Auction queries (`QueryAuctionItems`) and `C_TradeSkillUI.CraftRecipe` are fine when the player initiated the UI context.

## SavedVariables

| Global | Addon |
| --- | --- |
| `TradewrightDB`, `TradewrightLastExport`, `TradewrightSourcesDB`, `TradewrightCartDB` | Core |
| `TradewrightAuctionDB` | AuctionData |
| `TradewrightProfessionsDB` | Professions |
| `TradewrightInventoryDB` | Inventory |
| `TradewrightDataDB` | Data (which restore from the website was merged) |
| `TradewrightBagsDB` | Bags (legacy; adopted into `TradewrightInventoryDB.holdings` and cleared on login) |

## Globals & lint

- `.luacheckrc` lists every global the code reads (`read_globals`: WoW API, frames, constants, TSM/Auctionator) or writes (`globals`: SavedVariables above, `SLASH_*`, `SlashCmdList`, `UISpecialFrames`).
- Using a new WoW API or adding a SavedVariable/slash command → add it there, or `npm test` fails with "accessing undefined variable" / "setting non-standard global".
- Addon-wide state goes on the addon table (`local _, ns = ...`), never a new bare global.

## Performance

- Chunk full AH dumps and inventory snapshots (`C_Timer`).
- Do not block the main thread on large replicate/classic pages without yielding.
