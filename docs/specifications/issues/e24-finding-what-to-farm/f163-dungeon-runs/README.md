# F163 — Dungeon runs

## Summary

A dungeon run is counted from entering a dungeon until leaving it. Per dungeon and mob the addon keeps the runs, the different mobs met and the mobs looted. Dungeons appear in the zone filter of Mobs and nodes with Seen a run, Looted a run and A run (worth a loot × looted a run); drops show about how many a run.

## Context

- Every creature has its own guid, so a run can count different mobs met from nameplates, target and mouseover, whoever pulls them. The combat log is not read: registering for it is reserved for the Blizzard UI and blocks the addon with a popup.
- On retail, guids are secret inside instances: Seen a run is Forever only; Looted a run works on both, from the loot record.
- Farm runs already keep time and loot in dungeons (F155); this counts per mob.
- Every copy of a dungeon has the same instance id; a reset copy is told apart by the zone part of its creatures' guids, so a reset run is a new run even when entered again at once.
- Design: [in a dungeon](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-RouteDensityDungeon).

## Scope

- A run starts on entering a party or raid dungeon; leaving and coming back to the same dungeon within a few minutes continues it
- Per dungeon and NPC id, kept per epoch like loot counts so they ship once: runs, mobs seen, mobs looted (seen: nameplates, target, mouseover)
- Pure logic for the run figures; tests
- Zone filter lists the dungeons run; Mobs and nodes in a dungeon: Density "14 a run", A run column, side pane run facts (seen, looted, worth a run, usual length from saved farms) and drops a run
- A dungeon has no map; the side pane says so

## Acceptance criteria

- [ ] Two runs of a dungeon give runs 2 and the mobs met in both
- [ ] Re-entering after a wipe within the limit continues the run
- [ ] On retail nothing is counted from secret guids, and Looted a run still shows
- [ ] Shipping adds runs once; tests cover it

## Verification

```bash
npm test
```

In-game on Forever: run a dungeon twice → Farming › Routes › Mobs and nodes › Zone: that dungeon → Seen a run and A run per mob.

## Dependencies

- F162 (counting mobs seen), E22 F155

## Out of scope

- Splitting a run by boss or pull
- Group members' loot
