# F168 — Size guard and in-game limit

## Summary

The addon counts how full its auction file is and never lets it reach the game's limit. When it gets close, the oldest price history is trimmed first and the player is told in one chat line. The Settings tab shows how full the saved price data is.

## Context

- A file past 262 142 distinct constants is refused by the game at the next login, and the addon starts empty. The `.bak` copy only holds the previous save until the next logout.
- Prices arrive from full scans, commodity searches and visible refreshes; full scans add the most.
- The constant counter is a pure function in `Tradewright_SavedFormatLogic.lua` (F166), so the game and the report count the same way.
- Settings › Auction house already has "Keep hourly prices for" and "Keep daily prices for" (`Tradewright_SettingsTab.lua`, which is close to the 700-line limit).

## Scope

- Count the distinct constants of `TradewrightAuctionDB` after the rollup at login and after each full scan. Spread the count over several frames when it takes longer than a frame should, so the game does not stall.
- Above 80 % of the limit: drop the oldest hourly days, then the oldest daily days, until the count is under 70 %. Never drop today's prices or the latest snapshot.
- One chat line when history is trimmed: how many days, and that the setting can be lowered to keep it from happening.
- Settings › Auction house shows "Saved price data: N % of what the game can load" under the retention settings; the line turns to the warning colour above 70 %.
- The same count for the other Tradewright files is shown in `/tw storage` (one line each), without trimming them.

## Acceptance criteria

- [x] A generated auction table at 85 % is trimmed to under 70 %, oldest days first, and today's prices are kept (the test uses 90 %)
- [x] The count matches `luac5.1` on the same table (test with a generated table)
- [ ] Counting a retail-size file does not freeze the game for more than a frame or two (the count runs 8 ms a frame; not checked in game)
- [ ] The Settings line and `/tw storage` show the same share as `storage:report` (same counter; not checked in game)
- [x] Tests cover the trim order and the stop point

## Done differently

- Old daily days are not dropped: an item's daily prices are one string however many days it holds, so dropping days frees almost nothing (a review showed it could wipe every item's daily prices without getting under the line). Once hourly prices are down to the days the rollup holds, the guard removes the items seen longest ago, about 5 % of them at a time (at least 100), never one seen today, with all their prices, and says how many in chat.
- An hourly day is only dropped when the daily rollup already holds it.
- A failed count clears the guard's busy flag, so the next login or full scan counts again.

## Verification

```bash
npm test
```

In-game on retail: Settings › Auction house shows the share → `/tw storage` lists every file → full scan → the share goes up and matches `npm run storage:report` after logout.

## Dependencies

- F166 (counter), F167 (so the guard does not trim on today's files)

## Out of scope

- Trimming Professions, Inventory or sightings data
- Packing history (F170)
