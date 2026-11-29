# F153 — What a mob or node is worth per loot

## Summary

Pure logic that says what one mob or node gives on average: each item it drops, how much of it, and what that is worth, plus coin. For a skinner a mob's worth includes its skinning; a node counts only for a character who can gather it.

## Context

- F152 gives per source: loots opened, coin, and per item the loots that held it and the amount.
- `FarmLogic.ItemValue(price, opts)` already values a looted item: the usual price after the cut when it sells often enough, otherwise the vendor price. The same rule keeps farm runs and routes comparable.
- One mob can be three sources: its kill loot (`n`), gathering from its corpse (`g`) and its pocket (`p`).

## Scope

- New pure module (e.g. `Tradewright_RouteLogic.lua`, no WoW API): worth of a source per loot = Σ (amount ÷ loots opened × item value) + coin ÷ loots opened, each item's part kept for display
- Worth of a mob = its kill loot plus its gathering loot when the character has that profession; plus its pocket for a rogue who picks pockets
- A node counts only for a character with Mining or Herbalism as fits the node; the skill a node needs is not known and not checked
- For a wanted item: amount per mob or node, and the share of loots that held it
- Rating against the other routes for the same item: Good, Ok, or Few loots when under a set number of loots seen
- Copper results are rounded before anything is saved

## Acceptance criteria

- [ ] A mob's worth adds up every priced drop and its coin, and each part can be shown
- [ ] Skinning loot counts only for a character with Skinning; a node only for its gatherer
- [ ] A source with few loots is marked as such and never rated Good
- [ ] Tests cover worth, the profession rule and the rating

## Verification

```bash
npm test
```

## Dependencies

- F152; E09 (`FarmLogic.ItemValue`)

## Out of scope

- Gold an hour (F156)
- The skill a node needs
