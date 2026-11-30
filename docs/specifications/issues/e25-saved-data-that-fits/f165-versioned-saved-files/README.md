# F165 — Versioned saved files and migration steps

## Summary

Every saved file carries a format version. Each file has one ordered list of migration steps, and loading the file runs every step between its saved version and the current one, so a file from any earlier version reaches today's shape in one login. Today's one-off migrations become the first steps.

## Context

- Saved files: `TradewrightDB` and `TradewrightSourcesDB` (Tradewright), `TradewrightAuctionDB`, `TradewrightProfessionsDB`, `TradewrightInventoryDB`. `TradewrightLastExport` is the last export, not data, and gets no version. `TradewrightBagsDB` holds nothing any more: the bag module hands its old counts to the inventory module and empties it, so it gets no version either.
- Today there is no common version:
  - `Tradewright.SCHEMA_VERSION` (13, `Tradewright.lua`) is saved on `TradewrightDB` and reruns storage compaction when it goes up (`InitDB`, `CompactSavedVariablesStorage`). It says nothing about the shape of the other files.
  - `auction.storageKeyVersion` (2) gates `ForeverLogic.RepairAuctionStorageKeys` in `InitAuctionDB`.
  - `migrateMinProfit` (`Tradewright_DataInit.lua`), `ProtectionLogic.MoveOldMailKeeps` and `ProtectionLogic.MoveOldAuctionRules` each look at the data to see whether they still need to run.
- Each saved file belongs to one addon, and that addon's files are loaded when the game reads it, so each module can migrate its own file before anything reads it.
- `InitAuctionDB` is over the complexity limit (`scripts/lint-baseline.json`) and may not grow: the step list and the call into the runner live in their own files.

## Scope

- Pure runner in a new `Tradewright_SavedFormatLogic.lua` (util): `Migrate(saved, steps)` runs `steps[n]` for every `n` above `saved.formatVersion` (missing = 0), in order, and writes `formatVersion = n` after each one. Returns the steps run.
- A file whose `formatVersion` is higher than the newest step was saved by a newer Tradewright: the runner leaves it untouched and the addon prints one chat line saying the saved data is from a newer version.
- One step list per saved file, next to the module that owns the file. Every step is a pure function that can run twice without changing the result.
- Today's one-off migrations become the first steps:
  - `TradewrightAuctionDB` step 1: the storage key repair. It is skipped for data that already has `storageKeyVersion = 2`; `storageKeyVersion` is no longer written
  - `TradewrightDB` step 1: the minimum profit setting move (`migrateMinProfit`). The moves of old mail keeps and auction rules stay where they are: they read two files that load at different times, and they already record in the saved store that they ran
  - The other files start at step 1 = "no change", so they carry a version from now on
- Steps run before the first reader: in each module's init (`InitAuctionDB`, `InitDB`, the Inventory, Professions, Bags and sightings init).
- One debug log line per step run: file, step, how long it took.
- `SCHEMA_VERSION` keeps its single job of rerunning compaction; the comment where it is defined says it is not a format version.
- `docs/development.md`: a short section on adding a step (new number at the end of the list, never change or reorder a released step, a test with a saved table from before it).

## Acceptance criteria

- [x] A file with no `formatVersion` goes through every step and ends at the newest version
- [x] A file at version 1 with steps up to 3 runs steps 2 and 3, in that order, and no others
- [x] Running the runner again on a migrated file runs nothing
- [x] A file at a higher version than the code knows is left untouched, and one chat line says so
- [x] Data that went through the old storage key repair is not repaired again; data that did not is
- [x] A 1.1.0 saved table for each file loads with the same settings, rules, keeps and prices as before (offline, `storage:report --migrate` on the author's files)
- [x] Tests cover the runner and every step (`tests/test_saved_format.lua`)
- [ ] Checked in game

## Verification

```bash
npm test
```

The new Lua files go in all four TOCs of their addon; restart the client, `/reload` does not load them.

In-game on retail and Forever with an existing SavedVariables file: log in → settings, posting rules and mail keeps are unchanged → log out → every Tradewright saved file has a `formatVersion`.

## Dependencies

- None

## Out of scope

- Steps back down to an older version
- Changing what `SCHEMA_VERSION` triggers
