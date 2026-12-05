# F185 — Bags beside the guild bank

## Summary

Opening the guild bank opens the Tradewright bag window docked to the right of the game's guild bank window.

## Context

- The guild bank uses its own API, not bag IDs, so the game's `GuildBankFrame` stays as it is.
- `Blizzard_GuildBankUI` is load-on-demand; open and close come through `PLAYER_INTERACTION_MANAGER_FRAME_SHOW` / `_HIDE` (guild banker type) or `GUILDBANKFRAME_OPENED` / `_CLOSED` where those exist.

## Scope

- On guild bank open: the bag window opens on Bags, anchored to the right of `GuildBankFrame`, same top edge
- Right-clicking a bag item deposits it to the open guild bank tab, as the game does
- On guild bank close: the bag window closes, unless it was open before
- Same setting as F184; no guild bank on the client: nothing happens

## Acceptance criteria

- [ ] At the guild bank, the bag window sits beside the game's window, not overlapping, on screen at UI scale 1.0 and 0.64
- [ ] Right-click on a bag item deposits it to the open tab
- [ ] The bag window closes with the guild bank only when it opened with it
- [ ] Setting off: the guild bank behaves as before

## Verification

```bash
npm test
```

In-game: open a guild bank on Forever and retail; deposit by right-click; close and reopen with the bag window already open.

## Dependencies

- F184 (setting and docking helper)

## Out of scope

- A Tradewright guild bank window, guild tabs, log, gold, withdrawal limits
