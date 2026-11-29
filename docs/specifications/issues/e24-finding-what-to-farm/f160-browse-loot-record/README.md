# F160 — Browse items, mobs and nodes

## Summary

Two browse modes in the Routes view, beside For an item. Items lists every item looted, ranked by what its best mob or node is worth a loot. Mobs and nodes lists everything looted from, ranked the same way, with what it gives most. Filters: zone (where you are, or all zones), item type or kind, Counts for me. The side pane holds its data in tables; drops show their chance so far.

## Context

- Built during E22 work on request, before this issue was written; this issue records it.
- `RouteLogic.BrowseTargets`, `RouteLogic.BrowseItems` and `RouteLogic.TargetDrops` (`Tradewright_RouteBrowseLogic.lua`), data in `Tradewright_FarmRouteData.lua`, view in `Tradewright_FarmRouteBrowse.lua`.

## Scope

- Mode buttons For an item, Items, Mobs and nodes in the Routes view
- Items: item, type, how the best place gives it, usual price, best from, share, worth a loot, rating; side pane: best places table, Show its routes, Follow best
- Mobs and nodes: name, kind, ways its loot counts, zone, gives most, loots, spots, worth a loot, rating; side pane: drops table with chance, amount a loot and worth, Follow its spots, Routes for its best drop
- The For an item side pane uses the same tables: In this route, and one loot of the picked row
- Ctrl-click an item row opens its routes

## Acceptance criteria

- [x] Both lists build from the loot record only; tests cover ranking, kinds, zones and how an item is got
- [x] A row click selects it at once
- [ ] Checked in game on Forever

## Verification

```bash
npm test
```

In-game on Forever: Farming › Routes › Items and Mobs and nodes, change the filters, pick rows, follow a place.

## Dependencies

- E22 F153, F154

## Out of scope

- A map (F161), density (F162, F163)
