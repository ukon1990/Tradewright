# F158 — Recipe view for salvage recipes

## Summary

For a Milling or Prospecting recipe the Recipe view swaps its "Reagents per craft" table for two short tables: the herbs or ores the recipe takes, and what one cast of the picked one gives. Tiles, header and queue follow the picked row.

## Context

- `renderProfessionRecipe` (`Tradewright_ProfessionCraftPanel.lua`, 589 lines) fills the view from one evaluation; `createRecipeMaterials` builds the reagent table.
- The evaluation of a salvage recipe is priced with the cheapest input (`evaluation.plan[1]`); `resolveSalvageSale` (`Tradewright_CraftEvaluation.lua`) takes its value as the sale.
- A queue line keeps its input as `row.salvageInput`; `craftSalvageRecipe` crafts with it.
- Design: boards "Recipe, Milling" and "Recipe, Prospecting" on [Tradewright Screens](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5).

## Scope

- New file `src/Tradewright_UI/src/ui/Tradewright_SalvageRecipeView.lua` (all four TOCs of `Tradewright_UI`), so the panel file does not grow past the limit
- Inputs table: Herb or Ore with its rank, Bags, Gives, Profit; five rows showing, scrolls; footer with the hint and the row count
- Results table: Material, Chance, Each, Worth; three rows showing, scrolls; heading names the picked input ("One mill of Sanguithorn gives")
- Picked row: starts as the item in the game's slot when one is set, else the evaluation's input; a click on any row picks it. The picked row's name is gold
- Tiles show the picked row: cost of one cast, what one cast gives, profit a cast. The header line names the input and how many a cast takes
- Badge: "Counted · N mills" or "Counted · N prospects" for own outcomes, "Researched" otherwise, nothing without a yield
- Rows with fewer than one cast in the bags are grey; the row tooltip gives the bag count, what a cast takes, and the stock on other characters
- "Add to queue" queues the picked input, not the cheapest; the note beside it reads the casts and how many items they use of those in the bags
- The picked input is forgotten when another recipe is selected
- Every text as `L["..."]`; the action's name comes from `SalvageLogic.ACTION_BY_PROFESSION`, not from the recipe's English name

## Status

Implemented; offline tests and lint pass.

Checked in game on retail, 2026-11-29: mills queued of a herb that was not the cheapest milled that herb from the Queue view. Still to check: a herb never milled, another recipe, Forever.

- The pick lives in `Tradewright:SetPickedSalvageInput` / `GetPickedSalvageInput` (`Tradewright_OpenProfessionRecipe.lua`) and reaches the evaluation and the queue as a reagent plan override
- Nothing picked: the most profitable item is picked, or the cheapest while no profit is known
- The action comes from `Tradewright:GetSalvageRecipeAction` (the recipe's parent skill line)

Differs from the scope:

- The first column is labelled "Item", not "Herb" or "Ore"; the heading above the table names them
- The inputs table takes the room left over instead of exactly five rows; the results table shows three
- The facts list (Return, reagents you own, still to buy) is hidden for these recipes to make room
- The queue note reads "Uses 500 of 504 in your bags", or in orange what is missing

## Acceptance criteria

- [ ] Midnight Milling lists every herb `GetSalvagableItemIDs` returns, each rank as its own row
- [ ] Picking a row changes the tiles, the header line, the badge and the results table
- [ ] A herb never milled shows dashes for Gives and Profit and an empty results table with one line saying why
- [x] A queued line crafts with the picked herb
- [ ] A recipe that is not a salvage recipe, and every recipe on Forever, shows the view as before
- [ ] `npm test` passes; no file over 700 lines

## Verification

```bash
npm test
```

In game on retail (full client restart): open Milling and Prospecting, pick rows, queue one, compare the numbers with the item tooltips' "Milling value".

## Dependencies

- F157

## Out of scope

- Filling the game's slot (F159)
- Filters or search in the inputs table
