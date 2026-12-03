# F181 — Choosing where a supply comes from

## Summary

Each supply row gets a "Get it by" choice: Cheapest (default), Craft, Auction house, Vendor or Other characters. Cheapest compares buying the item against crafting it on any of the player's characters that knows the recipe, with the craft cost built from each reagent at its own cheapest source (vendor, auction house, own stock at its auction house value).

## Context

- `SupplyListLogic.BestPlace` fills the "Best place" column: where to get the item, without comparing prices and without crafting.
- Craft cost already exists: `Tradewright:GetCraftUnitCost(itemID)` (cheapest cost and crafter), `Tradewright:CheapestMaterialUnit` (craft vs buy for a material, one level deep), `MaterialLogic.CheapestSource`, `MaterialLogic.UnitCostIndex`.
- `Tradewright:AddCraftWithMaterialCraftsToQueue` queues a craft and the crafts for its materials.
- The built Supplies tab (F176) drifted from its [design](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopList): a flat list with a For column on every row, In bags / Sent / Stocked columns, one-line item cells, plain-text status, no search, no side pane (row buttons sit under the list) and much empty space under a few rows. Items the player's own characters craft (poisons, Thistle Tea, bandages) show Best place "-".
- Design: [source choice](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopSourcePick), [craft cost window](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopSourceCraft).

Decisions taken with the user:

- Cheapest is the default and follows prices; a source the player picks stays until changed
- Craft can win only when a character on the account knows the recipe at the needed skill and every reagent has a price
- One level of craftable reagents, as the craft queue does

## Scope

First, the Supplies tab as designed (`Tradewright_SuppliesTab.lua`; split it if it would pass the size limits):

- Toolbar: search (item or character), Needed by, Status filter, Reset, Add item; Group by (who needs it)
- Rows grouped under "For Brannoc · Tailoring · 3 items"; the For column goes
- Two-line item cell: name, then "Added on Maelis · 2 days ago"
- Columns: Item, Want, Got, Get it by, Each, Status; Got replaces In bags / Sent / Stocked (Sent and Stocked live in the side pane's progress)
- Status as badges ("8 of 20", "Ready to send", "Open")
- Side pane for the selected row: counts (needed, in bags, already on the character, still to get), where to get it (below), progress steps Needed → Got → Sent → Stocked up, and the row's buttons (Way to a vendor, Mark as done, Remove)
- List and side pane fill the window

Then the source choice:

- Pure logic in `SupplyListLogic` (tested): price per source for a row (vendor, auction house, craft, other characters); pick Cheapest or the chosen source; Craft is not offered without a crafter who knows the recipe at the needed skill; a reagent without a price makes the craft cost "at least …" and keeps it out of Cheapest
- Saved: optional `source` on each supply row (nil = Cheapest); older rows read as Cheapest, so no migration step
- Supplies tab: "Best place" becomes "Get it by" with a second line "Cheapest · picked for you" or "You chose this"; an Each column; the side pane gets a radio list with the price of one per source, totals for the count and what crafting saves; the list footer says "Saving X by crafting"
- Craft cost window: reagent, need, from, each, total; craftable reagents open one level
- "Queue N on <crafter>" through `AddCraftWithMaterialCraftsToQueue`; the row then waits on the craft, and crafted items count as Got through the bag count
- The vendor buy window and auction cart (F177) leave out rows set to Craft or Other characters; their reagents come through the craft queue instead

## Acceptance criteria

- [ ] The Supplies tab matches the design: grouped by character, two-line rows, badges, search, side pane with progress; no empty half-window
- [ ] Bolt of Mageweave for Brannoc (Tailoring), cloth 22s on the auction house, bolt 1g 10s: Cheapest shows Craft · Brannoc at 88s each
- [ ] Choosing Auction house sticks when prices change and after `/reload`
- [ ] Nobody knows the recipe, or skill too low: Craft is greyed out with the reason
- [x] A reagent without a price: "at least …", and craft never wins Cheapest (test)
- [x] A row set to Craft is not in the auction cart or the vendor window (test)

## Done differently

- The craft cost shows as a tooltip on the Craft line of the side pane's source list, not in a window of its own.
- No "Skill too low" case: the crafts engine only lists recipes a character can make, so a recipe it lists is never too high.
- No Group by choice: the list is always grouped by who needs the item. The profession is not in the group line.
- A row a craft serves (picked, or Cheapest) also leaves the cart, not only one the player set to Craft.

## Verification

```bash
npm test
npm run storage:report
```

In-game on Forever: compare the Supplies tab with the design; the Bolt of Mageweave case above, queue on Brannoc, craft, the row moves to Got.

## Dependencies

- F174, F176, F177

## Out of scope

- Pinning the source of a single reagent (e.g. always vendor thread): changes craft cost everywhere (Crafts tab, queue, leveling), a later feature
- More than one level of craftable reagents
- Buying or crafting without a click
