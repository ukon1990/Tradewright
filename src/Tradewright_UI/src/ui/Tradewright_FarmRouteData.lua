local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Farming routes for an item, from the loot the player opened (RouteLogic.ItemRoutes), with what
-- counts for the logged-in character and the gold an hour of a saved farm that ran the route.
-- The Routes view (Tradewright_FarmRoutes.lua) shows them.

local RouteLogic = Tradewright.RouteLogic

-- Skill lines of the gathering professions, by the name RouteLogic uses for them.
local GATHERING_BY_SKILL_LINE = { [393] = "skinning", [186] = "mining", [182] = "herbalism" }
local TRADE_GOODS_CLASS = 7

--- What counts for the logged-in character: `{ professions = { skinning = true, … }, picksPockets,
--- label }`, `label` naming the gathering professions with their skill ("Skinning 300, Mining 285").
function Tradewright:GetRouteCharacter()
	local character = { professions = {}, picksPockets = select(2, UnitClass("player")) == "ROGUE" }
	local names = {}
	for _, profession in ipairs(self:GetPlayerProfessions()) do
		local gathering = GATHERING_BY_SKILL_LINE[profession.skillLineID]
		if gathering then
			character.professions[gathering] = true
			names[#names + 1] = string.format("%s %d", profession.professionName or gathering, profession.skillLevel or 0)
		end
	end
	if character.picksPockets then
		names[#names + 1] = L["Pick Pocket"]
	end
	character.label = #names > 0 and table.concat(names, ", ") or L["kill loot only"]
	return character
end

-- A trade good's subclass, read without a server round trip; nil for any other item.
local function tradeGoodSubclass(itemID)
	local getInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	if not getInstant then
		return nil
	end
	local _, _, _, _, _, classID, subclassID = getInstant(itemID)
	return classID == TRADE_GOODS_CLASS and subclassID or nil
end

-- What one item counts for, by the farm value rule; each item is priced once per build.
local function itemValues(pe)
	local cut, values = pe:GetAuctionCut(), {}
	return function(itemID)
		values[itemID] = values[itemID] or (pe.FarmLogic.ItemValue(pe:GetFarmItemPrice(itemID), { cut = cut }))
		return values[itemID]
	end
end

local function describeTarget(pe)
	return function(target)
		return pe:DescribeLootSource((target.type == "npc" and "n" or "o") .. target.id)
	end
end

--- Routes for `itemID`, one per zone, best first (see RouteLogic.ItemRoutes). Each route also has
--- `zone` and, once a saved farm ran it (RouteLogic.MatchFarm), `farm`, that farm's table row.
function Tradewright:GetItemRoutes(itemID, onTheWay)
	local routes = RouteLogic.ItemRoutes({
		itemID = itemID, tallies = self:GetLootTallies(), character = self:GetRouteCharacter(), onTheWay = onTheWay,
		valueOf = itemValues(self), subclassOf = tradeGoodSubclass, describe = describeTarget(self),
	})
	local farms = self.GetFarmRows and self:GetFarmRows() or {}
	for _, route in ipairs(routes) do
		route.zone = self:GetMapName(route.mapID) or L["Unknown zone"]
		route.farm = RouteLogic.MatchFarm(route, farms)
		route.farmPerHour = route.farm and route.farm.nowPerHour or nil
		route._rowIdentity = tostring(route.mapID)
	end
	return routes
end

-- ---------- Browsing every mob, node and item ----------

-- A character who can take every kind of loot: the browse lists with Counts for me off.
local ANY_CHARACTER = { professions = { skinning = true, mining = true, herbalism = true }, picksPockets = true }
local POOR_QUALITY = 0

-- `filters = { mapID, countsForMe }` as RouteLogic.BrowseTargets takes them.
local function browseInput(pe, filters)
	local input = {
		tallies = pe:GetLootTallies(), character = filters.countsForMe and pe:GetRouteCharacter() or ANY_CHARACTER,
		valueOf = itemValues(pe), subclassOf = tradeGoodSubclass, describe = describeTarget(pe), mapID = filters.mapID,
		seenNpcs = filters.mapID and pe:GetNpcsSeen(filters.mapID) or nil,
	}
	local dungeon = filters.dungeon
	if dungeon then
		input.keep = function(target) return target.type == "npc" and dungeon.byNpc[target.id] ~= nil end
	end
	return input
end

-- Where a mob was seen but not looted (on the row's zone when it has one), the most seen together
-- and the most different ones seen within ten minutes.
local function addSeen(pe, entry)
	local npcID = entry.target.id
	local places = pe:GetSeenPlaces(npcID)
	entry.seenPlaces = entry.mapID and RouteLogic.PlacesOn(places, entry.mapID) or places
	entry.seenAtOnce = pe:GetSeenAtOnce(npcID, entry.mapID)
	entry.seenInWindow = pe:GetSeenInWindow(npcID, entry.mapID)
end

-- A row for a mob seen but never looted: no loot, worth or rating ("seen"), only where it was seen.
local function seenOnlyEntry(pe, npcID, name, mapID)
	local entry = {
		target = { key = "npc:" .. npcID, type = "npc", id = npcID, parts = {}, perLoot = 0, loots = 0 },
		name = name or pe:GetCreatureName(npcID), kind = "mob", places = {}, loots = 0, perLoot = 0, drops = {}, rating = "seen", seenOnly = true,
	}
	entry.mapID = mapID
	addSeen(pe, entry)
	entry.mapID = entry.mapID or (entry.seenPlaces[1] and entry.seenPlaces[1][1])
	entry.zone = entry.mapID and pe:GetMapName(entry.mapID) or L["Unknown zone"]
	entry._rowIdentity = entry.target.key
	return entry
end

-- Adds the mobs seen on the filters' zone that were never looted anywhere, when mobs are listed and not for a
-- dungeon, where nothing is seen by place. Counts for me does not hide them: it is about loot the
-- character cannot take, and a mob only seen has no loot yet.
local function addSeenOnly(pe, rows, filters)
	if filters.dungeon or (filters.kind and filters.kind ~= "mob") then
		return
	end
	local looted = RouteLogic.LootedNpcs(pe:GetLootTallies())
	for npcID, name in pairs(pe:GetNpcsSeen(filters.mapID)) do
		if not looted[npcID] then
			rows[#rows + 1] = seenOnlyEntry(pe, npcID, name, filters.mapID)
		end
	end
end

-- What a row knows about how many there are: in a dungeon its run figures (`run = { seenPerRun,
-- lootedPerRun, worthPerRun }`), outdoors the most of a mob seen together (`seenAtOnce`).
local function addDensity(pe, entry, dungeon)
	if dungeon then
		local counts = dungeon.byNpc[entry.target.id]
		entry.zone = dungeon.name or entry.zone
		entry.run = {
			seenPerRun = counts.seenPerRun, lootedPerRun = counts.lootedPerRun,
			worthPerRun = math.floor(entry.perLoot * counts.lootedPerRun + 0.5), runs = dungeon.runs,
		}
	elseif entry.kind == "mob" then
		addSeen(pe, entry)
	end
end

-- The zone a row is shown under: its map, else the dungeon its mob was looted in (a dungeon hides
-- where the player stands, so its mobs have no map), else unknown. `dungeonNames` as
-- GetDungeonNamesByNpc gives them.
local function zoneOf(pe, entry, dungeonNames)
	local mapName = entry.mapID and pe:GetMapName(entry.mapID)
	local dungeonName = entry.target.type == "npc" and dungeonNames[entry.target.id]
	return mapName or dungeonName or L["Unknown zone"]
end

--- What kind of item it is for the browse filter: "junk" (grey), "gear" (can be worn), "trade"
--- (trade goods) or "other".
function Tradewright:ItemBrowseType(itemID)
	local info = self:GetItemFilterInfo(itemID)
	if info.quality == POOR_QUALITY then
		return "junk"
	elseif self:IsGearItem(itemID) then
		return "gear"
	end
	return self:GetItemClassID(itemID) == TRADE_GOODS_CLASS and "trade" or "other"
end

--- Every zone a mob or node was looted in, by name: `{ { mapID, name }, … }`.
function Tradewright:GetBrowseZones()
	local zones, seen = {}, {}
	for _, entry in ipairs(RouteLogic.BrowseTargets(browseInput(self, {}))) do
		for _, place in ipairs(entry.places or {}) do
			local name = not seen[place[1]] and self:GetMapName(place[1])
			if name then
				seen[place[1]], zones[#zones + 1] = true, { mapID = place[1], name = name }
			end
		end
	end
	table.sort(zones, function(a, b) return a.name < b.name end)
	return zones
end

--- Every mob and node looted, best worth a loot first (RouteLogic.BrowseTargets), each with its
--- `zone` and density (addDensity). `filters = { mapID, dungeon, countsForMe, kind }`: `mapID`
--- keeps one zone (nil: all), `dungeon` (GetDungeon) one dungeon's mobs, `kind` "mob", "node" or
--- "chest" one kind (nil: all).
function Tradewright:GetBrowseTargets(filters)
	local rows, dungeonNames = {}, self:GetDungeonNamesByNpc()
	for _, entry in ipairs(RouteLogic.BrowseTargets(browseInput(self, filters))) do
		if not filters.kind or entry.kind == filters.kind then
			entry.zone = zoneOf(self, entry, dungeonNames)
			addDensity(self, entry, filters.dungeon)
			entry._rowIdentity = entry.target.key
			rows[#rows + 1] = entry
		end
	end
	addSeenOnly(self, rows, filters)
	return rows
end

-- An item's place as its side pane shows it: zone (the dungeon's name in a dungeon) and seen places.
local function describeItemEntry(pe, entry, dungeon, dungeonNames)
	entry.seenPlaces = entry.kind == "mob" and pe:GetSeenPlaces(entry.target.id) or nil
	entry.zone = dungeon and dungeon.name or zoneOf(pe, entry, dungeonNames)
	entry._rowIdentity = entry.target.key
end

--- Every item looted, by what its best mob or node is worth a loot (RouteLogic.BrowseItems), each
--- with `usual` (its usual price, nil when not known to sell) and `vendor`. `filters` as for
--- GetBrowseTargets, plus `type` ("trade", "gear" or "junk"; nil: all).
function Tradewright:GetBrowseItems(filters)
	local rows, dungeonNames = {}, self:GetDungeonNamesByNpc()
	for _, item in ipairs(RouteLogic.BrowseItems(browseInput(self, filters))) do
		for _, entry in ipairs(item.entries) do
			describeItemEntry(self, entry, filters.dungeon, dungeonNames)
		end
		if not filters.type or self:ItemBrowseType(item.itemID) == filters.type then
			local price = self:GetFarmItemPrice(item.itemID)
			item.usual, item.vendor = price.usual, price.vendor
			item._rowIdentity = tostring(item.itemID)
			rows[#rows + 1] = item
		end
	end
	return rows
end

--- The usual length of a run of the dungeon called `name`, from saved farms run there; nil when
--- no saved farm was.
function Tradewright:DungeonRunSeconds(name)
	for _, farm in ipairs(self.GetFarmRows and self:GetFarmRows() or {}) do
		if farm.instance == name and farm.usualRunSeconds > 0 then
			return farm.usualRunSeconds
		end
	end
	return nil
end

--- A browse row's spots on its zone (`entry.mapID`), where it was looted and where it was seen, as
--- Tradewright:FollowRoute takes them, named after it. With All zones a mob can have places in
--- several; the route follows one zone.
function Tradewright:BrowseEntrySpots(entry)
	local spots = {}
	for _, places in ipairs({ entry.places, entry.seenPlaces or {} }) do
		for _, place in ipairs(RouteLogic.PlacesOn(places, entry.mapID)) do
			spots[#spots + 1] = { mapID = place[1], x = place[2], y = place[3], name = entry.name or L["an unknown creature"] }
		end
	end
	return spots
end

--- The route's spots as Tradewright:FollowRoute takes them: every place of its mobs and nodes, Mobs
--- on the way included, each named after what is there.
function Tradewright:RouteSpots(route)
	local spots = {}
	for _, list in ipairs({ route.entries, route.onTheWay }) do
		for _, entry in ipairs(list) do
			for _, place in ipairs(entry.places) do
				spots[#spots + 1] = { mapID = place[1], x = place[2], y = place[3], name = entry.name or L["an unknown creature"] }
			end
		end
	end
	return spots
end

-- The map a farm's route is followed on: the player's when the route has spots there, else the
-- one with most spots.
local function followedMap(pe, farmRoute)
	local count, best = {}, nil
	for _, spot in ipairs(farmRoute.spots) do
		count[spot[1]] = (count[spot[1]] or 0) + 1
		best = (not best or count[spot[1]] > count[best]) and spot[1] or best
	end
	local here = pe:GetPlayerPlace().mapID
	return count[here] and here or best
end

--- A saved farm's route spots on one map (followedMap) as Tradewright:FollowRoute takes them, each
--- named after a mob or node looted there (from the sightings store).
function Tradewright:FarmRouteSpots(farmRoute)
	local spots, mapID = {}, followedMap(self, farmRoute)
	for _, spot in ipairs(farmRoute.spots) do
		local sourceKey = spot[1] == mapID and next(spot.sources)
		if sourceKey then
			spots[#spots + 1] = { mapID = spot[1], x = spot[2], y = spot[3], name = self:LootSourceName(self:DescribeLootSource(sourceKey)) }
		end
	end
	return spots
end

local function itemNamed(text)
	local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
	local link = getInfo and select(2, getInfo(text))
	return link and tonumber(link:match("item:(%d+)"))
end

-- Names of looted items the client has loaded: `{ [itemID] = name }`. The first call of a session
-- asks the client for the rest, so they are there by the next keystroke; after that nothing is
-- requested, or each keystroke would ask for thousands of items.
local namesRequested = false
local function lootedItemNames(pe)
	local names = {}
	for _, tally in pairs(pe:GetLootTallies()) do
		for itemID in pairs(tally.items) do
			if not names[itemID] then
				local name = pe:GetItemDisplayName(itemID, namesRequested)
				names[itemID] = name ~= pe:ItemNamePlaceholder(itemID) and name or false
			end
		end
	end
	namesRequested = true
	return names
end

--- The item typed in the Routes item field: an item id, an item link, the full name of an item the
--- client knows, or part of the name of an item the player looted. nil when none fits.
function Tradewright:ItemIDFromText(text)
	text = self:Trim(text or "")
	local itemID = tonumber(text) or tonumber(text:match("item:(%d+)"))
	if itemID or text == "" then
		return itemID
	end
	return itemNamed(text) or RouteLogic.BestNameMatch(lootedItemNames(self), text)
end

--- Asks the client for the names of every looted item once, so the Routes item field can match them.
function Tradewright:LoadLootedItemNames()
	if not namesRequested then
		lootedItemNames(self)
	end
end
