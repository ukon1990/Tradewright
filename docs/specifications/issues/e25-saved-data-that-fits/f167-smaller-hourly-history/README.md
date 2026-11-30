# F167 — Smaller hourly history and price steps

## Summary

Save hourly price history and price steps in a shape that costs far fewer constants, and drop a table nothing reads. On the author's files this takes retail AuctionData from 94 % to about 51 % of the limit and Forever from 65 % to about 24 %, with the same prices shown everywhere.

## Context

- Hourly buckets (`auction.history.hourly[storageKey][hourKey]`) have `m, x, l, n, q, w, t`. `w` is the sum of price × quantity, so almost every value is different: 67 000 constants on retail that appear nowhere else. It is only ever used divided by `q`, as the hour's average price.
- Readers of `w`: `auctionHistoryBucketWeightedSum` and `UpdateAuctionHistoryFromObservation` (`Tradewright_AuctionStore.lua`), `TrimAuctionHistory`, `MarketLogic` (line 29), `GetAuctionPriceSeries` (`Tradewright_PriceHistory.lua`), `BuildCompactAuctionHistoryExport` (`Tradewright_ExportBuild.lua`). The export format (`docs/export-format.md`) has a `weightedSum` column.
- `auction.priceSteps` is keyed by number (`32249`) while `indexes.byItemID` and `itemLastScanAt` use the string (`"32249"`); a number and a string cost one constant each, 24 000 on retail.
- `auction.indexes.byCharacterAuction` is written by `RecordAuctionTransaction` and never read or trimmed: 32 000 rows on retail. `auction.transactions.events` holds the same facts and is capped.
- Forever daily history has 3 615 numbers with decimals. They are units sold (`s`), not prices: every saved price is already whole copper.
- Measured with the E25 analysis: retail 245 859 → 133 457 constants, Forever 169 304 → 63 606.
- `InitAuctionDB`, `TrimAuctionHistory` and `BuildCompactAuctionHistoryExport` are over the lint limits and may not grow.

## Scope

- Hourly buckets save `a`, the hour's average price in whole copper, instead of `w`. A new scan in the same hour updates it as `round((a × q + price × quantity) / (q + quantity))`.
- One accessor for a bucket's average, used by every reader listed above; nothing else reads `a` or `w` directly.
- The export still has a `weightedSum` column, computed as `a × q`, so the export format does not change.
- `priceSteps` keyed by the item id as a string, like the other per-item tables.
- `indexes.byCharacterAuction` no longer written.
- Whole copper for every price in hourly and daily history.
- Migration step for `TradewrightAuctionDB` (F165): after the daily rollup has folded every finished hour, turn `w` into `a`, rekey `priceSteps`, remove `byCharacterAuction`, round prices in hourly and daily history.

## Acceptance criteria

- [ ] After the step, the Market tab, item details, tooltips, usual prices and Opportunities show the same prices as before, to the copper the display shows (offline: every hourly average within a copper, every day and usual price the same; not checked in game)
- [x] A second scan in the same hour gives the same average as the old weighted sum would, within one copper
- [x] The export of hourly history has the same columns; each bucket's `weightedSum` differs from the old one by less than one copper per unit (it is `a × q`, and `a` is the old `w / q` rounded)
- [x] Price steps of an item are found after the step, from a full scan and from a commodity search
- [x] No price with decimals in hourly or daily history after the step
- [x] `storage:report --migrate` (F166) on the author's retail and Forever files: no item differs, and AuctionData is at about 51 % and 24 % after this step
- [x] Tests cover the step with a saved table from 1.1.0

## Done differently

- Long field names of early versions (`min`, `weightedQty`, …) are turned into the short ones by the step, so readers read only the short names.
- A further step (auction step 4) keys price steps and scan times (`itemLastScanAt`) by the item's listing key on this realm instead of the item ID, and leaves the item index (`indexes.byItemID`) out of the file: it is rebuilt from the listing keys at load and dropped at logout. The item ID as text cost the file one constant per item, about 30 000 on retail. Price steps and scan times of an item without a listing are dropped; prices no longer mix between realms.
- Hourly prices are never trimmed before the daily rollup has them (`history.dailyThrough`), whatever the retention.
- An item's latest AH price (snapshot row) and its price steps are kept 30 days after its last scan (`LATEST_PRICE_RETENTION_DAYS`), apart from the hourly setting: with hourly prices kept 7 days they would otherwise go after 7 days too.
- Step 4 builds the item index from the listings when the saved one is gone, and keeps entries already keyed by listing, so it can run twice. Forever's realm id changed on 20 November 2026; price steps and scan times from before that (13 items on the author's file) are dropped, as the reader builds the current realm's key.

## Verification

```bash
npm test
npm run storage:report -- --migrate "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

In-game on retail and Forever with an existing SavedVariables file: note a few items' prices in the Market tab → log in after the update → same prices → full scan → `/reload` → still the same, and the report shows the lower count.

## Dependencies

- F165 (steps), F166 (migration check)

## Out of scope

- Packing history into strings (F170)
- Changing how long hourly history is kept (F169)
