# F174 — Supply list store and logic

## Summary

A saved, account-wide list of supplies, and pure logic for adding, merging, counting and the status of each row. Every other feature of E26 reads it through this logic.

## Context

- Saved data rules: whole numbers only, a format version per file and migration steps in `SavedFormatLogic.STEPS` (today `TradewrightDB` has two steps).
- What a character holds: `GetCharacterItemTotal(characterKey, itemID)` (bags and bank, from its last login).
- Pure helpers live in `src/Tradewright/src/util/Tradewright_*Logic.lua` and are tested offline.

## Scope

- `TradewrightDB.supplyList = { rows = { { itemID, quantity, forCharacter, addedBy, addedAt, sent, sentAt, stockedAt, note } } }`; a new migration step for `TradewrightDB` creates the empty list
- `SupplyListLogic` (no WoW API):
  - `Add(list, itemID, quantity, forCharacter, addedBy, now, note)`: adds to the row with the same item and character, or makes one
  - `Outstanding(row, held, onItsWay)`: quantity − what the character holds − what is on its way, never below 0
  - `Status(row, held, gotHere)`: Open, Got (some or all in the current character's bags), Sent, Stocked up
  - `Remove`, `MarkDone`, `PruneStocked(list, now, days)` (Stocked up rows kept 7 days)
- `Tradewright:GetSupplyList()` and change event `SupplyListChanged` so panels refresh
- Add "supply list" to the glossary in `focus/code-quality.md`

## Acceptance criteria

- [x] Adding the same item for the same character twice gives one row with the sum (test)
- [x] Still needed never goes below 0 and counts what is on its way (test)
- [ ] A `TradewrightDB` from before the step loads with an empty list; running the step twice changes nothing (test)
- [x] Every number saved is whole

## Done differently

- No migration step: the list is a new key, `TradewrightDB.settings.supplyList`, beside the protection rules; a file without it simply has no list yet. Nothing saved before changes shape.
- Rows have no `note` and no `sentAt`; the count asked for is what the character should hold in all: `stocked` follows what it holds, up and down, until it reaches that count; a stocked-up row stays stocked up.
- Views are redrawn through `Tradewright:OnSupplyListChanged()` instead of an event.
- Rows also keep `onItsWay`: mailed but not seen yet. A row is done once stocked up plus on its way covers it, so a mail sent after part of a row came some other way still closes it (test).
- The views work on copies of the saved rows, so nothing they mark up is saved.
- Held counts come from the saved holdings (bags at every bag change, bank as last seen).

## Verification

```bash
npm test
npm run storage:report
```

## Dependencies

- None

## Out of scope

- Any window or panel (F175 to F179)
- Restock rows (F180: worked out, never saved)
