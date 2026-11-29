# F162 — Density outdoors

## Summary

While the player plays, the addon keeps the most of each mob seen at once, per mob and zone, from the nameplates on screen. Mobs and nodes gets a Density column ("6 at once") and the side pane the same fact.

## Context

- Nameplates show every mob near the player, whoever pulls it, so density does not depend on looting (`NAME_PLATE_UNIT_ADDED`, `NAME_PLATE_UNIT_REMOVED`, `UnitGUID`).
- Facts about an NPC live on `npcs[npcID]` in the sightings store and ship as facts: the shipped value is the larger one (`SourceShipping.lua`).
- In Midnight instances guids are secret; outdoors they are not.
- Design: [mobs and nodes with density](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteMapSources).

## Scope

- Count the nameplates of each NPC id on screen as they come and go; keep the most per NPC id and map in the sightings store (`npcs[npcID].seenAtOnce = { [mapID] = count }`)
- Shipping keeps the larger count; pruning drops an own count the shipped data meets
- Density column in Mobs and nodes, fact in its side pane; blank for nodes and for mobs never seen with nameplates on
- Help text: density is how many were seen together, not a spawn count

## Acceptance criteria

- [ ] Walking past a camp of six raises its Density to 6, and it never goes down
- [ ] Shipping and pruning keep the larger count; tests cover it
- [ ] Nothing is counted with secret guids or with nameplates turned off

## Verification

```bash
npm test
```

In-game on Forever (nameplates on): walk past a camp → Farming › Routes › Mobs and nodes → Density shows the most seen together.

## Dependencies

- F160

## Out of scope

- Spawn counts, respawn times
- Density inside dungeons (F163)
