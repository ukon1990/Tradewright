# F164 — Places of mobs seen, not only looted

## Summary

Outside instances the addon notes where the player stands when a mob's nameplate first shows up, as places of that mob kept apart from where it was looted. Each mob also gets the most different ones seen within ten minutes. The map draws places seen as hollow rings and places looted as filled dots, and Mobs and nodes lists mobs seen but never looted.

## Context

- Addons cannot read a mob's position. A nameplate shows within the player's nameplate range (about 40 yards by default), so the player's position puts the mob within that range.
- Looted places live on `npcs[npcID].places` in the sightings store (2 % grid, at most 12 per map), saved and shipped.
- F162 keeps the most of a mob seen at once from the same nameplate events (`Tradewright_MobDensity.lua`, `Tradewright_DensityLogic.lua`).
- Each spawn has its own guid; a respawn gets a new one.
- Design: [Tradewright Screens](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5), section "Proposed, not built yet: a minimap of the picked place in the Routes side pane".

## Scope

- Seen places: the player's position when a new spawn's nameplate first shows, on the 2 % grid, at most 12 per map, in `npcs[npcID].seenPlaces`; outside instances only; mobs the player can attack, not players or their pets; one place per spawn
- Different seen: per mob and map, the most different spawns met within ten minutes (`npcs[npcID].seenInWindow = { [mapID] = count }`), kept like Seen at once (the larger count wins)
- Shipping merges seen places like looted places and keeps the larger count; pruning drops seen places the shipped data has and seen places that are also looted places
- Pure logic with tests: recording places, counting within the window, shipping and pruning
- Map: looted places as filled circles, places seen only as hollow rings; the spot tooltip says "seen here" or "looted here"
- Mobs and nodes: mobs seen but never looted are listed as "Seen only" with no worth or rating; Density reads "23 seen · 6 at once"; Spots counts both kinds; Counts for me does not hide seen-only mobs (it is about loot the character cannot take, and they have none yet)
- Help: seen places are where the player was when the mob came into view, so they can be off by up to the nameplate range

## Acceptance criteria

- [ ] Riding past a camp without killing anything gives that mob seen places and a different-seen count, shown on the map as hollow rings
- [ ] Looting one there shows that place as a filled dot; the loot record holds only what was looted
- [ ] Respawns within ten minutes count as different spawns; the count never goes down
- [ ] Nothing is recorded inside instances, from secret guids, or with nameplates off
- [ ] Shipping and pruning keep the larger count and merge places; tests cover it

## Verification

```bash
npm test
```

In-game on Forever (nameplates on): ride through a zone without fighting → Farming › Routes › Mobs and nodes → the mobs passed are listed as Seen only, with rings on the map and a seen count.

## Dependencies

- F161, F162

## Out of scope

- A mob's true position, patrol paths, respawn times
- Anything inside instances
