# F179 — Stocked up items

## Summary

When the character who needs an item holds the count asked for, its row turns Stocked up on its own, with a chat line on login. The minimap tooltip shows how many rows are open, ready to send and waiting in the mailbox. Stocked up rows stay 7 days, then go.

## Context

- Holdings are saved at login and when bags or bank change (`GetCharacterItemTotal`).
- The inbox is only readable while the mailbox is open; a parcel in the mailbox counts once the mailbox has been opened.
- Restock uses the same idea for its "on its way" count (`ProtectionLogic.ForgetArrivedRestocks`).
- Design: [stocked up](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopArrive).

## Scope

- On login and on bag, bank or mailbox changes of the character who needs it: rows whose count is held (bags, bank, mailbox as last seen) become Stocked up with `stockedAt`; held before the row was added does not count (compare with what was held then)
- Partly stocked up rows stay open with the rest still needed
- Chat line on login when rows stocked up since last time, and how many are still open; one line, off in Settings
- Minimap tooltip: supplies still needed, ready to send (on this character), waiting in this mailbox; right-click opens the Supplies tab
- `PruneStocked` after 7 days at login

## Acceptance criteria

- [ ] Logging in on Brannoc with the sent items in the mailbox or bags marks the row Stocked up and prints one chat line
- [x] Items Brannoc already held when the row was added do not mark it Stocked up (test)
- [x] Stocked up rows older than 7 days are gone after login (test)

## Done differently

- The stocked-up check runs a second after login and after bag and mailbox changes; the chat line can be turned off in Settings › Mail.
- Right-click on the minimap button still opens Settings; the tooltip carries the supply counts.

## Verification

```bash
npm test
```

In-game on Forever: send a supply to Brannoc → log in on Brannoc → chat line, Supplies tab › Stocked up shows it.

## Dependencies

- F174, F178

## Out of scope

- Telling the sending character in game that the item stocked up (characters are never online together)
