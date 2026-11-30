# F172 — Smaller profession recipes

## Summary

Saved recipes keep only what the addon reads. Item details the game gives instantly are no longer copied into every reagent, and a character's specialisation is saved once per profession instead of once per recipe. The retail Professions file shrinks from 78 MB to a fraction of that and loads faster.

## Context

- `TradewrightProfessionsDB.characters[characterKey].professions[skillLine].recipes[recipeID]` holds the whole scan of each recipe. On the author's retail file: 11 characters, 6 992 recipes, 78 MB, 82 055 constants (31 %). The constants are capped by the game's recipe list; the size grows with every character that scans a profession.
- Where the size is, retail: `slots` 37 MB, `schematic` 13 MB, `outputs` 9 MB, `specBreakdown` 7 MB, `info` 7 MB, `crafting` 5 MB.
- Every reagent in `slots` carries an `item` table (type, subtype, class, subclass, icon, equip slot, ids): the same item repeated in every recipe that uses it. `C_Item.GetItemInfoInstant` gives these at once, with no server query.
- `specBreakdown` repeats the character's specialisation nodes and ranks in every recipe of the profession; the ranks are the character's, not the recipe's.
- Only 504 of the 6 992 recipes are on more than one character, so saving recipes once per account would save little; the size is in what each recipe carries.
- 44 places in 21 files read `.recipes` (profession scan, crafts engine, craft evaluation and opportunities, leveling route, queue view, tooltips, …). `Tradewright_Scan.lua` and `Tradewright_ProfessionScan.lua` are over the lint limits and may not grow.
- On Forever (classic profession API) the file is 5 MB; the same rules apply.

## Fields the readers use

Read from the 44 places that read `.recipes` and the helpers they hand recipes to (`RecipeDataInfo`, `RecipeDataSlots`, `GetRecipeSpellID`, `GetRecipeExportID`, `FindStoredRecipe`, `IsReplacedRecipeRank`, `PrepareSalvageRecipe`, `CraftQuality`, `CraftReagentPlan`, `CraftTargetQuality`, `CraftEvaluation`, `CraftCategories`, `MaterialCost`, `LevelingRoute`). Names in brackets are older names some readers still fall back to; no saved file on the author's accounts has them, they cost nothing when absent.

| Table | Fields read | Readers |
| --- | --- | --- |
| recipe | `recipeSpellID`, `skillLineAbilityID` (also the key, as text); [`learned`, `relativeDifficulty`] | every reader through `GetRecipeSpellID` / `GetRecipeExportID`; aggregate, inventory roles |
| `info` [`recipeInfo`] | `name`, `icon`, `categoryID`, `learned`, `relativeDifficulty`, `maxTrivialLevel`, `numSkillUps`, `nextRecipeID`, `sourceType`, `isSalvageRecipe`, `recipeID`, `skillLineAbilityID`; [`recipeCategoryID`, `categoryName`, `recipeCategoryName`, `category`, `recipeSource`] | crafts engine and evaluation, categories, leveling route (also writes `learned`, `relativeDifficulty`, `maxTrivialLevel`), trainer recipes, item detail, export, aggregate, replaced ranks, salvage |
| `schematic` | `maxQuality`, `quantityMax` | output ranks (`schematicMaxQuality`), salvage slot of a recipe saved before salvage slots |
| `outputs` | `itemID` [`outputItemID`], `quantityMin`, `quantityMax`, `recipeType`; `raw` only when "Also save detailed recipe results (for export)" is on | every output lookup, output quantity, enchant check, export |
| `outputs.qualityVariants[]` | `itemID`, `qualityIndex` | output per rank, rank of an item, roles, prices to check |
| `crafting` | `baseSkill`, `bonusSkill`, `baseDifficulty`, `guaranteedCraftingQualityID`, `qualityThresholds`, `requiredReagentSkillDelta`, `concentrationCost` | reachable rank, target rank plan, concentration |
| `slots[]` [`reagentSlots`] | `slotIndex`, `quantityRequired`, `reagentType`, `required`, `optional`, `salvage`, `slotInfo.slotText` [`slotInfo.label`, `slotInfo.name`] | reagent plan, target rank plan, material cost, live selection, salvage pick, export |
| `slots[].reagents[]` | `itemID`, `quality`, `reagentIndex` (equal to its position); `currencyID` kept so a currency reagent still says which | reagent plan, material cost, roles, item detail, prices to check, stash |

