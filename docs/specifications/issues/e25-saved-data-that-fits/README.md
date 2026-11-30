# E25 — Saved data that keeps fitting

## Summary

Keep every saved file loadable as it grows, so players can keep months of price history and statistics. Every saved file gets a format version and one shared list of migration steps. Price history moves to a smaller format, older history is packed into one string per item, and a guard keeps each file under what the game can load. A file from any earlier version goes through every step in between on its first login after an update, without losing anything.

## Context

How the limit works:

- A SavedVariables file is Lua code (`TradewrightAuctionDB = { … }`). At login the game compiles each file as one chunk, and every distinct string or number in it takes one slot in that chunk's constant table.
- The limit is 262 142 distinct constants per file, checked with `luac5.1 -p` (the same compiler limit). Past it the game refuses the whole file with "constant table overflow" and the addon starts empty.
- The same value used many times costs one slot. A number and a string with the same digits (`32249` and `"32249"`) cost two. A long string costs one slot, however long it is.
- File size has no hard limit; it costs load time, memory and logout time.

Measured on the author's files (29 November 2026):

| File | Retail | Forever |
| --- | --- | --- |
| AuctionData | 245 859 constants (94 %), 48 MB after 4 scan days | 169 304 (65 %), 59 MB after 12 scan days |
| Professions | 82 055 (31 %), 78 MB | 8 521 (3 %), 5 MB |
| Inventory | 38 061 (15 %), 6 MB | 26 063 (10 %), 2 MB |
| Tradewright (settings, sightings) | 310 (0 %) | 2 402 (1 %) |

- Retail AuctionData gains 13 000 to 41 000 constants per scan day, Forever 2 000 to 29 000. With the current retention (hourly 30 days, daily 180 days) both files overflow.
- The biggest costs on retail: the weighted sum `w` of hourly buckets (67 000 found nowhere else), daily prices (32 000), price steps keyed by number while every other table uses the string id (24 000), and `indexes.byCharacterAuction` (20 000), which nothing reads and nothing trims.
- Daily history packed into one string per item takes about 23 bytes per item a day (78 now) and one constant per item, whatever the number of days.
- Sightings (NPCs, mobs, loot) are low risk: places are rounded to 1/1000 and capped per map, so the cost grows with the number of different NPCs seen (an id and a name each).
- Professions is a size problem, not a constant problem: each saved recipe carries full item details for every reagent and the character's whole specialisation, about 11 KB a recipe.
- Saved data has no common version today: `SCHEMA_VERSION` (13) only reruns compaction, `auction.storageKeyVersion` (2) gates one repair, and `migrateMinProfit`, `MoveOldMailKeeps` and `MoveOldAuctionRules` each check the data's shape on their own.

Decisions taken with the user:

- Every saved file carries its own format version; loading runs every migration step between the saved version and the current one, in order
- History from every earlier version moves over on its own; nobody loses history or has to do anything
- Migration steps stay in the code with no end date, so a player who updates after months away is migrated in one login
- Hourly prices are kept 7 days by default; older days live on as daily prices
- Daily prices for the last 90 days, weekly points after that; kept 180 days by default, up to 2 years (a 1-year default made the retail auction file about 142 MB after a year)
- Professions and Inventory trims are part of this epic, after the price history work

Migration rules for every feature in this epic (the runner is F165):

- A change to a saved shape is a new numbered step for that file. Steps run at load, before anything reads the file, and the file's `formatVersion` records the last step done.
- A file with no `formatVersion` counts as version 0 and goes through every step. That also covers a restored `.bak` file and data carried over by `scripts/migrate-saved-data.mjs`.
- Steps are pure functions in Logic files. Running a step twice changes nothing, so a step stopped part way is simply run again.
- Readers read only the newest shape; the runner makes sure that is all they see.
- The daily rollup runs before any trim, so no hour that has not been folded into a day is dropped.
- Every step keeps a test with a saved table from before it, and one test takes a 1.1.0 table through every step with every item's prices unchanged.
- Before a release, the migration check (F166) runs on copies of real retail and Forever files.

## Scope

- F165: versioned saved files and migration steps
- F166: storage report and migration check (developer tool)
- F167: smaller hourly history and price steps
- F168: size guard and in-game limit
- F169: hourly prices kept 7 days
- F170: packed daily history
- F171: longer history with weekly points
- F172: smaller profession recipes
- F173: Inventory trims and checks on shipped data

## Acceptance criteria

- [ ] F165 to F173 done (implemented and tested offline; not checked in game)
- [ ] A saved file from 1.1.0 loads, goes through every step in one login and shows the same prices, usual prices and charts as before (offline: `storage:report --migrate` on the author's retail and Forever files finds no difference and every file compiles; not checked in game)
- [x] With daily scans for a year at default settings, no saved file passes 80 % of the limit (F166 projection on the author's retail file: 72 % from day 30 to day 365; the auction file is then about 115 MB)
- [x] A player who changes nothing keeps their history; nothing in this epic needs a step from the player

## Results on the author's files (offline, 29 November 2026)

| File | Retail before → after | Forever before → after |
| --- | --- | --- |
| AuctionData | 245 859 constants (94 %), 47.8 MB → 126 903 (48 %), 33.7 MB | 169 304 (65 %), 59.2 MB → 67 799 (26 %), 46.6 MB |
| Professions | 82 055 (31 %), 78.2 MB → 71 694 (27 %), 24.4 MB | 8 521 (3 %), 4.7 MB → 6 407 (2 %), 1.2 MB |
| Inventory | 38 061 (15 %), 5.9 MB → 7 409 (3 %), 0.4 MB | 26 063 (10 %), 2.0 MB → 19 120 (7 %), 1.0 MB |

Forever's AuctionData still holds 30 days of hourly prices right after the steps; the first trim at login takes it to 7. A review of the change found the size guard could wipe daily prices without freeing room, latest prices expiring with the shorter hourly setting, and two retry paths of the auction steps; all four are fixed and tested (see F167, F168, F170).

## Verification

```bash
npm test
npm run storage:report -- "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

In-game on retail and Forever with an existing SavedVariables file: log in after the update → Market tab, item details and tooltips show the same prices as before → run a full scan → log out → the report shows the file well under the limit and at the newest format version.

## Dependencies

- None. F165 and F166 come first: every later feature adds steps to F165's list and is checked with F166.

## Out of scope

- Moving data back to an older shape after a downgrade (F165 leaves a newer file untouched and says so)
- Sharing or syncing history between accounts or players
- Repairing a file that already overflows: the game does not load it, so there is nothing to migrate
