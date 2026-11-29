# F161 — Map of the picked place

## Summary

The Routes side pane shows a small map of where the picked mob or node was looted, drawn from the game's minimap tiles of that zone, in any zone. Its spots show in gold, the other places that gave the picked item in grey, and the player as an arrow on that map. Hover a spot for its coordinates; click it to set the waypoint.

## Context

- Places are kept per mob or node on a 2 % grid, at most 12 per map (`SourceLogic.AddPlace`); `C_Map.GetWorldPosFromMapPos` turns a map position into a continent position.
- The game's own Minimap frame cannot be reused: there is one, and it always shows the player's surroundings.
- No API lists the minimap tiles of a zone. A tile is a texture the client can show by file id; the ids per continent and tile ship with the addon.
- Spike result: wago.tools has Forever builds (product `wowf`). Its Map table names each continent's WDT file, and a WDT's MAID chunk lists the minimap texture file id of every tile (Eastern Kingdoms 736 tiles, Kalimdor 988). `npm run minimap:build` writes them to `Tradewright_MinimapTileData.lua`. Retail tiles are other files, so retail shows a note instead of a map.
- Design: [items with a map](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteMapItems), [mobs and nodes with a map](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteMapSources).

## Scope

- Spike first: find the minimap tile file ids of a Forever continent and show one tile in game; if no source fits, use the zone's world map art (`C_Map.GetMapArtLayerTextures`) and say so in the issue
- Build script that writes the tile ids for the continents the pack supports into a data file; rerun after a patch
- Pure logic: from places on a map, the tiles to draw and where each spot sits on them
- Map in the Items side pane (the picked place of Where it drops) and the Mobs and nodes side pane, 1 of n zones when a place spans several, zoom in and out, hover and click on a spot
- The side pane widens to fit the map

## Acceptance criteria

- [ ] Picking a mob shows its spots on a map of its zone, also when the player is in another zone
- [ ] A spot click sets the waypoint there; hover shows its coordinates
- [ ] A zone without tile data shows its world map art or a plain note, never an error
- [ ] Tests cover tile and spot placement

## Verification

```bash
npm test
```

In-game on Forever: Farming › Routes › Mobs and nodes › pick a mob in another zone → its spots on a map of that zone → click a spot → waypoint set.

## Dependencies

- F160

## Out of scope

- Drawing on the world map or the game's minimap
- Maps inside dungeons (no positions there)
