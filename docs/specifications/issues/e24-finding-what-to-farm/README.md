# E24 — Finding what to farm

## Summary

The Routes view helps a player who does not know what to farm yet: browse every item and every mob or node looted, see where a picked mob or node was looted on a small map, and judge places by how many mobs are met there, outdoors and per dungeon run. Everything comes from what the player and the client saw; nothing is guessed.

## Context

- E22 built routes for one item from the loot record (`SourceLogic.Tallies`, `RouteLogic`), the Routes view and farm runs kept as routes.
- Only loots the player opened count. What a group member loots is not seen, and is not guessed from chat or the combat log.
- Design: [Tradewright Screens](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5), sections "Proposed, not built yet: browsing your loot record when you don't know what to farm" and "Proposed, not built yet: a minimap of the picked place in the Routes side pane".

Decisions taken with the user:

- Browsing has two modes beside For an item: Items, and Mobs and nodes; side pane data sits in tables, drops carry their chance
- The map uses minimap tiles, not world map art, and shows the picked place in any zone
- Density: the most of a mob seen at once outdoors; seen and looted a run in dungeons
- No sharing or guessing of group members' loot

## Scope

- F160: browse items, mobs and nodes (built)
- F161: map of the picked place in the side pane
- F162: density outdoors
- F163: dungeon runs
- F164: places of mobs seen, not only looted

## Acceptance criteria

- [ ] F160 to F164 done
- [ ] A player with a loot record can find a mob worth farming without typing an item name, see where it is, and how many are met there
- [ ] Nothing in E24 counts a loot the player did not open

## Verification

```bash
npm test
```

In-game on Forever: Farming › Routes › Items and Mobs and nodes list what you looted; picking a row shows its spots on the map; after walking past a camp, Density shows the most seen at once; after a dungeon run, the dungeon is in the zone filter with Seen a run.

## Dependencies

- E22 (F152 to F156)

## Out of scope

- Loot of group members, shared or guessed
- True spawn counts and respawn times: the game gives neither
- Positions inside dungeons
