# E28 — Telling players about the website and the desktop app

## Summary

A player who has never heard of the Tradewright website and desktop app finds out what they give (prices kept fresh on days without a scan, history, the cart) and where to get them, without being nagged.

## Context

- The pack already reads the app's data (`Tradewright_Data`, `Tradewright_ServerData.lua`) and mentions the app and website only where a player who already uses them looks: the Cart tab, the cart paste window, and the footer chip ("No server data · open the desktop app", `Tradewright_ServerDataChip.lua`).
- No address of the website appears anywhere in game, and the game cannot open links: an address has to be shown for copying.
- Everything must keep working without the app; telling about it may never block or nag.

## Scope

- F186: Where the app and website are shown, and the window with the address

## Acceptance criteria

- [ ] F186 done

## Dependencies

- E17 (F139 Get started steps)

## Out of scope

- Changes to the website or the desktop app
