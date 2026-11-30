# F173 — Inventory trims and checks on shipped data

## Summary

The Inventory file stops keeping entries with nothing in them and names it does not need. The build scripts for the data that ships with the addon check that their output still loads.

## Context

- `TradewrightInventoryDB.itemHistory` has 31 073 entries on the author's retail file (31 000 constants, 15 % of the limit with the rest of the file). Most hold only zero quantities: `quantity.latest.value = 0` and zero rows in `latestByChar`, with no buckets. `CompactItemHistoryStorage` (`Tradewright_ItemAnalytics.lua`) drops only rows that are fully empty, so these stay.
- `ledger.itemIDsByName` (`Tradewright_Ledger.lua`, `LearnItemName`) remembers the name of every item the addon shows, so a sale mail, which names the item but has no id, still finds its icon. It holds 14 612 names on Forever and keeps growing with every item shown; only items the player sells or buys by mail need it.
- Sightings (`TradewrightSourcesDB`) need no change: places are rounded to 1/1000 and capped per map; the F166 report watches them.
- The shipped data files (`src/Tradewright/src/data/*.lua`) are Lua chunks with the same limit. `Tradewright_SourceData.lua` grows each time sightings are sealed and built (`npm run sources:build`). The build scripts (`scripts/build-*.mjs`) write their files without checking them.

## Scope

- Item history entries whose quantities are all zero and that have no buckets are dropped by the compaction; an entry comes back the next time the item is owned.
- `itemIDsByName` keeps the names of items in the ledger and in sale, purchase and expired mail; other names are dropped by a migration step for `TradewrightInventoryDB` (F165) and are no longer learned.
- Every `scripts/build-*.mjs` runs `luac5.1 -p` on its output and fails the build when it does not compile, naming the file.
- The F166 report covers `TradewrightSourcesDB` sections (NPCs, objects, tallies, sold, taught).

## Acceptance criteria

- [x] After the step, the retail Inventory file has item history only for items owned, crafted or with quantity buckets
- [ ] A sale mail of an item sold before the update still shows its icon and name in the ledger (names the ledger uses are kept; not checked in game)
- [ ] Owned items, bag and bank counts and the item log show the same as before (offline: nothing with content is dropped; not checked in game)
- [x] A build script given output that does not compile fails with the file name
- [x] Tests cover the trim and the name list

## Done differently

- The step keeps every remembered name: one may belong to an item still listed, or to sale mail not opened yet, and nothing in the inventory file says which. From now on only the names of items a character or the warband bank holds are learned, so the list stops growing with every item the addon shows.

## Verification

```bash
npm test
npm run sources:build
npm run storage:report -- "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

In-game on retail and Forever: Inventory and the ledger show the same as before the update → collect a sale mail → the sold item shows its icon.

## Dependencies

- F165, F166

## Out of scope

- Changing what the sightings store keeps
- Changing the item log or wallet history
