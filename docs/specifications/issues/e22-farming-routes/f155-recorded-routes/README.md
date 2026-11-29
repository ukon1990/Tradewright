# F155 — A farm run kept as a route

## Summary

While a farm runs, each loot also notes where it happened and what it came from, so a saved farm becomes a route that can be followed again. In dungeons a run keeps time and loot without spots. My farms shows the time spent farming.

## Context

- A run is `{ name, zone, startedAt, endedAt, pausedSeconds, pausedAt, coin, vendorSold, items }` in `ledger.farm` (`Tradewright_Farm.lua`); saved farms group runs by name.
- Names and places of mobs and nodes live in the sightings store; a run should point to them by source key, not copy them.
- In instances the player's place is nil and guids may be secret.
- Design: [my farms with a route](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteFarms), [dungeon run in the farm window](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteFollow).

## Scope

- A run keeps its spots in the order first reached, on the 2 % grid, repeats merged, capped per run, each with the source keys looted there
- A run keeps loots per source key, so My farms can show mobs and nodes an hour
- In an instance: the instance name, sources by id where the game shows them, no spots
- My farms: a Route column (spots, Instance, or None for runs from before), time farming over 7 and 30 days, usual length of a run
- A saved farm's side pane lists the sources it passed, named from the sightings store, and Start and follow route, which uses F154's following
- A farm's route is the spots of its runs together, still capped

## Acceptance criteria

- [ ] A saved outdoor run has its spots and sources; a farm from before this change still loads and reads "None"
- [ ] A dungeon run saves time, loot and the instance, and no spots
- [ ] No NPC or node name is saved in a run
- [ ] Spots per run stay under the cap however long the run; a test covers it
- [ ] Start and follow route sets the arrow on the farm's nearest spot

## Verification

```bash
npm test
```

In-game on Forever: start a farm, loot along a path, stop and save → My farms shows its spots and sources → Start and follow route → the arrow points at the nearest spot. Run a dungeon as a farm → saved with time and loot, Route reads Instance.

## Dependencies

- E09 F70, F71; F152 (source keys); F154 (following)

## Out of scope

- Splitting a dungeon run by boss or pull
- Editing a recorded route by hand
