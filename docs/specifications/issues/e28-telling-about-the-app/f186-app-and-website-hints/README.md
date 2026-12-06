# F186 — Where the app and website are shown, and the window with the address

## Summary

A small window says in one line what the desktop app does and shows the website address ready to copy. It is reached from the footer chip, an optional Get started step, a one-time chat line and `/tw app`.

## Context

- The footer chip (`Tradewright_ServerDataChip.lua`) already says "No server data · open the desktop app" when `Tradewright_Data` has nothing, but clicking it does nothing and gives no address.
- Get started (`Tradewright_StartLogic.lua`, `Tradewright_GetStarted.lua`) lists three steps that every player needs; the app is optional, so its step must never count against finishing them.
- The login line is in `Tradewright_Events.lua`; the Docs tab (`Tradewright_DocsTab.lua`) holds the help topics.
- The game cannot open links: the address goes in an edit box, selected, with "Ctrl+C to copy".
- The website address is `https://tw.jonaskf.net`, kept in one constant.

## Scope

- App window (`Tradewright_UI`, new file `Tradewright_AppInfo.lua`):
  - Title "Tradewright desktop app", one line on what it gives: "Keeps prices, price history and your cart up to date from the website, also on days you don't scan."
  - The website address in a read-only edit box, selected on open, with "Ctrl+C to copy".
  - When `Tradewright_Data` is loaded: how old its data is instead of the pitch (same text as the chip's tooltip).
- Footer chip: clicking it opens the window.
- Get started: a fourth step "Get the desktop app (optional)", done when `Tradewright_Data` is loaded. `StartLogic.Progress` keeps counting only the three needed steps, so the "N/3" button and `general.getStartedDone` are unchanged. Clicking the step opens the window.
- One chat line, once: at the first login without `Tradewright_Data` after the first full scan, "The desktop app keeps your prices up to date between scans. /tw app shows where to get it." Saved as `general.appHintShown`, never shown again.
- `/tw app` opens the window; listed in `/tw help`.
- Docs tab: a topic "Website and desktop app" with the same line and the address.
- Outside the game: a short paragraph with the link in the addon's CurseForge and GitHub descriptions.
- All new text as `L["..."]`, translation files updated. New file added to all four TOCs of `Tradewright_UI`.

## Acceptance criteria

- [ ] Without `Tradewright_Data`: clicking the footer chip opens the window with the address selected; Ctrl+C copies it
- [ ] With `Tradewright_Data`: the window shows the data's age instead of the pitch, and the Get started app step is done
- [x] The Get started button still shows "N/3" and disappears after the three needed steps, whether the app step is done or not (test)
- [x] The chat line shows once, only after a first full scan, and never with `Tradewright_Data` loaded (test)
- [ ] `/tw app` opens the window; the Docs tab has the topic
- [x] No popup or reminder opens by itself
- [x] `npm test` passes, new code within lint limits

## Done differently

- The app is an optional row in Get started, like the theme row, not a fourth step: `StartLogic.Progress` is untouched, so the N/3 count cannot change.
- With the app's data loaded the window says the data is loaded and points to the footer chip for its age, instead of repeating the chip's tooltip.
- The footer chip now always shows: without `Tradewright_Data` it reads "Desktop app" in grey.
- `WEBSITE_URL` lives in `Tradewright_Docs.lua`, which loads before every place that uses it.
- The CurseForge and GitHub descriptions are not in this repository and are still to be done.

## Verification

```bash
npm test
```

In-game (full restart, new file): with `Tradewright_Data` disabled, click the chip, copy the address, run `/tw app`, do a full scan and relog to see the chat line once; then enable `Tradewright_Data` and check the window and the Get started step.

## Dependencies

- F139 (Get started window)

## Out of scope

- Opening a browser from the game
- Reminders after the one chat line
