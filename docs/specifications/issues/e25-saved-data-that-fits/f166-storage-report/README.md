# F166 — Storage report and migration check

## Summary

A developer tool that reads a SavedVariables folder and reports, per Tradewright file, how full it is against the game's limit, what fills it and which format version it is at. With `--migrate` it runs the addon's migration steps on a copy and checks that every item's prices come out the same and that the result still loads.

## Context

- The limit is 262 142 distinct constants per saved file. `luac5.1 -p` fails with "constant table overflow" exactly where the game does, so it is the check that a file loads.
- The analysis behind E25 was done by hand with throwaway scripts; this keeps it repeatable for every release and for files players send in.
- The offline tests already run under Lua 5.1 and load the pure Logic files without a game client (`src/Tradewright/tests/run_tests.py`).
- The step lists come from F165.

## Scope

- `scripts/storage-report.lua` (Lua 5.1, never deployed) and `npm run storage:report -- <SavedVariables folder>`:
  - per file: size in MB, distinct constants and share of the limit, format version, `luac5.1 -p` result
  - the sections that cost the most constants: those found only in that section, and those shared with other sections
  - a warning line for a file above 80 %
- `--migrate`: loads each file, runs its migration steps with the addon's own Logic files, and writes the result to a scratch folder, never over the input. Then:
  - compares, per item, the daily prices, usual price and hourly prices before and after, and lists every item that differs
  - runs `luac5.1 -p` on the written file
  - times each step
- `--project <days>`: adds generated scan days with the price spread of the real file and reports when each file would pass 80 %, to check retention defaults
- The constant counter is a pure function in `Tradewright_SavedFormatLogic.lua`, so the size guard (F168) uses the same count
- `docs/development.md`: how to run the report and what to look at before a release

## Acceptance criteria

- [x] On the author's retail file from 29 November 2026 the report shows AuctionData at about 94 %, with hourly history at the top
- [x] The count matches `luac5.1`: a generated file with 262 142 constants passes, one more fails, and the report says so
- [ ] `--migrate` lists an item whose prices differ after a step, and fails (the comparison is written; not yet tried against a broken step)
- [x] The input folder is never written to
- [x] Tests cover the counter (numbers and strings counted apart, array positions not counted)

## Done differently

- The report runs on Linux and macOS (it lists the folder with `ls`). It reads numbers as the Windows client does (`tonumber` with a base stops at 2^32 − 1 there), so `--migrate` fails where the game would.
- `--project` measures from the file how often a scan brings a price the file has not seen (on the author's retail file 0.34 per item and day; a first try that gave every item a new price each day overflowed in 30 days, far above what the real files show), and simulates one full scan a day with the addon's own store, rollup and trim code. It leaves out the size guard, so it shows growth before trimming.

## Verification

```bash
npm test
npm run storage:report -- "<WoW folder>/WTF/Account/<account>/SavedVariables"
npm run storage:report -- --migrate "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

## Dependencies

- F165 (step lists, format version)

## Out of scope

- Running in game (F168 is the in-game guard)
- Repairing a file that already overflows
