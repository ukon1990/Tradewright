# E22 — Farming routes from your own loot

## Summary

Plan a farm from your own loot record. Pick an item you want, for example a leather type on your skinner or an ore on your miner, and get a route through the mobs and nodes that give it. Each mob and node is valued by everything it drops that sells, so a mob with good side drops ranks higher. A farm run can also be kept as a route and followed again; in dungeons a run keeps time and loot. Every figure comes from loot the player opened.

## Context

- Research and sources: [WoW gold making market strategies](../../../research/gold-making-market-strategies.md), section "Farming rates are unverified; a player's own log is the only evidence".
- The sightings store (E16, `TradewrightSourcesDB`, pure logic in `Tradewright_SourceLogic.lua`) keeps per NPC and per node its places (at most 12 per map on a 2 % grid) and, apart from that, loot tallies per source and epoch: loots opened and loots that held each item. Only crafting items are tallied, without amounts.
- Farm runs (E09, `Tradewright_Farm.lua`, `Tradewright_FarmLogic.lua`) keep time, coin, vendor sales and items with amounts, but no places and no link to what was looted.
- The game names no node in its loot window; the gathering cast names its target (`UNIT_SPELLCAST_SENT`).
- Only loot windows the player opens are seen. What a group member loots never is, and a kill count from the combat log cannot tell a kill nobody looted from an empty one, so kills are not counted.
- In instances the player's place is not available and unit guids and names can be secret.
- Copper and counts go to SavedVariables as whole numbers, and the file must stay under the game's constant limit (see AGENTS.md).
- Design: [Tradewright Screens](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5), section "Proposed, not built yet: farming routes from your own loot (E22)": [routes for an item](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteItem), [ore route](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteOre), [following a route](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteFollow), [my farms with a route](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteFarms).

Decisions taken with the user:

- Both ways: a route suggested for a wanted item, and a farm run kept as a route
- Storage per NPC or node id: its places, and its drops by item id with their counts; compact, and kept once. Runs and routes point to ids, and readers add up the shipped data, the player's own record and runs instead of copying them
- Only loots the player opened count, never kills
- Pick Pocket loot is a source of its own
- Mining and herb nodes work the same way as mobs, and one route can hold both
- Routes are followed with the waypoint arrow, spot by spot; nothing is drawn on the map

## Scope

- F152: loot statistics for every mob and node
- F153: what a mob or node is worth per loot
- F154: routes for an item, and following them
- F155: a farm run kept as a route, dungeons and time spent
- F156: measured gold an hour on routes

## Acceptance criteria

- [ ] F152 to F156 done
- [ ] No NPC or node name or place is stored twice; runs and routes keep ids
- [ ] A mob's or node's worth counts every drop that sells, and gathering loot only for a character with that profession
- [ ] No gold an hour shows without a saved run behind it
- [ ] Nothing moves the character or acts for the player; the route only sets waypoints
- [ ] The saved file stays loadable after long farming: places per map and spots per run are capped, and tests cover the caps
- [ ] `npm test` passes

## Verification

```bash
npm test
```

In-game on Forever (full client restart, new files): skin and loot a dozen mobs and mine a few nodes in one zone → Farming › Routes for the leather or the ore lists that zone with its mobs and nodes → Follow route sets the arrow on the nearest spot → start a farm, loot along the route, stop and save → My farms shows the run with its spots → the route for the item now shows gold an hour.

## Dependencies

- E16 (sightings store, shipped data, pruning)
- E09 (farm runs, the value rule in `FarmLogic.ItemValue`)
- E06 F40, F42 (usual price, sells a day)

## Out of scope

- Drawing routes on the world map or minimap
- Counting kills, mob numbers or respawn times; node respawn and shared node spawns
- Fishing routes: fishing stays counted per zone
- Routes inside instances
- Drop data, routes or rates from other addons, wikis or websites
- Sharing routes with other players
