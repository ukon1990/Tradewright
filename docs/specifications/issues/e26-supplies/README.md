# E26 — Supply list: an item for one character, got on another

## Summary

On any character, the player puts a single item on the supply list with a count and the character who needs it. Any other character can then get it where it is easiest (a vendor, the auction house, the mailbox, or its own bags) and the mailbox panel sends it to the character who needs it. Characters below the keep amount of a Restock rule get supply rows of their own when the bank character cannot fill them.

## Context

- What exists today:
  - The craft queue works out the materials a craft needs; what is missing goes in the auction cart (`AuctionCart.lua`) and the vendor buy window (`VendorBuyWindow.lua`, `GetMerchantCartOffers`), and the mailbox panel sends materials to crafters (`BuildShoppingMailSendPlan`, `MailLogic.BuildMailPlan`).
  - Hand-added cart items (`AddAuctionCartItem`, from Opportunities) live in session state and are gone after `/reload`.
  - Protected items with a keep amount and Restock ticked: the bank character mails a character back up to the keep amount, from its bags only (`ProtectionLogic.BuildRestockPlan`, `Tradewright_MailProtection.lua`). Nothing asks the player to buy what the bank character does not have.
  - What each character holds is known from its last login (`GetCharacterItemTotal`: bags and bank).
- Nothing lets the player ask for one item for one character, outside of a craft.
- Name: the glossary in `focus/code-quality.md` uses "shopping list" for the cart, so this is the **supply list** (`SupplyList`, `SupplyListLogic`); the player sees "Supplies", and a row the character holds in full is "Stocked up". Add the term to the glossary.
- Design: [Tradewright Screens](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5), section "Supplies (E26): single items, bought on one character and mailed to the one who needs them".

Decisions taken with the user:

- One row per item and character who needs it; adding the same item for the same character adds to its row
- Rows work on retail and Forever alike; no Forever-only API
- Protected items stay held back from mail, and the row says why; keep amounts and materials held for the character's own crafts never hold a supply back
- A row is Sent once the parcel goes, and Stocked up once the character who needs it holds the count (bags, bank, or mailbox when seen)
- Shift-Ctrl-click adds an item from a tooltip or link; Ctrl-click stays the farming routes shortcut
- Restock shortfalls go on the list only for what the bank character cannot mail now

## Scope

- F174: supply list store and logic
- F175: adding items
- F176: Supplies tab
- F177: buying supplies at vendors and the auction house
- F178: mailing supplies, and taking them from the mailbox
- F179: stocked up items
- F180: restock shortfalls on the supply list
- F181: choosing where a supply comes from (cheapest, craft, auction house, vendor)

## Acceptance criteria

- [ ] F174 to F181 done
- [ ] On Maelis, add 20 Rune Thread for Brannoc; buy it at a vendor on Maelis; the mailbox panel offers "Supplies for Brannoc"; after sending and logging in on Brannoc the row is Stocked up
- [ ] An item bought at the auction house on Forever (it arrives by mail) can be taken from the mailbox and sent on from the same panel
- [ ] The list survives `/reload` and logging out; saved counts are whole numbers

## Verification

```bash
npm test
npm run storage:report
```

In-game on Forever with two characters: the flow in the acceptance criteria, with the item once from a vendor and once from the auction house.

## Dependencies

- E03 (mail plans), E15, protected items and Restock (mail protection)

## Out of scope

- Forwarding mail without taking it first: the game cannot send a received attachment straight on
- A list shared with guild members or other accounts
- Buying without a click: every purchase is a press of a button