Not read anywhere, so no longer saved: every `item` table (reagents, outputs, quality variants), `currency` tables, `outputs.raw` unless asked for, `info.hyperlink` and the other `info` flags, the rest of `schematic` (it repeats `slots`), `crafting.base`, `crafting.bonusStats`, `crafting.maxQualityRequiredReagents`, `crafting.withMaxQualityRequiredReagents`, `crafting.specSkillFromCatalog` / `bonusSkillFromCatalog`, `slots[].dataSlotIndex`, `hiddenInCraftingForm`, `slotInfo.mcrSlotID` / `requiredSkillRank`, `reagents[].quantity`, `links` (always empty) and `specBreakdown`. Crafting-order views read the game's own schematic, not saved recipes.

Readers get a profession's recipes through `GetProfessionRecipes`. Still at `recipes` directly, with the paths above unchanged: the profession scan and live update, which write them; `ReagentStashLogic.ProfessionReagents`, a pure function handed a character's saved professions; and the two AuctionData readers (`GetRecipeMaterialSet`, `GetAuctionDisplayProfessionQualityRank`).

`specBreakdown` had no reader in the addon. The profession keeps the specialisation trees and `specNodeRanksByTier` once; which nodes apply to a recipe is in the shipped spec catalog (`recipeMapping` by crafting spell), so `GetRecipeSpecBreakdown` works a recipe's totals out from those when asked, and a new scan of the specialisation changes them for every recipe of the profession.

## Scope

- First slice: list which recipe fields the readers use, from the 44 places; write the list in this file before changing code.
- Reagents keep the item id, quantity and slot facts; item details are read from the game when needed, through one helper.
- Specialisation nodes and ranks saved once per character and profession; each recipe keeps which nodes apply to it, and the totals are worked out from the ranks when read.
- Fields no reader uses are no longer saved.
- The scan writes the new shape; readers read recipes through one accessor.
- Migration step for `TradewrightProfessionsDB` (F165): rewrite every saved recipe to the new shape; check per character and recipe that the accessor gives the same values the readers used before.
- `storage:report --migrate` (F166) compares recipes per character before and after.

## Acceptance criteria

- [x] For every character and recipe, the fields the readers use have the same values after the step (step test and `--migrate` on the author's files: 6 992 retail and 908 Forever recipes, no difference)
- [ ] Crafts tab, craft profit, leveling route, queue and tooltips show the same as before for every character (not checked in game)
- [x] Changing specialisation and scanning again updates every recipe of that profession (test)
- [x] The retail Professions file is at most a third of its old size after the step (78.2 MB → 24.7 MB, 32 %; Forever 4.7 MB → 1.2 MB)
- [x] Tests cover the step and the accessor (`tests/test_recipe_format.lua`)

## Done differently

- Which specialisation nodes apply to a recipe is not saved per recipe: the shipped catalog (`recipeMapping` by crafting spell) already says so. `GetRecipeSpecBreakdown` works a recipe's totals out from the profession's saved ranks when asked; on the author's retail file it gives the same totals as the old saved breakdown for all 478 recipes that had one. Nothing in the addon read the saved breakdown, so raw exports no longer carry it.
- Kept although no reader uses them: `outputs.raw` (only saved when the export setting asks for it), `currencyID` (a currency reagent still says which), `reagentIndex` and `qualityIndex`.
- The specialisation trees are now most of what is left (about 10 MB on retail, with `specializationTree` a second copy of the primary tier); they appear in the talents export and are left as they are.

## Verification

```bash
npm test
npm run storage:report -- --migrate "<WoW folder>/WTF/Account/<account>/SavedVariables"
```

In-game on retail with several crafters: note a craft's profit and quality on two characters → log in after the update → the same → spend a specialisation point and scan → the craft's stats change on that character only.

## Dependencies

- F165, F166

## Out of scope

- Changing what the scan collects from the game
- Crafting orders data
