local _, Tradewright = ...

--- Pure farming-route maths, from the loot the player opened (SourceLogic.Tallies). No WoW API.
---
--- A *target* is what the player walks up to: a mob (`npc`) or a node or chest (`object`). A mob can
--- be up to three loot sources: its kill loot ("n"), gathering from its corpse ("g") and its pocket
--- ("p"); a node is one ("o"). What a target is worth per loot is the sum of the sources that count
--- for the character: see SourceCounts.
---
--- A *route* is the targets of one map that gave a wanted item, with their spots (the places kept
--- for them in the sightings store), ranked against the routes of other maps for the same item.
--- Browsing every target and item, for a player who does not know what to look for, is in
--- Tradewright_RouteBrowseLogic.lua.
local RouteLogic = {}
Tradewright.RouteLogic = RouteLogic

local SourceLogic = Tradewright.SourceLogic

-- Under this many loots seen, a target's worth can still move a lot: its route reads "Few loots".
RouteLogic.FEW_LOOTS = 20
-- A route worth at least this share of the best route for the same item is rated Good.
RouteLogic.GOOD_SHARE = 0.75
-- Spots one farm run keeps, however long it runs; a farm's route of all its runs keeps as many.
RouteLogic.SPOTS_PER_RUN = 60
-- How close (a share of the map's width) the player comes to a spot before it counts as reached.
RouteLogic.REACH = 0.015
-- A saved farm lends its gold an hour to a route once its runs looted this share of the route's loots.
RouteLogic.FARM_MATCH_SHARE = 0.5

-- Trade goods subclasses (Enum.ItemTradeGoodsSubclass) and the profession that gathers them.
local GATHERING_BY_SUBCLASS = { [6] = "skinning", [7] = "mining", [9] = "herbalism" }
local TARGET_BY_KIND = { kill = "npc", gather = "npc", pickpocket = "npc", object = "object" }
local RATING_ORDER = { good = 1, ok = 2, few = 3 }

local function round(copper)
	return math.floor(copper + 0.5)
end

--- The gathering profession a source's loot came from, by the items most of its loots held:
--- "skinning", "mining", "herbalism", or nil (a chest, or nothing gathered). `subclassOf(itemID)`
--- gives a trade good's subclass id.
function RouteLogic.GatheringProfession(tally, subclassOf)
	local held = {}
	for itemID, item in pairs(tally.items) do
		local profession = GATHERING_BY_SUBCLASS[subclassOf(itemID)]
		if profession then
			held[profession] = (held[profession] or 0) + item.held
		end
	end
	local best, bestHeld = nil, 0
	for profession, count in pairs(held) do
		if count > bestHeld then
			best, bestHeld = profession, count
		end
	end
	return best
end

--- Whether a source's loot counts for `character = { professions = { skinning = true, … }, picksPockets }`.
--- Kill loot always counts; Pick Pocket only for a character who can pick pockets; gathering and nodes
--- only for one with the profession (`gathering`, see GatheringProfession). A chest, which needs
--- none, counts for everyone. Fishing has no places, so it never makes a route.
function RouteLogic.SourceCounts(kind, gathering, character)
	if kind == "kill" then
		return true
	elseif kind == "pickpocket" then
		return character.picksPockets == true
	elseif kind == "gather" then
		return gathering ~= nil and character.professions[gathering] == true
	elseif kind == "object" then
		return gathering == nil or character.professions[gathering] == true
	end
	return false
end

--- What one loot of a source gives on average: `{ perLoot, coinPerLoot, items = { { itemID,
--- amountPerLoot, share, loots, value }, … } }` (`share` of `loots`), the items worth most first. `valueOf(itemID)` is what one
--- item counts for (FarmLogic.ItemValue). Copper is rounded to whole copper.
function RouteLogic.SourceWorth(tally, valueOf)
	local opened = math.max(1, tally.opened)
	local worth = { coinPerLoot = round((tally.coin or 0) / opened), items = {} }
	local total = worth.coinPerLoot
	for itemID, item in pairs(tally.items) do
		local amountPerLoot = item.amount / opened
		local value = round(amountPerLoot * (tonumber(valueOf(itemID)) or 0))
		worth.items[#worth.items + 1] = {
			itemID = itemID, amountPerLoot = amountPerLoot, share = item.held / opened, loots = opened, value = value,
		}
		total = total + value
	end
	table.sort(worth.items, function(a, b)
		if a.value ~= b.value then
			return a.value > b.value
		end
		return a.itemID < b.itemID
	end)
	worth.perLoot = total
	return worth
end

-- ---------- Targets ----------

local function targetKey(kind, id)
	return TARGET_BY_KIND[kind] .. ":" .. id
end

-- Adds one counting source to its target.
local function addPart(target, sourceKey, kind, worth, tally)
	target.parts[#target.parts + 1] = { sourceKey = sourceKey, kind = kind, worth = worth, opened = tally.opened, tally = tally }
	target.perLoot = target.perLoot + worth.perLoot
	target.loots = math.max(target.loots, tally.opened)
end

--- Every mob and node whose loot counts for the character, from `input = { tallies, character,
--- valueOf, subclassOf }`: `{ [targetKey] = { key, type, id, parts, perLoot, loots } }`. `perLoot` adds
--- up the counting sources; `loots` is the most loots opened of any of them.
function RouteLogic.Targets(input)
	local targets = {}
	for sourceKey, tally in pairs(input.tallies) do
		local kind, id = SourceLogic.ParseSourceKey(sourceKey)
		local gathering = (kind == "gather" or kind == "object") and RouteLogic.GatheringProfession(tally, input.subclassOf) or nil
		if TARGET_BY_KIND[kind] and tally.opened > 0 and RouteLogic.SourceCounts(kind, gathering, input.character) then
			local key = targetKey(kind, id)
			targets[key] = targets[key] or { key = key, type = TARGET_BY_KIND[kind], id = id, parts = {}, perLoot = 0, loots = 0 }
			targets[key].gathering = targets[key].gathering or gathering
			addPart(targets[key], sourceKey, kind, RouteLogic.SourceWorth(tally, input.valueOf), tally)
		end
	end
	return targets
end

--- How much of `itemID` one loot of the target gives, and the largest share of loots of any of its
--- sources that held it, with that source's loots. 0, 0, 0 when it never did.
function RouteLogic.WantedPerLoot(target, itemID)
	local amount, share, loots = 0, 0, 0
	for _, part in ipairs(target.parts) do
		local item = part.tally.items[itemID]
		if item then
			amount = amount + item.amount / part.opened
			if item.held / part.opened > share then
				share, loots = item.held / part.opened, part.opened
			end
		end
	end
	return amount, share, loots
end

-- ---------- Routes for an item ----------

--- The places of `places` (a list of `{ mapID, x, y }`) on one map.
function RouteLogic.PlacesOn(places, mapID)
	local onMap = {}
	for _, place in ipairs(places) do
		if place[1] == mapID then
			onMap[#onMap + 1] = place
		end
	end
	return onMap
end
local placesOn = RouteLogic.PlacesOn

-- Each map the target has places on, once.
local function mapsOf(places)
	local maps, seen = {}, {}
	for _, place in ipairs(places) do
		if not seen[place[1]] then
			seen[place[1]], maps[#maps + 1] = true, place[1]
		end
	end
	return maps
end

-- One target as it stands in a route on `mapID`.
local function routeEntry(target, mapID, wanted, share)
	return {
		target = target, name = target.name, places = placesOn(target.places, mapID),
		wantedPerLoot = wanted, share = share,
	}
end

-- Route figures from its wanted targets, weighted by the loots seen of each.
local function addUp(route)
	local loots, worth, wanted, share = 0, 0, 0, 0
	for _, entry in ipairs(route.entries) do
		local seen = entry.target.loots
		loots = loots + seen
		worth, wanted, share = worth + entry.target.perLoot * seen, wanted + entry.wantedPerLoot * seen, share + entry.share * seen
	end
	route.loots = loots
	route.perLoot = loots > 0 and round(worth / loots) or 0
	route.wantedPerLoot = loots > 0 and wanted / loots or 0
	route.share = loots > 0 and share / loots or 0
	route.spots = 0
	for _, entry in ipairs(route.entries) do
		route.spots = route.spots + #entry.places
	end
	for _, entry in ipairs(route.onTheWay) do
		route.spots = route.spots + #entry.places
	end
end

-- The routes per map from the targets that gave `itemID`.
local function routesByMap(targets, itemID)
	local byMap = {}
	for _, target in pairs(targets) do
		local wanted, share = RouteLogic.WantedPerLoot(target, itemID)
		if wanted > 0 then
			for _, mapID in ipairs(mapsOf(target.places)) do
				byMap[mapID] = byMap[mapID] or { mapID = mapID, entries = {}, onTheWay = {}, types = {} }
				table.insert(byMap[mapID].entries, routeEntry(target, mapID, wanted, share))
				byMap[mapID].types[target.type] = true
			end
		end
	end
	return byMap
end

-- "Mobs on the way": a route of nodes also takes the mobs looted on its map, and a route of mobs the
-- nodes; targets of a type the route already has are not added.
local function addOnTheWay(byMap, targets)
	for _, target in pairs(targets) do
		for _, mapID in ipairs(mapsOf(target.places)) do
			local route = byMap[mapID]
			if route and not route.types[target.type] then
				table.insert(route.onTheWay, routeEntry(target, mapID, 0, 0))
			end
		end
	end
end

local function byWorth(a, b)
	if a.target.perLoot ~= b.target.perLoot then
		return a.target.perLoot > b.target.perLoot
	end
	return a.target.key < b.target.key
end

--- Rates routes for the same item: "few" under FEW_LOOTS loots seen, else "good" when worth at least
--- GOOD_SHARE of the best route that is not "few", else "ok".
function RouteLogic.RateRoutes(routes)
	local best = 0
	for _, route in ipairs(routes) do
		if route.loots >= RouteLogic.FEW_LOOTS then
			best = math.max(best, route.perLoot)
		end
	end
	for _, route in ipairs(routes) do
		if route.loots < RouteLogic.FEW_LOOTS then
			route.rating = "few"
		else
			route.rating = route.perLoot >= best * RouteLogic.GOOD_SHARE and "good" or "ok"
		end
	end
end

--- One route per map through the targets that gave `input.itemID`, best first (rating, then worth):
--- `{ { mapID, entries, onTheWay, loots, perLoot, wantedPerLoot, share, spots, rating }, … }`.
--- `input` is as for Targets, plus `itemID`, `onTheWay` (add Mobs on the way) and `describe(target)`,
--- which gives a target its `name` and `places`.
function RouteLogic.ItemRoutes(input)
	local targets = RouteLogic.Targets(input)
	for _, target in pairs(targets) do
		local described = input.describe(target)
		target.name, target.places = described.name, described.places or {}
	end
	local byMap = routesByMap(targets, input.itemID)
	if input.onTheWay then
		addOnTheWay(byMap, targets)
	end
	local routes = {}
	for _, route in pairs(byMap) do
		table.sort(route.entries, byWorth)
		table.sort(route.onTheWay, byWorth)
		addUp(route)
		routes[#routes + 1] = route
	end
	RouteLogic.RateRoutes(routes)
	table.sort(routes, function(a, b)
		if a.rating ~= b.rating then
			return RATING_ORDER[a.rating] < RATING_ORDER[b.rating]
		end
		return a.perLoot > b.perLoot
	end)
	return routes
end

-- Whether `name` (of `itemID`) beats the best match so far: shorter, or as long with a lower id.
local function isShorterName(name, itemID, bestName, bestID)
	return not bestName or #name < #bestName or (#name == #bestName and itemID < bestID)
end

--- The item whose name best fits what was typed: the one named exactly `text`, ignoring case, else
--- the shortest name that holds it. `names = { [itemID] = name or false }`. nil when none fits.
function RouteLogic.BestNameMatch(names, text)
	local wanted = string.lower(text or "")
	if wanted == "" then
		return nil
	end
	local best, bestName
	for itemID, name in pairs(names) do
		local lowered = name and string.lower(name)
		if lowered == wanted then
			return itemID
		end
		if lowered and lowered:find(wanted, 1, true) and isShorterName(name, itemID, bestName, best) then
			best, bestName = itemID, name
		end
	end
	return best
end

-- ---------- Spots ----------

local function distance(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

local function nearestIndex(spots, from)
	local best, bestDistance
	for index, spot in ipairs(spots) do
		local away = distance(spot, from)
		if not bestDistance or away < bestDistance then
			best, bestDistance = index, away
		end
	end
	return best
end

--- A route's spots in walking order: the one nearest `from` first, then each time the nearest one
--- not yet visited. `spots` and `from` have `x, y` on the same map; without `from` the first spot
--- starts. Returns a new list.
function RouteLogic.OrderSpots(spots, from)
	local left, ordered = {}, {}
	for index, spot in ipairs(spots) do
		left[index] = spot
	end
	local here = from or left[1]
	while left[1] do
		local index = nearestIndex(left, here)
		here = table.remove(left, index)
		ordered[#ordered + 1] = here
	end
	return ordered
end

--- Whether the player at `place = { mapID, x, y }` has reached `spot` (same fields).
function RouteLogic.IsSpotReached(spot, place)
	return place ~= nil and place.mapID == spot.mapID and place.x ~= nil and distance(spot, place) <= RouteLogic.REACH
end

-- The middle of the sightings grid cell `value` falls in. Saved run spots sit on these few values
-- only, so years of runs add few different numbers to the saved file.
local function cellMiddle(value)
	local cell = SourceLogic.PLACE_GRID
	return math.floor((math.floor(value / cell) + 0.5) * cell * 1000 + 0.5) / 1000
end

--- Notes in a run's `spots` that `sourceKey` was looted at `place = { mapID, x, y }`. A spot is
--- `{ mapID, x, y, sources = { [sourceKey] = true } }` at the middle of a sightings grid cell; a loot
--- in the cell of a kept spot joins it, and a full list takes no new spot. Returns whether the place
--- was kept.
function RouteLogic.AddRunSpot(spots, place, sourceKey)
	if not (place and place.mapID and place.x and place.y) then
		return false
	end
	local x, y = cellMiddle(place.x), cellMiddle(place.y)
	for _, spot in ipairs(spots) do
		if spot[1] == place.mapID and spot[2] == x and spot[3] == y then
			spot.sources[sourceKey] = true
			return true
		end
	end
	if #spots >= RouteLogic.SPOTS_PER_RUN then
		return false
	end
	spots[#spots + 1] = { place.mapID, x, y, sources = { [sourceKey] = true } }
	return true
end

--- A saved farm's route: the spots of all its runs together, still capped, and the loots per
--- source key added up. `runs` as saved (`spots`, `sources = { [sourceKey] = loots }`).
function RouteLogic.FarmRoute(runs)
	local spots, sources = {}, {}
	for _, run in ipairs(runs or {}) do
		for _, spot in ipairs(run.spots or {}) do
			for sourceKey in pairs(spot.sources or {}) do
				RouteLogic.AddRunSpot(spots, { mapID = spot[1], x = spot[2], y = spot[3] }, sourceKey)
			end
		end
		for sourceKey, loots in pairs(run.sources or {}) do
			sources[sourceKey] = (sources[sourceKey] or 0) + loots
		end
	end
	return { spots = spots, sources = sources }
end

--- Mobs and nodes a run or farm looted, from its loots per source key: kill loot and nodes count,
--- skinning and pockets do not (they are the same mobs again).
function RouteLogic.TargetsLooted(sources)
	local looted = 0
	for sourceKey, loots in pairs(sources or {}) do
		local kind = SourceLogic.ParseSourceKey(sourceKey)
		if kind == "kill" or kind == "object" then
			looted = looted + loots
		end
	end
	return looted
end

-- ---------- Saved farms on a route ----------

-- Whether a farm route has a spot on `mapID`.
local function farmIsOnMap(farmRoute, mapID)
	for _, spot in ipairs(farmRoute.spots) do
		if spot[1] == mapID then
			return true
		end
	end
	return false
end

--- The share of a route's loots seen that come from targets a saved farm looted; 0 for a farm with
--- no spot on the route's map. `farmRoute` as FarmRoute gives it.
function RouteLogic.FarmCoverage(route, farmRoute)
	if route.loots <= 0 or not farmIsOnMap(farmRoute, route.mapID) then
		return 0
	end
	local covered = 0
	for _, entry in ipairs(route.entries) do
		for _, part in ipairs(entry.target.parts) do
			if farmRoute.sources[part.sourceKey] then
				covered = covered + entry.target.loots
				break
			end
		end
	end
	return covered / route.loots
end

--- The saved farm that ran this route, or nil: of the farms that cover at least FARM_MATCH_SHARE of
--- its loots, the one farmed longest. `farms = { { name, route = FarmRoute(...), activeSeconds }, … }`.
function RouteLogic.MatchFarm(route, farms)
	local best
	for _, farm in ipairs(farms) do
		local covered = RouteLogic.FarmCoverage(route, farm.route) >= RouteLogic.FARM_MATCH_SHARE
		if covered and (not best or farm.activeSeconds > best.activeSeconds) then
			best = farm
		end
	end
	return best
end

return RouteLogic
