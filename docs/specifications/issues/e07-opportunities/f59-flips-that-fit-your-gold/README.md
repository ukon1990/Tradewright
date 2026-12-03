# F59 — Flips that fit your gold, and what they made

## Summary

The Flips list fits the gold the player can spend, and a new "My flips" list shows what the flips they bought really made.

## Context

- The Flips list ignored the player's gold: buy amounts were capped only by a share of a day's sales, "Gold needed" summed every flip, and "You have" was a note under it. A player with 60g saw 371 flips needing 8,037g.
- F50 put "A per-item position limit from the player's gold" and "Tracking a flip after the purchase" out of scope. This issue does both.
- `docs/research/gold-making-market-strategies.md` ("Expected flip profit after cut and deposit", "Position sizing", "Position cap") supplies the ranking by profit per day held and the reasoning for a cap per item. It finds no game-specific number for that cap, so the share is a setting presented as a rule of thumb.
- The ledger only learns what a won auction cost when its mail is collected (F44), and that mail does not say why the item was bought.

## Scope

### A plan that fits

- "Fit my gold" (on by default) and "Spend at most, gold" above the Flips list. Empty means all the gold the character has.
- The limit is the most gold out in flips at once: available = min(gold at hand, limit - gold in unsold flips) - what the cart will cost.
- `FlipLogic.PlanWithinBudget`: flips are taken best return per day held first, each cut down along the price steps to what is left and to a share of the limit (Settings, "one flip takes at most": a quarter, a third, half, all; default a third). A buy cut down below "Smallest profit worth showing" is dropped. Items already in the cart are left out.
- Tiles show the plan's profit and cost, with the limit, the gold in unsold flips and the gold at hand. Footer: "12 of 371 flips fit your gold". An empty plan names the gold available and the three ways out.
- The open tab is redrawn when the character's gold changes.
- "Fit my gold" also applies to Price gaps and Sure things (`FlipLogic.PickWithinBudget`). Their rows are bought whole or not at all: a gap only pays when every cheap listing is cleared. Price gaps share the spending limit and the share per flip with Flips, best return per day held first. Sure things are sold to a vendor at once, so only the gold at hand (minus the cart) counts, best return first.
- A "Sells N+ a day" dropdown above the Flips list edits the existing setting "An item must sell at least". Its default rises from 1 to 3 a day, and the choices become 0.5, 1, 2, 3, 5, 10, 20: below about 3 a day the estimate rests on one or two vanished listings.

### What the flips made

- A confirmed buyout of an item that this session's Flips or Price gaps list names is noted with its cost in `ledger.flipBought[itemID]` (saved: the mail is often collected later; dropped after 30 days, the life of a mail). That cost counts as gold in unsold flips at once. When the ledger writes the purchase from the mail, it takes those units and saves the event with `flip = true`.
- `FlipResultLogic.Summarize`: per item, sales are matched to flip purchases oldest first. Profit = what the matched sales paid after the cut, minus what those units cost. What is left is "still to sell", at its cost.
- "My flips" list in the Opportunities tab: bought, spent, sold, earned, profit per item; tiles for profit made, gold in unsold flips, the spending limit and units sold.
- "Not selling the rest" closes an item's unsold remainder (the units are saved as `flipWrittenOff` on its purchases), for flips the player used or sold another way, so they stop counting against the limit.

## Status

Implemented; in-game check pending.

Known gaps:

- Deposits lost on auctions that came back are not in the mail, so they are shown as a count and are not subtracted from the profit.
- A purchase made without the Flips or Price gaps list built in the session (the tab never opened) is not a flip.
- Items listed below vendor price are not tracked: they are sold to a vendor.
- A purchase counts as a flip whatever the player bought it for, when the item is on the Flips or Price gaps list; "Not selling the rest" takes it out.
- Results cover the ledger's live events (the newest 2,500); older flips leave the list.
- Sales of an item are matched to flip purchases first, also when the units sold were farmed or crafted.

## Acceptance criteria

- [x] With a limit, the flips shown together never cost more than the gold available
- [x] A flip is cut down along its price steps instead of being dropped, while it still makes the smallest profit
- [x] No flip takes more than its share of the limit
- [x] With "Fit my gold" off the list is as before
- [x] Gold in unsold flips lowers what the plan may spend
- [x] A purchase from the Flips list shows under "My flips" after its mail is collected, and its profit after the sale is collected
- [x] A purchase that was not a flip never shows there
- [x] Offline tests: cost limit along the price steps, the plan's order, share and total, what the plan may spend, flip notes and their expiry, matching sales to purchases, writing off the rest
- [x] `npm test` passes
- [ ] In-game check on Forever

## Verification

```bash
npm test
npm run storage:report -- "<SavedVariables folder>"
```

In-game on Forever (restart the client: three new files): Opportunities → Flips shows a short list whose "Gold needed" is at most the gold at hand → type a lower limit, the list shrinks → untick "Fit my gold", every flip is back → add a flip to the cart, it leaves the list and the plan shrinks by its cost → buy it, collect the mail, it shows under "My flips" as still to sell and the Flips tile names the gold in unsold flips → sell it, collect the gold, its profit shows.

## Dependencies

- F50 (Flips), F41 (price steps), F42 (sales a day), F44 (purchases and sales in the ledger)
