local _, Tradewright = ...

--- Browsing the loot record when the player does not know what to farm: every mob and node looted
--- (BrowseTargets) and every item looted (BrowseItems), best worth a loot first. Builds on the
--- targets of Tradewright_RouteLogic.lua; see there for targets, parts and worth. No WoW API.
local RouteLogic = Tradewright.RouteLogic

-- A target that the player walks up to, by what it is: a mob, a gathering node or a chest.
local KIND_OF_TYPE = { npc = "mob" }

--- "mob", "node" (gathered with a profession) or "chest" (opened by anyone).
function RouteLogic.TargetKind(target)
	return KIND_OF_TYPE[target.type] or (target.gathering and "node" or "chest")
end

-- Adds one source's item to `drops`, joining the drop already there for it (`byItem`).
local function addDrop(drops, byItem, item)
	local drop = byItem[item.itemID]
	if not drop then
		drop = { itemID = item.itemID, amountPerLoot = 0, share = -1, value = 0 }
		byItem[item.itemID], drops[#drops + 1] = drop, drop
	end
	drop.amountPerLoot, drop.value = drop.amountPerLoot + item.amountPerLoot, drop.value + item.value
	if item.share > drop.share then
		drop.share, drop.loots = item.share, item.loots
	end
end

--- Everything one loot of a target gives, over all its counting sources, the drops worth most first:
--- `drops = { { itemID, amountPerLoot, share, loots, value }, … }` and `coinPerLoot`. An item several
--- sources give (kill loot and pocket) is one drop, with the chance of the likeliest of them.
function RouteLogic.TargetDrops(target)
	local drops, byItem, coin = {}, {}, 0
	for _, part in ipairs(target.parts) do
		coin = coin + part.worth.coinPerLoot
		for _, item in ipairs(part.worth.items) do
			addDrop(drops, byItem, item)
		end
	end
	table.sort(drops, function(a, b)
		if a.value ~= b.value then
			return a.value > b.value
		end
		return a.itemID < b.itemID
	end)
	return drops, coin
end

-- One browse row for a target: its name, kind, places (only those on `mapID` when given), loots and
-- worth. nil for a target neither looted nor seen on `mapID`.
local function browseEntry(target, described, input)
	local mapID = input.mapID
	local seenHere = target.type == "npc" and input.seenNpcs and input.seenNpcs[target.id] ~= nil
	local places = described.places or {}
	if mapID then
		places = RouteLogic.PlacesOn(places, mapID)
		if not places[1] and not seenHere then
			return nil
		end
	end
	return {
		target = target, name = described.name, kind = RouteLogic.TargetKind(target), places = places,
		mapID = places[1] and places[1][1] or mapID, loots = target.loots, perLoot = target.perLoot,
		drops = (RouteLogic.TargetDrops(target)),
	}
end

local function byWorthThenName(a, b)
	if a.perLoot ~= b.perLoot then
		return a.perLoot > b.perLoot
	end
	return (a.name or "") < (b.name or "")
end

--- Every mob and node the character's loot counts for (RouteLogic.Targets), best worth a loot first:
--- `{ { target, name, kind, places, mapID, loots, perLoot, drops, rating }, … }`. `input` is as for
--- Targets, plus `describe(target)` (its `name` and `places`), `mapID`, which keeps only the
--- targets with a place on that map, and `keep(target)`, which keeps only those it says yes to (a
--- dungeon's mobs, which have no places). Ratings compare the targets listed.
function RouteLogic.BrowseTargets(input)
	local entries = {}
	for _, target in pairs(RouteLogic.Targets(input)) do
		if not input.keep or input.keep(target) then
			entries[#entries + 1] = browseEntry(target, input.describe(target), input)
		end
	end
	RouteLogic.RateRoutes(entries)
	table.sort(entries, byWorthThenName)
	return entries
end

--- Every NPC ever looted, anywhere: `{ [npcID] = true }`. `tallies` as SourceLogic.Tallies gives them.
function RouteLogic.LootedNpcs(tallies)
	local looted = {}
	for sourceKey in pairs(tallies) do
		local kind, id = Tradewright.SourceLogic.ParseSourceKey(sourceKey)
		if kind == "kill" or kind == "gather" or kind == "pickpocket" then
			looted[id] = true
		end
	end
	return looted
end

-- How a target gives an item, from the source that held it most: "kill", "pickpocket", or the
-- gathering profession ("skinning", "mining", "herbalism"); "chest" for a chest.
local function wayOfGetting(target, itemID)
	local best, bestShare = nil, -1
	for _, part in ipairs(target.parts) do
		local item = part.tally.items[itemID]
		local share = item and item.held / part.opened or -1
		if share > bestShare then
			best, bestShare = part, share
		end
	end
	if best.kind == "gather" or best.kind == "object" then
		return target.gathering or "chest"
	end
	return best.kind
end

-- Adds a browse entry to each item it gave: `byItem[itemID] = { itemID, entries }`.
local function addEntryItems(byItem, entry)
	local seen = {}
	for _, part in ipairs(entry.target.parts) do
		for itemID in pairs(part.tally.items) do
			if not seen[itemID] then
				seen[itemID] = true
				byItem[itemID] = byItem[itemID] or { itemID = itemID, entries = {} }
				table.insert(byItem[itemID].entries, entry)
			end
		end
	end
end

-- An item's figures from the best of the targets that gave it.
local function itemRow(item)
	table.sort(item.entries, byWorthThenName)
	local best = item.entries[1]
	item.best, item.perLoot, item.rating, item.loots = best, best.perLoot, best.rating, best.loots
	item.wantedPerLoot, item.share, item.shareLoots = RouteLogic.WantedPerLoot(best.target, item.itemID)
	item.way = wayOfGetting(best.target, item.itemID)
	return item
end

--- Every item the counting mobs and nodes gave, by what the best of them is worth a loot (all it
--- gives, not only the item): `{ { itemID, entries, best, perLoot, rating, loots, wantedPerLoot,
--- share, way }, … }`. `entries` are BrowseTargets rows that gave it, best first; `way` says how
--- the best one gives it ("kill", "pickpocket", "skinning", "mining", "herbalism" or "chest").
--- `input` as for BrowseTargets.
function RouteLogic.BrowseItems(input)
	local byItem = {}
	for _, entry in ipairs(RouteLogic.BrowseTargets(input)) do
		addEntryItems(byItem, entry)
	end
	local items = {}
	for _, item in pairs(byItem) do
		items[#items + 1] = itemRow(item)
	end
	table.sort(items, function(a, b)
		if a.perLoot ~= b.perLoot then
			return a.perLoot > b.perLoot
		end
		return a.itemID < b.itemID
	end)
	return items
end

return RouteLogic
