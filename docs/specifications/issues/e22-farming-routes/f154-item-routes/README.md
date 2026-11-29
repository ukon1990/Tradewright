# F154 — Routes for an item

## Summary

A Routes view in the Farming tab: pick an item and get one route per zone through the mobs and nodes it was looted from, ranked by what they give. Follow route steps the waypoint arrow through the route's spots, nearest first.

## Context

- The Farming tab has two views, My farms and What to farm (`Tradewright_FarmingTab.lua`, `Tradewright_FarmTargets.lua`).
- Waypoints exist already: `NearestPlace`, `SetWaypointTo` (game arrow, TomTom when the arrow is missing), used by `ShowDropWaypoint`.
- Places are kept per source on a 2 % grid, at most 12 per map (F129).
- Design: [routes for an item](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteItem), [ore route](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteOre), [following a route](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteFollow).

## Scope

- Third view "Routes": item field, the professions that count for this character, a ? tooltip on how routes are ranked
- One row per zone: its mobs and nodes, the wanted item per mob or node, worth per mob or node (F153), spots, loots seen, rating
- Side pane: what one mob or node is worth, split by drop; the sources in the route with their spots; Follow route and Start farm and follow
- "Mobs on the way": a gathering route also counts mobs the character looted in the same zone, and the other way round
- Open from an item: Ctrl-click in an item tooltip, and from a What to farm row
- Pure logic orders a route's spots nearest first from the player's place
- Following: the farm window shows "Spot n of m", the next source and its spot, Skip spot and Stop route; a spot counts as reached when the player loots there or comes close, then the arrow moves on and chat says so
- Empty state when the item was never looted, saying why

## Acceptance criteria

- [ ] An item looted in two zones gives two routes, ranked by worth and rating
- [ ] A miner who skins sees veins and mobs of a zone in one route with Mobs on the way on
- [ ] Follow route sets the arrow on the nearest spot and moves to the next one after looting there
- [ ] Nothing is drawn on the map; no automation beyond waypoints
- [ ] Texts in `L["..."]`; tests cover the spot order

## Verification

```bash
npm test
```

In-game on Forever: Farming › Routes › type a looted leather or ore → routes per zone → Follow route → the arrow points at the nearest spot → loot there → the arrow moves on.

## Dependencies

- F152, F153

## Out of scope

- Routes inside instances
- Drawing the route on the world map or minimap
