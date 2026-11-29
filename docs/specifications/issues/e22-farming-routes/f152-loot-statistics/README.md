# F152 — Loot statistics for every mob and node

## Summary

Every mob and node the player loots gets full drop statistics: which items it dropped, how often, and how many, plus the coin. Items that sell count, not only crafting items. Pick Pocket loot is kept apart from what a corpse drops, and nodes get their names.

## Context

- Today a tally is `tallies[epoch][sourceKey] = { opened, items = { [itemID] = loots that held it } }`, only for item classes trade goods, reagent, gem and recipe (`SourceLogic.IsTalliedClass`). Places live on `npcs[npcID]` and `objects[objectID]`.
- Readers add up `stores` in order, shipped data first (`Tradewright_SourceData.lua`), the player's own record last. Counts are kept per epoch so they can ship without being counted twice (`Seal`, `ShipStore`, `Prune`).
- `DropSources` adds up only the epochs in which the item dropped, so a share reads high once a source has epochs without it.
- `Tradewright_SourceLogic.lua` is at the 700-line limit; new code there needs the shipping and pruning part moved out first.

## Scope

- Move shipping and pruning (`Seal`, `ShipStore`, `Prune` and their helpers) into a file of their own; four TOCs, the build script and the tests load it
- A tally per source holds `opened`, `coin` (copper over all its loots) and per item the loots that held it and the amount looted, e.g. `items = { [itemID] = { held, amount } }`. Old tallies, a number per item, are read as `held = amount`
- Tally every item that has a vendor price or an auction price; quest items with neither stay out
- Coin per loot from the money slot (`GetLootSlotType`), as whole copper
- A share counts every epoch of a source that ever held the item
- Pick Pocket: a loot window that opens just after the player's Pick Pocket cast is a `pickpocket` source of that NPC, counted by loots; the tooltip says "Pickpocketed from"
- Node names: the target name of the player's gathering cast (`UNIT_SPELLCAST_SENT`), saved once per object id and shipped like an NPC name; tooltips name the node instead of "a node or chest in <zone>"
- Tooltip counts read "3 of 12 loots" through one helper for the tooltip and the leveling route

## Acceptance criteria

- [ ] A mob's grey and green drops, coin and amounts are counted; a quest item is not
- [ ] A share that spans an epoch without the item is out of every loot of that source
- [ ] Pick Pocket loot and the same NPC's corpse loot show as two sources
- [ ] A mined node reads by its name in a tooltip
- [ ] A saved record from before this change loads and reads the same shares
- [ ] Shipping and pruning give the same result as before; the build script still runs
- [ ] `npm test` passes; no file over 700 lines

## Verification

```bash
npm test
npm run sources:build   # with a saved file that holds old and new tallies
```

In-game on Forever (full client restart, new file): loot a mob with grey and green drops, pick a pocket and then loot the same mob, mine a vein → `/reload` → `TradewrightSourcesDB` holds amounts, coin, a `p` source and the vein's name → item tooltips show the counts.

## Dependencies

- E16 F129 to F132

## Out of scope

- Counting kills or Pick Pocket casts
- Loot rolled or master-looted to someone else
