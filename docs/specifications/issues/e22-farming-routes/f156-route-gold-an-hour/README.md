# F156 — Measured gold an hour on routes

## Summary

A suggested route shows gold an hour once a saved farm ran through the same mobs and nodes in that zone. Until then it says no farm was run there, so worth per loot is never passed off as an hourly rate.

## Context

- Worth per loot (F153) says nothing about how fast mobs or nodes can be looted: their numbers and respawn are not known.
- Saved runs (F155) keep time, loot per source key and the zone; My farms values them at today's prices (`FarmLogic.SummarizeFarm`).

## Scope

- Match a route to saved farms: a spot in the same zone, and the farm looted the mobs and nodes behind at least half of the route's loots seen; of several, the one farmed longest
- Show the matched farms' gold an hour at today's prices and their time farmed; "No farm here yet" otherwise
- Routes with a matched farm can be sorted by gold an hour

## Acceptance criteria

- [ ] A route with a matching saved farm shows that farm's gold an hour; one without shows "No farm here yet"
- [ ] A farm in another zone, or with other sources, never lends its rate to a route
- [ ] Tests cover the matching

## Verification

```bash
npm test
```

In-game on Forever: follow a route in a farm run and save it → Farming › Routes for the same item shows gold an hour on that route.

## Dependencies

- F153, F154, F155

## Out of scope

- Estimating gold an hour from loot counts alone
