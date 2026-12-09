# Profession steps: what leveling needs besides crafting

Collected 2026-12-07 for the leveling guide. Nothing here has been checked in game yet.

## Sources

| Source | Used for | Limits |
| --- | --- | --- |
| wow-professions.com (`/forever/`, 706 pages) | Forever ranks, trainers, vendors, coordinates | Facts only. `robots.txt` allows reading and no reuse terms were found, but the pages are copyrighted and carry a crawler trap. Read once, slowly; ask the owner before collecting again |
| wow-professions.com, method.gg | Retail | Coordinates missing for most expansions |
| wago.tools | Which spell a recipe item teaches | Game data |
| Warcraft Wiki, WoWDB | Not used for shipped data | Both bar AI crawlers; WoWDB blocks them outright |

## Forever

Shipped in `Tradewright_ProfessionStepData.lua`; every fact is single-source.

| Profession | At 75 | At 150 | At 225 |
| --- | --- | --- | --- |
| Cooking | trainer (skill 50) | Expert Cookbook, 1g (skill 125): Wulan, Desolace (Horde); Shandrina, Ashenvale (Alliance) | Clamlette Surprise (6610), Dirge Quikcleave, Tanaris: level 35, skill 225 |
| Fishing | trainer (50, level 10) | The Bass and You, 1g (125, level 20): Old Man Heming, Booty Bay | Nat Pagle, Angler Extreme (6607), Dustwallow Marsh: level 35, skill 225 |
| First Aid | trainer (50) | Under Wraps, 1g (125): Balai Lok'Wein (Horde), Deneb Walker (Alliance) | Triage: 6622 Horde, 6624 Alliance: level 35, skill 225 |
| Crafting | trainer (50, level 10) | trainer (125, level 20) | trainer (200, level 35); Enchanting only from Annora in Uldaman |
| Gathering | trainer (50) | trainer (125) | trainer (200) |

Open:

- The three quests at 225: the site says it could not test them on Forever and assumes they match Classic.
- To Gadgetzan You Go! (6611, from Zamja) leads to Dirge Quikcleave. The guide treats it as optional.
- Recipes that need reputation or a currency (Merchant's Favor) are left out: the guide could not tell who may buy them.
- Annora's position in Uldaman.
- 20 vendor pages say the vendor was not checked on Forever yet.
- Specializations (Blacksmithing 200, Engineering 200, Leatherworking 225) are optional and not shipped.
- The guide shows steps only where there is a crafting route, so Fishing, Herbalism and Skinning steps are shipped but not shown.

## Retail

Shipped in `Tradewright_ProfessionStepDataRetail.lua`: the trainer of an expansion not learned yet.

| Expansion | Shipped | Found, not shipped |
| --- | --- | --- |
| Midnight | 13 trainers | 53 recipe-vendor entries, sold for Moxie and Marl rather than gold. Two trainers share one coordinate (Melaris, Zantasia) |
| The War Within | 13 trainers, 12 of them read off map images | Optional Cooking chain starting with Economical Request (82216) |
| Shadowlands | 7 trainers | Engineering and Inscription: the source gives both the same spot |
| Dragonflight | none | Trainer names; Spark of Ingenuity chain (71232, 72773, 70180) for the last levels of seven crafts |
| Legion | none | First quest per craft: Alchemy 39325, Blacksmithing 38499, Enchanting 39874, Engineering 40545, Inscription 39847, Jewelcrafting 40523, Leatherworking 39958, Tailoring 38944 |
| Battle for Azeroth, Draenor | none | Alchemy only |
| Pandaria | none | Cooking: 31281, 31302, then one of six Ways |
| Cataclysm and earlier | none | Not researched |
