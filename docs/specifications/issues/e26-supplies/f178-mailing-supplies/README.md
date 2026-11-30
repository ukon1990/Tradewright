# F178 — Mailing supplies, and taking them from the mailbox

## Summary

At a mailbox, the mail panel offers one "Supplies for <character>" destination per character with supplies in this character's bags, and sends only what each row still wants. Supplies waiting in this mailbox (an auction buy on Forever, or a parcel from another character) get a Take row, so they can be taken and sent on from the same panel.

## Context

- The mail panel's plan: `BuildMailPanelPlan` (crafts, surplus, destroy, restock destinations, each with a `kind`); `OnMailParcelSent` records what went.
- `MailLogic.BuildMailPlan(lines, stock)` takes lines with allocations `{ characterKey, mailQuantity }`; the craft mail builds them in `BuildShoppingMailSendPlan`.
- Protection: `GetItemProtectionSpare(itemID, "mail", count)` and `MarkMailProtected`.
- Items taken from mail are seen through the `TakeInboxItem` / `AutoLootMailItem` hooks (`Tradewright_Ledger.lua`, `Tradewright_ItemLog.lua`).
- Design: [mailbox panel](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopMail).

## Scope

- A "supplies" destination kind, built through `BuildMailPlan` from each row's outstanding count and this character's bags; listed first, with the gold edge
- Keep amounts and materials held for this character's crafts do not hold a supply back; protection does, and the row says "protected"
- Rows for the current character are never mailed
- `OnMailParcelSent` adds the sent count to each row (whole numbers, oldest row first)
- "In this mailbox": supplies found in the inbox (any row, any character) with a Take button, one press per mail
- Help text in the Docs tab

## Acceptance criteria

- [x] With 8 Rune Thread for Brannoc's supplies in the bags, the panel offers "Supplies for Brannoc · 8"; sending marks the row Sent with 8 (test for the plan)
- [x] Never sends more than still needed, even with more in the bags (test)
- [ ] A protected supply is not attached and its row says why
- [ ] On Forever, an auction buy of a supply shows a Take row; after Take it is offered for sending

## Done differently

- The row is titled "Supplies for Brannoc" and has the gold fill. Take takes one attachment per press; mail with cash on delivery is left alone.
- Supplies that are neither in the bags nor protected are not listed as missing: they are simply still needed.
- Supply rows only take what the other mail rows (reagents, crafts, items to destroy) leave in the bags, and a parcel notes as sent what was really attached.
- On the bank character, restock rows are left to its own restock mail.
- Known limit: an item in the mailbox counts toward this character's row for it even when it was bought for another character.

## Verification

```bash
npm test
```

In-game on Forever: buy a supply at the auction house on Maelis → mailbox → Take → Send "Supplies for Brannoc" → the row is Sent.

## Dependencies

- F174; F177 for items bought for others to be in the bags

## Out of scope

- Mail forwarding without taking the item
- Sending from the bank: only bag items can be attached, as for the other destinations
