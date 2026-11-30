# F175 — Adding items to the supply list

## Summary

An "Add to supplies" dialog (item, how many, who needs it, note) that opens from an item tooltip or link with Shift-Ctrl-click, from the bag window's right-click menu, from the Supplies tab's Add item button, and from `/tw supplies add`.

## Context

- Ctrl-click on an item already opens its farming routes (`Tradewright_FarmRoutes.lua`, the modified-click hook); Shift-Ctrl-click is free.
- The bag right-click menu is `ShowBagActionMenu` in `Tradewright_Bags`, which must stay optional: the entry is added there, and nothing outside the Bags module requires it.
- Settings › Protected items already takes an item by name, ID, link or drop (`Tradewright_ProtectedItemsView.lua`); the dialog uses the same input.
- Characters to pick: `GetRealmCharacterKeys()`.
- Design: [add dialog, tooltip hint, bag menu](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopAdd).

## Scope

- Dialog: item field (name, ID, link, drop), count with 1 / 5 / 10 / 1 stack buttons, "Who needs it" (characters of this realm, Forever: all; the current one first), optional note, Add button with the count
- A line when the item is already on the list for another character; adding for the same one says it adds to its row
- Tooltip line "On the supply list: 20 for Brannoc" when the item is on it
- Shift-Ctrl-click on an item tooltip or link opens the dialog with the item filled in
- Bag right-click menu: "Add to supplies…" (one item; for a selection, the first)
- `/tw supplies add <item> [count] [character]`, and `/tw supplies` opens the Supplies tab
- Texts in `L["..."]`; slash command and new globals in `.luacheckrc`

## Acceptance criteria

- [ ] From each of the four entry points the item ends up on the list with the count and character chosen
- [ ] Ctrl-click still opens farming routes; Shift-click still links in chat
- [ ] The Bags module turned off: no error, the other entry points still work

## Done differently

- No note field in the window.
- The tooltip line ("Supplies   20 for Brannoc") sits in the Tradewright block of item tooltips; it counts saved rows only, not restock rows.
- The Tradewright bag window uses Ctrl-click to select, so there the bag menu entry is the way in.
- Item search, drop button and link paste are shared with Settings › Protected items (`Tradewright_ItemPicker.lua`).

## Verification

```bash
npm test
```

In-game on Forever: Shift-Ctrl-click an item in the bags, a chat link, and a tooltip in the auction house list → the dialog opens with that item; add it → the tooltip shows the line.

## Dependencies

- F174

## Out of scope

- Adding a whole recipe's materials (that is the craft queue)
