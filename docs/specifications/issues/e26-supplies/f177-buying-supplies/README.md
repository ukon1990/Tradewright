# F177 — Buying supplies at vendors and the auction house

## Summary

Supply rows join the vendor buy window and the auction cart beside the craft queue's materials, labelled with who they are for. What the current character buys counts toward the row.

## Context

- Vendor buy window: `GetMerchantCartOffers` builds offers from `queueNeeds` (craft queue only); `BuyMerchantCartOffer` buys with one press per row.
- Auction cart: `BuildAuctionCraftCartRows` merges craft materials and hand-added extras (`AuctionLogic.MergeCartExtras`); extras live in session state (`state.auctionCartExtras`) and are lost on `/reload`.
- Design: [vendor panel](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopVendor), [auction cart](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopCart).

## Scope

- Needs for buying: craft materials plus each supply row's still-to-get, less what is already in this character's bags for it; one function used by both the vendor window and the cart
- Vendor buy window: supply rows with "For Brannoc", Buy per row and Buy all; it also opens when the vendor sells only supplies; a short list of supplies not sold here and where to get them
- Auction cart: supply rows labelled "Supplies · for Brannoc · mail to Brannoc"; filter All / Crafts / Supplies
- Hand-added cart extras (Opportunities' Add to cart) become supply rows for the current character, so they survive `/reload`; the session-state extras go
- Bought units count as Got through the bag count; no separate purchase log

## Acceptance criteria

- [ ] A vendor that sells a supply opens the buy window with that row, for the right character and count
- [ ] Buying at the vendor or the auction house moves the row to Got
- [x] Craft materials and supplies for the same item are not double-counted (test)
- [ ] Opportunities' Add to cart still works and is still there after `/reload`

## Done differently

- The vendor window now reads the cart's rows, so it offers craft reagents, supplies and items added with Add to cart alike, labelled with what they are for.
- No All / Crafts / Supplies filter in the cart; the row's second line says "For Brannoc's supplies".
- Not done: Opportunities' Add to cart still keeps its items for the session only.

## Verification

```bash
npm test
```

In-game on Forever: Rune Thread on Brannoc's supplies → open a vendor that sells it on Maelis → buy → Supplies tab shows Got; Mageweave Bolt on the supplies → auction house Cart → buy.

## Dependencies

- F174

## Out of scope

- Buying without a click
- Choosing between vendor and auction house for the player: both show the price
