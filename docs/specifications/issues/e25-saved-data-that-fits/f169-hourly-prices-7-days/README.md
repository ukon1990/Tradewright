# F169 — Hourly prices kept 7 days

## Summary

Hourly prices are kept 7 days by default instead of 30. Older days live on as daily prices, and every chart or list that goes back further than the hourly prices draws the daily ones, so nothing the player sees goes missing.

## Context

- Hourly history is the main cost that grows with each scan day: on retail, even without the weighted sum (F167), 3 000 to 19 000 new constants a day. At 30 days that alone can pass the limit.
- What reads hourly prices:
  - `MarketLogic.SummarizeHourlyHistory` (7-day and 24-hour averages, Market tab and Opportunities): needs 7 days
  - `MarketSignals.DaysFromHours` and `ItemDays` (days not rolled up yet): needs today and the days since the last rollup
  - `GetAuctionPriceSeries` (item details graph, through `GetItemHistorySeries` and `GetHistoryRangeCutoff`) and the Market item chart (`Tradewright_MarketUI.lua`, `BuildMarketHistorySeries`): show whatever range is picked
  - `TrimPriceSteps` uses the same setting
- The Market chart for longer ranges already draws daily points (`Tradewright_MarketChart.lua`, `MarketSignals.DailyPoints`).
- Settings › Auction house › "Keep hourly prices for": 7, 14, 30, 60, 90 days, default 30, in two defaults lists (`Tradewright_DataInit.lua`, lines 53 and 65) and the Settings tab.
- The rollup at login folds every finished hour into daily prices, so dropping hours older than 7 days keeps each day's average, low, high and quantity.

## Scope

- Default 7 days; choices 3, 7 and 14 days. A saved choice above 14 becomes 14 (migration step for `TradewrightDB`, F165).
- The step runs only after the rollup has folded every finished hour, so no hour that is not in daily history is dropped.
- The item details graph and the Market item chart draw hourly points inside the hourly range and daily points before it, as one line.
- One default for the setting, used by both defaults lists.
- Help text for the setting: older days are kept as daily prices.

## Acceptance criteria

- [ ] A player with 30 days of hourly prices sees the same 30-day chart after the update, with daily points for the days before the last 7 (the item price graph gets the day points, test; not checked in game)
- [x] Usual price, sells a day and the weekday pattern give the same results before and after (they read daily prices, which keep every day)
- [x] A saved choice of 30, 60 or 90 days becomes 14; 7 and 14 stay
- [x] No day is missing from daily history after the hourly days are dropped (test)
- [x] `storage:report --project 30` (F166) shows retail AuctionData under 80 % after 30 scan days (72 %, and still 72 % after 365 days)

## Done differently

- The Market item chart needed no change: past 48 hours it already draws daily prices, which include the days still only in hourly prices.
- Hourly prices are never dropped before the daily rollup holds them (`history.dailyThrough`), whatever the setting, so a player away for weeks loses no day. Settings › Keep hourly prices for now trims at once (the old handler called a function that no longer existed).

## Verification

```bash
npm test
npm run storage:report -- --project 30 "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

In-game on retail: item details › 30-day graph before and after the update → same shape → Settings shows 14 days for a player who had 30.

## Dependencies

- F165, F167

## Out of scope

- Hourly prices packed into strings
- Hour-by-hour detail for days older than the hourly range
