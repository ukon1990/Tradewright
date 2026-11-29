# E23 — Milling and Prospecting in the recipe panel

## Summary

On retail, the Recipe view of the profession panel shows, for a Milling or Prospecting recipe, every herb or ore the recipe takes with what one cast gives and the profit. A click on a row puts that item in the game's Reagents slot.

## Context

- For a salvage recipe the Recipe view shows one reagent row: the cheapest input (`MaterialLogic.MakeSalvageSlot`, picked per slot). The other inputs, and what any of them gives, are not shown.
- The numbers exist: `Tradewright:GetSalvageYield` gives an input's yield with chances, `Tradewright:GetSalvageValue` its worth, and the evaluation carries `salvageBasis` and `salvageCasts`.
- The player picks the input in the game's own list, which shows only icons and counts.
- Design: [Tradewright Screens](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5), section "Proposed, not built yet: Milling and Prospecting in the recipe panel".

Decisions taken with the user:

- The count column is the logged-in character's bags, as only those items can go in the slot; other characters' stock is in the row tooltip
- A new epic, not part of E18: E18 gets the value, this is a screen on top of it

## Scope

- F157: rows for a salvage recipe, pure and offline tested
- F158: Recipe view for salvage recipes
- F159: click a row to fill the Reagents slot

## Acceptance criteria

- [ ] F157 to F159 done
- [ ] With Midnight Milling open, the panel lists every herb the recipe takes, sorted by profit, and what one mill of the picked herb gives
- [ ] A click on a herb in the bags puts it in the game's Reagents slot
- [ ] Other recipes and Forever look as before
- [ ] `npm test` passes

## Verification

```bash
npm test
```

In game on retail (full client restart, new files): see each feature.

## Dependencies

- E18: F134 (inputs of a salvage recipe), F136 (counted outcomes), F138 (value of an input)

## Out of scope

- Disenchanting: it is not a recipe with a Reagents slot
- Casting or looping mills and prospects (see the Destroy window)
- Researched yields for retail
- A lowest and highest amount for counted yields: only chance and average are saved
