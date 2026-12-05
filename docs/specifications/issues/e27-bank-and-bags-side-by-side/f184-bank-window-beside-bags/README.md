# F184 — Bank window beside the bag window

## Summary

At a banker, a Tradewright Bank window opens with the bag window docked to its right, so bank and bags are seen at once.

## Context

- `Tradewright_BagWindowFrame.lua` builds the bag window; `Tradewright_BagBank.lua` keeps the game's `BankFrame` invisible and opens the bag window on Bank.
- The bank's containers come from `GetBankBagIDs` / `GetWarbandBagIDs`; `ScanBags(bagIDs)` and the live slots take any bag ID.
- Building a second window from the same frame code will likely need helpers extracted from `Tradewright_BagWindowFrame.lua` (lint forbids growing it).

## Scope

- A second window, "Bank", from the bag window's frame code: tabs Bank, Reagent bank (where the game has one), Warband bank (retail, when `AccountBankTab_*` exists); categories, search and footer as in the bag window
- On bank open: the bag window stays where the player keeps it, and the Bank window docks to its left on the same bottom edge
- Closing either window ends the bank session
- While the Bank window is open, the bag window hides its Bank and Both modes
- Right-click moves an item to the other window; drag and multi-select work across both
- Moving one window moves the other; the bag window's position is remembered
- Setting `bags.bankSideBySide` (default on), Settings → Bags: "Show bank and bags side by side". Off: the single window of E12

## Acceptance criteria

- [ ] Opening the bank shows both windows side by side, not overlapping, on screen at UI scale 1.0 and 0.64
- [ ] Right-clicking a bank item moves it to the bags, and a bag item to the bank tab shown
- [ ] Closing either window ends the bank session and hides both
- [ ] Forever shows no warband tab
- [ ] Setting off while the bank is open: one window again, at once

## Verification

```bash
npm test
```

In-game: open the bank on Forever and retail; move items both ways; drag the pair; toggle the setting while open.

## Dependencies

- F101, F103

## Out of scope

- Deposit buttons, warband gold, buying tabs or bank bag slots
