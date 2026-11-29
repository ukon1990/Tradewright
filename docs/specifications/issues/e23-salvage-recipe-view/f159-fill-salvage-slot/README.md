# F159 — Click a row to fill the Reagents slot

## Summary

A click on a herb or ore row puts that item in the profession window's Reagents slot, and picking in the game's own list moves the picked row in the panel.

## Context

- The game's recipe form (`ProfessionsFrame.CraftingPage.SchematicForm`) keeps the item to destroy in its transaction and shows it in its salvage slot. Its own list sets both and announces the change.
- Not yet confirmed: that an addon may set them from a click without the Mill or Prospect button failing afterwards. `C_TradeSkillUI.CraftSalvage` is already called from the Craft button's click (F134, not checked in game either).
- `largestBagStack` (`Tradewright_ProfessionCraftAction.lua`) finds the bag stack a salvage craft uses.

## Scope

- First task, in game: set the slot from a row click, then press the game's Mill button and Mill All; note whether the game blocks it or reports the addon
- When it works: a click on a row that can be placed sets the slot to the largest bag stack of that item, through the form's own methods, guarded so a missing method leaves the click as a pick only
- The panel follows the game: when the slot changes by the game's own list, the picked row changes with it
- When it does not work: the click stays a pick only (F158), the footer hint drops "put it in the slot", and the row tooltip names the item to pick in the game's list
- A row that cannot be placed never touches the slot
- New game globals go into `.luacheckrc`

## Status

Implemented in `Tradewright_SalvageSlot.lua`; offline tests and lint pass.

Checked in game on retail, 2026-11-29: after a row click put a herb in the Reagents slot, the game's Mill and Mill All buttons milled it, and picking a herb in the game's own list moved the picked row. Still to check: combat.

- The game's source (`Blizzard_ProfessionsRecipeSchematicForm.lua`) sets the slot with `transaction:SetSalvageAllocation(item)` and `salvageSlot:SetItem(item)`; the click does the same and then sends the form's `AllocationsModified` event
- When a method is missing the click is a pick only and the hints say to pick in the profession window
- The panel follows the game's list through the state watcher, so it can lag by half a second

## Acceptance criteria

- [x] The in-game check is written down in this file's Status section with what the game did
- [x] A click on a herb in the bags shows it in the game's Reagents slot, and the game's Mill button mills that herb
- [x] Picking another herb in the game's list moves the picked row
- [ ] No error and no blocked-action message in combat or with the profession window closed
- [ ] No protected call is made on the player's behalf beyond the click itself

## Verification

```bash
npm test
```

In game on retail: Midnight Milling and a Prospecting recipe, with one herb in several stacks and one with fewer than a cast takes.

## Dependencies

- F158

## Out of scope

- Starting the mill or prospect from the panel
- Filling the slot for queued lines
