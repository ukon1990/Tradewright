# F170 — Packed daily history

## Summary

Each item's daily prices are saved as one string instead of a table per day. The cost against the game's limit stops growing with the number of days kept, and the file gets about three times smaller per day, so daily history can be kept for months.

## Context

- `auction.history.daily[storageKey][dayTs] = { p, lo, hi, q, n, s, g, c }`, written by `RollupDailyAuctionHistory` and trimmed by `trimDailyHistory` (`Tradewright_PriceHistory.lua`).
- Every reader goes through `GetDailyPriceHistory` / `MarketSignals.ItemDays`, except `MarketSignals.CountHistoryDays`, which walks `history.daily` for the number of days with prices. Readers through `GetDailyPriceHistory`: usual price, sells a day, weekday pattern, Market chart (`DailyPoints`), Opportunities history coverage.
- Retail adds 4 000 to 19 000 constants a day in daily history; a string per item costs one constant per item whatever the number of days.
- Measured on the author's files: about 23 bytes per item a day packed, against about 78 now. Retail sees about 28 000 items a day (about 650 KB a day packed), Forever about 7 000 (about 165 KB).
- A Lua string can hold any length; the game reads it as one constant.

## Scope

- Codec in a new pure `Tradewright_DailyPackLogic.lua` (util): one string per item, days oldest first; per day the gap in days since the previous day and the prices as differences from the day before, in base 36, empty fields left out. Decode gives the same tables `ItemDays` returns today.
- Saved under a new key, `auction.history.dailyPacked[storageKey]`, so an older addon version sees no daily history rather than failing on a string.
- `GetDailyPriceHistory` decodes on demand and caches per item; the cache is cleared when the rollup or a trim changes the strings.
- `CountHistoryDays` reads the packed strings without decoding every item: the day of each item's newest entry is enough.
- The rollup appends finished days to the end of the string; trimming cuts days off the front.
- Migration step for `TradewrightAuctionDB` (F165): pack `history.daily` into `history.dailyPacked`, check per item that the decoded days equal the old tables, then remove `history.daily`. If any item does not match, the step stops without changing anything: the version stays, the old tables stay, one chat line asks for a bug report, and charts show no daily history until a fixed version runs the step. Nothing is lost.
- The first login after the update packs everything once; F166 measures how long it takes on a retail-size file, and the work is spread over frames if it is longer than a moment.

## Acceptance criteria

- [x] Encode then decode gives back the same days for: one day, days with gaps, items with only some fields, prices up to the gold cap (and all 165 454 days in the author's two files)
- [ ] After the step, usual price, sells a day, weekday pattern, the Market chart and Opportunities give the same results as before (offline: every day and usual price the same; not checked in game)
- [x] `storage:report --migrate` on the author's files: no item differs, and the daily history costs about one constant per item
- [x] `storage:report --project 180` shows retail AuctionData under 80 % after 180 scan days at default settings (72 % from day 30 to day 365)
- [x] A rollup after the step appends the new day; a trim removes the oldest
- [x] An item that would not decode to its old days stops the step, and the saved data is left exactly as it was (test)
- [x] Tests cover the codec, the step and the rollup on packed data (`tests/test_daily_pack.lua`, `test_saved_format.lua`, `test_price_history_storage.lua`)

## Done differently

- Entries are newest first and each stands alone (its day and prices in full, lo and hi as distances from the price) instead of differences from the day before. Adding a day, cutting the oldest and folding weeks then touch only those entries, and a binary search finds where to cut. On the author's files an entry takes 22 to 23 bytes, as planned.
- If the step runs late (after failing once), logins have meanwhile added days to the packed strings; the old days are added to them, so none is lost.
- Base 36 is read with arithmetic, not `tonumber(text, 36)`: on the Windows client that goes through a 32-bit `strtoul` and reads every number past 4 294 967 295 as that number. The first in-game login on retail hit it (2 517 values above it, up to the gold cap): the step's pack-back check stopped it and the file stayed as it was. A retry on that file keeps all 82 783 old days and the 26 813 the login added.
- `GetDailyPriceHistory(storageKey, fromTs)` decodes only the days from `fromTs`; usual price and sales a day pass their window.
- `CountHistoryDays` reads the day of every day entry (weeks are left out); it stops at its limit, which is small where it is used.
- The step runs once, while the loading screen is up (the file's addon is loading), so it is not spread over frames: on the author's retail file all auction steps take about 1.5 s offline under Lua 5.1, Forever about 1.7 s.
- Packing raises today's count once (each item's string is a constant, while the daily numbers it replaces were mostly shared with hourly prices): retail 133 458 → 156 906 after this step. From then on, daily history no longer grows with the days kept.

## Verification

```bash
npm test
npm run storage:report -- --migrate "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

The new Lua file goes in all four TOCs of the Tradewright addon; restart the client.

In-game on retail and Forever with an existing SavedVariables file: note an item's usual price and its chart → log in after the update → the same → next day, log in → the new day is in the chart.

## Dependencies

- F165, F166, F167

## Out of scope

- Packing hourly history
- Weekly points for older days (F171)
