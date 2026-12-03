# F182 — Richer NPC records

## Summary

Sightings keep more about each NPC and monster: level range, health per level, classification, title, creature type and family, race, skinnable and reaction to each faction; the instance difficulty (dungeon, raid, scenario, keystone level, delve tier) it was met in; and the game build the data comes from. Stored compactly, read with little work, and NPCs already on file are backfilled when met again.

## Context

- `TradewrightSourcesDB.npcs[key]` holds only `{ name, faction, places }`; `faction` is the player's, not the NPC's.
- NPCs are only met at vendor/trainer windows and at loot today (`Tradewright_Sources.lua`, `Tradewright_LootSightings.lua`).
- The companion website needs the game build to tell which patch a record comes from.
- No combat log (it blocks Tradewright with a popup on Forever).

## Scope

- **Sources**: `UnitReaction`, `UnitLevel`, `UnitClassification`, `UnitCreatureType` / `UnitCreatureFamily` (mapped to the game's ids where `C_CreatureInfo` has them), `UnitRace`, `UnitHealthMax`, tooltip line 2 for the title and the `UNIT_SKINNABLE_*` lines, `GetInstanceInfo` difficulty, `C_ChallengeMode` keystone level, delve tier when available, `GetBuildInfo`. Every call capability-checked.
- **When**: vendor/trainer windows, loot, and mouseover/target of non-player creatures.
- **Backfill, only what changed**: on meeting an NPC, a quick check against its record lists what is missing or out of range; only that is read and written. A fixed fact (title, type, family, race, classification, skinnable, reaction for the player's faction) is read when absent or when the record's build is older than the current one. Level and health ranges are written only when a reading falls outside them. Places keep the grid dedupe. Loot is counted as now. Old records fill up as their NPCs are met again; no migration rewrites them.
- **Difficulty**: inside an instance, loot tallies are split by difficulty (`n<npcID>@<difficultyID>`, keystone `@8:<level>`, delve `@208:<tier>`); open world keys stay unchanged; readers group or strip the suffix.
- **Build**: `store.builds` lists `{ build, version }`; records hold the list index of their latest sighting; the export carries it.
- **Saved size**: facts repeat over many NPCs (every wolf, every weapon merchant), so each different set of facts (type, family, skin, classification, reaction, title, race, build) is saved once in `store.profiles` and an NPC keeps its index. Inside a profile: small number codes instead of words, reaction as `alliance * 10 + horde`, texts once in `store.texts`. Per NPC: a single `level` when min equals max, `hp` when it has one level and one health, else health `{ [level] = max }` with `{ min, max }` only when they differ.
- **Runtime memory**: the met-this-session set is a plain table cleared on zone change; one scratch table reused per unit read; the text-to-index map built on first use; the tooltip read only when the title is missing; an NPC with nothing missing costs one table lookup and no write.

## Status

Checked in game on Forever (build 71139): levels, health, titles and profiles are saved. Not yet seen: the difficulty split (no instance loot yet) and chest names. Pure rules in `Tradewright_NpcInfoLogic.lua`, reading in `Tradewright_NpcDetails.lua`. Unverified on Forever:

- `UnitCreatureType` / `UnitCreatureFamily` give ids on Forever (checked in game)
- `UnitHealthMax` is a secret value on Forever (checked in game), so no health is kept there; the read stays for clients where it is not secret
- `C_ChallengeMode.GetActiveKeystoneInfo`; no delve tier is read yet (no known call)
- That tooltip line 2 holds the title and the level line contains the game's `LEVEL` text

## Acceptance criteria

- [ ] A second identical sighting writes nothing (tested)
- [ ] An NPC on file without the new fields gets them filled when met again, and only those (tested)
- [ ] Saved data from before still loads (tested with a pre-change table)
- [ ] NPC record growth measured with `npm run storage:report` (estimate: about 50 bytes for a fully read mob: `level`, `hp`, `profile`; profiles are shared)
- [ ] Lint adds no debt; no combat log; a client lacking a call records the rest without error

## Verification

```bash
npm test
npm run storage:report -- --project 30
```

In game: `/tw npc` with a target prints what is known. Mouse over a beast, a humanoid vendor, an elite, a mob in a heroic dungeon; `/dump TradewrightSourcesDB.npcs[<id>]`.

## Dependencies

F129 sightings store, F130 collect sightings, F132 shipped source data (sealed data carries the new fields).

## Out of scope

Reputation and XP per kill; respawn timing.
