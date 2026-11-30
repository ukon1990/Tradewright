# F180 — Restock shortfalls on the supply list

## Summary

A character below the keep amount of a Restock rule gets a supply row for what the bank character cannot mail it now, so the player knows to buy it. The rows are worked out each time, never saved, and go once the character is back at its keep amount.

## Context

- Restock today: a character rule with a keep amount and Restock ticked has the bank character mail it back up to the keep amount, from the bank character's bags only (`ProtectionLogic.BuildRestockPlan`, `AddRestockDestinations`). Restocks on their way count through `restockSent` until they arrive.
- When the bank character does not hold enough, the character stays short and nothing says so.
- Decision with the user: the supply row is only what the bank character cannot cover, not the whole shortfall.

## Scope

- `SupplyListLogic.RestockRows(protectionStore, holdings, bankSpare, now)`: per character rule with Restock, keep − held − on its way − what the bank character holds spare (its bags and bank as last seen), when above 0; tested offline
- The Supplies tab, vendor buy window and auction cart read saved rows plus restock rows; restock rows show "Restock" and their count cannot be edited there (the rule sets it); Remove offers to untick Restock
- Restock rows are bought for the bank character when it is not the one short (the bank character then mails them through the restock it already does), or for the character itself when the bank character is the one short
- Help text: where the restock row comes from

## Acceptance criteria

- [x] Tindra keeps 40 Flash Powder with Restock, holds 10, Bånkey holds 20 spare: the list shows 10 Flash Powder (restock) (test)
- [ ] Bånkey mails 20 and the 10 bought arrive: the row goes, nothing saved is left behind (test)
- [x] A rule without Restock or without a keep amount gives no row

## Done differently

- Restock rows are for the character that is short, not for the bank character: whoever buys mails it straight there. What a "supplies" parcel carries beyond the saved rows counts as a restock on its way, so the row and the bank character's restock mail do not ask for it twice.
- The bank character's spare counts its bags and bank as last seen, over its own keep amounts.

## Verification

```bash
npm test
```

In-game on Forever: set a restock rule above what all characters hold → the Supplies tab shows the shortfall → buy it → mail it → the row goes.

## Dependencies

- F174, F176, F178; protected items and Restock

## Out of scope

- Restock for "all characters" rules (Restock is character-only today)
- Buying a restock without the player's click
