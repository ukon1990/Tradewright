# F176 — Supplies tab

## Summary

A Supplies tab in the dashboard, after Crafts: the list grouped by who needs each item, how many are needed and got, the best place to get the rest and the status. The side pane shows where the rest can come from and how far the row has got.

## Context

- Tabs are set in `Tradewright_TabOrder.lua`; tables use the shared table (`Tradewright_Table.lua`, grouped rows as in the mail review).
- Places to get an item: vendors seen or known through Questie (`GetVendorSource`), the auction house price from the last scan, other characters' holdings (`GetCharacterItemTotal`), the mailbox (F178).
- Design: [Supplies tab](https://claude.ai/artifact/3fV6WrMyawZwaKEAhNnSs5#artboard-ShopList).

## Scope

- Toolbar: search, "Needed by" (anyone or one character), status (Not stocked up, Stocked up, All), Reset, Add item (opens F175's dialog)
- Table grouped by character who needs it: Item (with "added on X · when"), Want, Got, Best place, Status
- Best place: the cheapest of vendor price and auction price, or a character that holds it ("Bånkey has 24"), or "Mailbox here"
- Side pane: needed, in this character's bags, already on that character, still to get; table of places with how many and price; progress Needed → Got → Sent → Stocked up; Mark as done and Remove
- Footer counts; waypoint to the vendor on a click of its place (`ShowVendorWaypoint`)

## Acceptance criteria

- [ ] Rows are grouped by character and show the right Got for the current character's bags
- [ ] Best place names a vendor only when one is known, and an auction price only from a scan
- [ ] Mark as done and Remove change the list at once and survive `/reload`

## Done differently

- No side pane: the row tooltip lists still needed, vendor price, auction price and the other characters that hold the item, and the buttons under the table act on the selected row (Way to a vendor, Mark as stocked up, Remove).
- Filters: Needed by (anyone or one character) and Show stocked up; no search box.
- Best place picks, in order: these bags, the other character holding the most, then the cheaper of vendor and auction house (`SupplyListLogic.BestPlace`, tested).
- Status reads Open, Partly done, Sent or Stocked up.

## Verification

```bash
npm test
```

In-game on Forever: add items for two characters → Supplies tab shows them grouped → buy some on this character → Got and status update.

## Dependencies

- F174, F175

## Out of scope

- Buying from the tab (F177 does it in the vendor and auction house panels)
