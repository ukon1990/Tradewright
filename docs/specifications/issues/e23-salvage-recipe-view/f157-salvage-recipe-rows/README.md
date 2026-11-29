# F157 — Rows for a salvage recipe

## Summary

A pure helper builds the two lists the Recipe view shows for a Milling or Prospecting recipe: the inputs the recipe takes, and what one cast of one input gives.

## Context

- A salvage recipe's reagent slot holds every accepted item and how many one cast takes (`MaterialLogic.MakeSalvageSlot`).
- `SalvageLogic.Yield` returns `{ casts, basis, inputsPerCast, perInput, chances }`; `chances` holds a chance and an average count per material, and is missing for researched prospecting and milling rows, which hold plain averages.
- `SalvageLogic.Value` values a yield per destroyed input; one cast destroys several.
- Yield keys are per item id, so each rank of a herb or ore is its own row.

## Scope

- New pure file `src/Tradewright/src/util/Tradewright_SalvageRecipeLogic.lua`, listed in all four TOCs of `Tradewright`
- Input rows: per accepted item `{ itemID, inBags, perCast, cost, worth, profit, basis, casts, canPlace }`
  - `cost` = `perCast` at the item's auction price; `worth` = the value of `perCast` items; `profit` = `worth - cost`
  - `canPlace` = at least `perCast` in the bags
  - Without a yield or a price the figure is nil and the view shows a dash
- Sorted by profit, highest first; rows without a profit last, by name
- Result rows for one input: per material `{ itemID, chance, each, worth }`, sorted by worth; `chance` and `each` nil when the yield has no chances, `each` then the average per cast
- Prices, yields and bag counts are passed in as functions, so the file calls no game API

## Status

Implemented; offline tests and lint pass (`test_salvage_recipe_logic.lua`).

Differs from the scope:

- A row's `worth` is the sum of its results' rounded worths, so the two tables always agree
- `PickedRow` (the row of the picked item, else the first) lives here too

## Acceptance criteria

- [ ] Offline tests: profit maths for a cast of several items, sort order, an input without a yield, an input without a price, fewer than one cast in the bags, a yield without chances
- [ ] Result worths of an input add up to its `worth`
- [ ] Copper figures are whole numbers
- [ ] `npm test` passes

## Verification

```bash
npm test
```

## Dependencies

- F135 (yield maths), F138 (value of an input)

## Out of scope

- Anything on screen (F158)
