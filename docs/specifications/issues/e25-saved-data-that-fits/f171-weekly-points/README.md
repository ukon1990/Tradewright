# F171 — Longer history with weekly points

## Summary

Prices are kept up to 2 years: one point a day for the last 90 days, one point a week before that. Players can look back over a season or a year without the saved file growing out of hand.

## Context

- Packed daily history (F170) removes the constant limit for daily prices; what is left is file size. At about 650 KB a scan day on retail, 2 years of daily points would be about 470 MB.
- With weekly points after 90 days: retail about 85 MB of price history a year (90 days × 650 KB + 39 weeks × 650 KB), Forever about 20 MB (from F170's measured 23 bytes per item and point).
- Usual price looks back 7, 14 or 30 days, sells a day and the weekday pattern use recent days, Opportunities needs 5 days: all within 90 days.
- The Market chart draws daily points from `MarketSignals.DailyPoints`.
- Settings › Auction house › "Keep daily prices for": 90, 180 or 365 days, default 180.

## Scope

- When a day becomes older than 90 days, it is folded into its week: average price weighted by quantity, lowest low, highest high, total quantity, days seen. Weeks start on Monday (UTC).
- Weekly points are saved in the same packed string as the days, marked as weeks, so one item still costs one constant.
- The setting becomes "Keep prices for": 90 days, 180 days, 1 year, 2 years; default 180 days (as before). Help text: daily for the last 90 days, weekly before that. A saved choice keeps its length.
- Charts over more than 90 days draw the weekly points as one line with the daily points.
- The rollup at login folds days older than 90 days into weeks, so the first login after the update folds the old days: no migration step is needed, and readers read days and weeks alike.
- `storage:report --project` (F166) knows weekly folding.

## Acceptance criteria

- [x] A week keeps the average listed quantity of its days (a stock level, not a total) and the totals of scans, units sold, hours and scan pairs.
- [x] A day turning 91 days old is folded into its week, and the week's average matches the days it came from (test). A week is folded once all its days are older than 90 days, so up to 6 days past 90 stay days for a while.
- [x] Usual price, sells a day and Opportunities give the same results as before (they read only the last 30 days). The weekday pattern reads days only, so it now looks back at most about 90 days instead of every saved day
- [ ] A 1-year chart shows weekly points before the last 90 days and daily points after, as one line (Market chart has a "1 year" range; not checked in game)
- [x] `storage:report --project 365` shows retail AuctionData under 80 % of the limit and under about 90 MB of price history: 72 % all year long. At the 180-day default the whole auction file is about 115 MB after a year; a 1-year default made it 142 MB (about 90 MB of it daily and weekly prices, 62 MB of that the 90 days of daily points), so the default stays 180 days
- [x] A saved choice of 90, 180 or 365 days keeps that length

## Verification

```bash
npm test
npm run storage:report -- --project 365 "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

In-game: Settings › Auction house › Keep prices for › 1 year → an item's chart over the longest range shows the history.

## Dependencies

- F170

## Out of scope

- Monthly points or keeping more than 2 years
- Fewer than 90 days of daily points, which make up most of the file's size
- Keeping long history only for chosen items
