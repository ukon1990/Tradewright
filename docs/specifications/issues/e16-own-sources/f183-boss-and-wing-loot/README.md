# F183 — Boss loot and dungeon wings in the sightings

## Summary

Loot from a dungeon boss is marked as boss loot with the game's encounter id, and NPCs looted inside a dungeon get the wing (sub-zone) they were in. The sightings then tell a database of creatures and drops which mob is a boss and where in the dungeon it stands.

## Context

- The player uses `TradewrightSourcesDB` as a source for a database of creatures and drops; the wow-auction-engine project is the reference for what that database expects.
- Inside instances the unit's GUID and name are secret. Loot is still recorded by npc id (from the loot slot sources), and names are now looked up by id and saved (`GetCreatureName`, `NameUnnamedNpcs` in `Tradewright_Sources.lua`).
- Places are `{ mapID, x, y }`. Wings that are separate instances (Scarlet Monastery) already differ by map id; wings inside one instance share a map id and are told apart only by coordinates.
- `Tradewright_NpcDetails.lua` reads `UnitClassification` into `class` (`NpcInfoLogic.CLASS_CODES`), but skips units with a secret GUID, so dungeon mobs mostly have no class. Dungeon bosses show as plain "elite" anyway, so class does not tell a boss from trash.
- Loot keys carry a difficulty (`SourceLogic.SourceKey`).

## Open questions (check in game first)

- Does Forever fire `ENCOUNTER_START` / `ENCOUNTER_END` in five-player dungeons, and are their arguments (encounter id, name, difficulty, success) secret?
- Are `boss1`–`boss5` units present during the fight, and is their GUID secret?
- Does `GetSubZoneText()` give a wing name inside dungeons (e.g. Razorfen Downs, Scarlet Monastery), or is it empty?

## Scope

- Encounter events: remember the last `ENCOUNTER_END` with success (encounter id, name, time). A kill loot opened within a short window after it, from an npc that was a `bossN` unit in that fight when GUIDs are readable, is marked as boss loot.
- Saved: `npcs[npcID].encounter = encounterID` (the boss) and, per encounter, its name in a small `encounters` table. New optional fields; older stores read as "not known", so no migration step unless a shape changes.
- Wing: save the sub-zone text with dungeon places as an index into `store.texts` (the game's own string, never compared to English text). Only when it is not empty.
- Export / shipping (`SourceShipping`, `build-source-data`) carry `encounter` and the wing.
- Pure rules in `SourceLogic` (tested): which loot counts as the boss's (time window, npc match), how wings are stored and merged.
- No `COMBAT_LOG_EVENT_UNFILTERED`: registering it blocks the addon on Forever.

## Acceptance criteria

- [ ] In game: the open questions answered, written under "Findings" here
- [ ] Killing a dungeon boss and looting it saves the boss's npc with its encounter id
- [ ] Trash looted right after a boss is not marked as the boss (test)
- [x] An NPC looted in a dungeon with a sub-zone keeps that sub-zone with its place (checked in Blackfathom Deeps on Forever)
- [x] `npm run storage:report` shows the new fields do not grow the saved file much (one number per boss, one text per looted dungeon NPC)

## Done differently

- Wings are committed on their own. Boss marking is not: in Blackfathom Deeps on Forever no boss was marked and `encounters` stayed empty, though six bosses were killed and looted. Next: find out whether `ENCOUNTER_START`/`ENCOUNTER_END` fire in Forever dungeons and whether `boss1`'s guid is readable.
- Bosses (planned) are the creatures shown as `boss1`–`boss5` during a won encounter (`ENCOUNTER_START`, `INSTANCE_ENCOUNTER_ENGAGE_UNIT`, `ENCOUNTER_END` with success), not loot opened in a time window after it. Trash can then never be taken for the boss, and the boss is marked even when nobody loots it.
- The wing and the encounter name are kept as plain text (`npcs[id].wing`), not as indexes into `store.texts`: a repeated string is one constant in the saved file anyway, and shipping needs no re-indexing.
- No migration step: `wing` is an optional field.
- A boss whose guid is secret (retail instances) is not marked.

## Findings

(fill in after the in-game check)

## Verification

```bash
npm test
npm run storage:report
```
