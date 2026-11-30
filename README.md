# Tradewright

Tradewright is an addon for managing auctions, professions and inventory in WoW Forever and Retail. It collects auction prices and uses them across your professions, bags and mail to show what your crafts cost and earn, what to sell, what to destroy and where to farm.

Tradewright learns from what you see in game: auction prices come from your own scans, vendors and trainers from the ones you visit, and mobs and loot from what you kill and pick up. The more you play, the more it knows.

Open it with `/tw` and start with a full auction scan.

## Auction house

*   Scan the whole auction house and keep up to two years of price history, so you can see how prices change over time.
*   Look up prices from your last full scan anywhere, including in item tooltips.
*   Find flips, items listed below vendor price and gear worth more disenchanted than it costs.
*   Filter the market by expansion, from Classic to Midnight.
*   Collect the reagents and supplies you need in a shopping cart.
*   Post and cancel from a side panel next to the auction house, one click per item, and see when you've been undercut. _Post profitable_ compares each item with what you paid or what it costs to craft.
*   Bind a key to post, buy or disenchant, one item per key press. Buying never goes above your max price.

## Professions

*   See the crafting cost and profit for every recipe.
*   Find the cheapest source for each reagent: auction house, crafting or vendor.
*   See which vendors you've visited sell a reagent like `Fine Thread`, and get pointed to them. With Questie installed, Tradewright also knows vendors you haven't visited yet.
*   Get suggestions for how many to craft, and track cooldown crafts.
*   Queue your crafts and follow a leveling route for your professions.
*   Milling and prospecting: every herb and ore with its profit and the average yield per mill or prospect.
*   Crafting orders (Retail): queue patron orders, buy all reagents from one cart, then craft them in order.
*   Reagent quality (Retail): find the cheapest reagents that reach the rank you want.

## Destroying

*   The Destroying tab lists the items on all your characters with their auction, vendor and disenchant values, and a suggested use for each.
*   The Disenchant window disenchants the items you pick, one per click or key press (`/tw destroy`).
*   The History view shows what you disenchanted, milled or prospected, and the profit from each.
*   Expected yields start from published averages and adjust to your own results as you destroy more.
*   Mail items worth destroying to your disenchanter, prospector or miller.

## Inventory, mail and gold

*   Bags and bank across your characters, with a history of how your stock has changed.
*   Ledger and income view: see where your gold comes from and what sells.
*   Mail tools: send reagents to your crafters, and crafts and surplus back to your bank character.
*   Protected items: keep items, or a set number of them, out of mail and auction posting.
*   Restock: your bank character tops up each character to the amounts you set.
*   Supplies: request an item for one character, buy it on another and mail it over.

## Farming

*   A farm window that logs your loot and values it at current prices.
*   A loot record of every item that sells, with drop counts and coin looted.
*   Routes: a suggested route per zone for an item you've looted, valuing each mob or node by everything it drops, with a map and a waypoint arrow.
*   Browse everything you've looted, sorted by average value per loot, to find something to farm.

## Bag window (optional)

*   Bags and bank grouped by item category, with your other characters as tabs.
*   Select several items at once to move, sell or destroy them.
*   An item log of what entered and left your bags.
*   Full bags: Tradewright suggests the cheapest stack to destroy, or to swap for loot that doesn't fit. Nothing is destroyed until you confirm.
*   Turn it off with `/tw bags` or in Settings.

## And more

*   Color themes, or your own base and highlight colors.
*   An in-game Help tab, and `/tw help` for the commands.

Tradewright is split into several addons, so you can turn off the parts you don't use.

```
Midnight profession specialization data is derived from CraftSim by genju, used under the MIT License.
```

---

## For developers

The addons live under `src/`. `Tradewright` is the base every other addon needs; `Tradewright_AuctionData`, `Tradewright_Professions`, `Tradewright_Inventory` and `Tradewright_UI` make up the rest of the core, and `Tradewright_Bags` is optional.

- [Development](docs/development.md): setup, tests, lint, and copying the addons into the game.
- [Backlog and issues](docs/specifications/05-backlog.md)
- [Export package format](docs/export-format.md) and [profession data guide](docs/profession-data.md)
- [Research: gold making and market strategies](docs/research/gold-making-market-strategies.md)
- [AGENTS.md](AGENTS.md): rules for contributors and agents.

## Licence

Tradewright is released under the [MIT License](LICENSE). The Midnight profession specialization data is derived from CraftSim; see [THIRD-PARTY-NOTICES.md](src/Tradewright_Professions/THIRD-PARTY-NOTICES.md).
