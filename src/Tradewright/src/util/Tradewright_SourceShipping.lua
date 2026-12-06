local _, Tradewright = ...

--- Shipping the sightings store. Collected sightings can be built into the data file that ships
--- with the addon (ShipStore, run by scripts/build-source-data.lua). The collector's saved store then
--- drops whatever that file already states (Prune), so nothing is kept twice. No WoW API.
---
--- A fact (a price, a place, a trainer's terms) is the same fact wherever it was seen, so it can be
--- compared. A loot count cannot: the collector's own counts are inside the shipped ones. Counts are
--- therefore kept per epoch; only closed epochs are shipped, and the shipped data notes per collector
--- up to which epoch it holds them (`collected = { [collectorID] = epoch }`).
local SourceLogic = Tradewright.SourceLogic

-- Counts kept per epoch, which ship by being added up: loot tallies, salvage yields, dungeon runs.
local EPOCH_TABLES = { "tallies", "yields", "dungeons" }
local DensityLogic = Tradewright.DensityLogic
local NpcInfoLogic = Tradewright.NpcInfoLogic
local TAUGHT_KINDS = SourceLogic.TAUGHT_KINDS
local addPlaces, mergeFaction, hasPlaceNear = SourceLogic.AddPlaces, SourceLogic.MergeFaction, SourceLogic.HasPlaceNear

--- Closes the current tally epoch so it can be shipped, and starts the next. Returns the epoch that
--- was closed, or nil when it held nothing.
function SourceLogic.Seal(store)
	local empty = true
	for _, name in ipairs(EPOCH_TABLES) do
		empty = empty and not next(store[name][store.epoch] or {})
	end
	if empty then
		return nil
	end
	store.epoch = store.epoch + 1
	return store.epoch - 1
end

-- Ids only: a name-keyed sighting waits until the NPC is met and its id is known.
local function isShippable(npcKey)
	return type(npcKey) == "number"
end

local function shipNpcs(shipped, store)
	for npcKey, npc in pairs(store.npcs) do
		if isShippable(npcKey) then
			local target = shipped.npcs[npcKey] or { places = {} }
			shipped.npcs[npcKey] = target
			target.name, target.faction = npc.name or target.name, mergeFaction(target.faction, npc.faction)
			target.encounter, target.wing = npc.encounter or target.encounter, npc.wing or target.wing
			addPlaces(target.places, npc.places)
			DensityLogic.MergeSeen(target, npc)
			NpcInfoLogic.Ship(shipped, target, store, npc)
		end
	end
	for objectID, object in pairs(store.objects) do
		local target = shipped.objects[objectID] or { places = {} }
		shipped.objects[objectID] = target
		target.name = object.name or target.name
		addPlaces(target.places, object.places)
	end
end

local function shipSold(shipped, store)
	for itemID, sellers in pairs(store.sold) do
		for npcKey, entry in pairs(sellers) do
			if isShippable(npcKey) then
				SourceLogic.RecordSold(shipped, npcKey, { [itemID] = entry })
			end
		end
	end
end

local function shipTaught(shipped, store, kind)
	for skillLineKey, services in pairs(store[kind]) do
		for serviceName, service in pairs(services) do
			for npcKey in pairs(service.npcs) do
				if isShippable(npcKey) then
					SourceLogic.RecordTaught(shipped, kind, npcKey, { [skillLineKey] = { [serviceName] = service } })
				end
			end
		end
	end
end

-- Shipped tallies sit in one bucket; which epoch a count came from no longer matters there.
local SHIPPED_EPOCH = 0

-- Adds one item's count to another. Salvage counts are numbers; loot counts may be
-- `{ held, amount }` (see SourceLogic.ItemCount), and two plain numbers add up the same either way.
local function addItemCount(known, count)
	if type(known) ~= "table" and type(count) ~= "table" then
		return (known or 0) + count
	end
	local knownHeld, knownAmount = SourceLogic.ItemCount(known)
	local held, amount = SourceLogic.ItemCount(count)
	return SourceLogic.SavedItemCount(knownHeld + held, knownAmount + amount)
end

-- Adds one record's counts to the shipped one: numbers add up, and so do tables of counts per item
-- (loot `items`, salvage `items` and `hits`).
local function addCounts(bucket, key, counts)
	local total = bucket[key] or { items = {} }
	bucket[key] = total
	for field, value in pairs(counts) do
		if type(value) == "number" then
			total[field] = (total[field] or 0) + value
		elseif type(value) == "table" then
			total[field] = total[field] or {}
			for itemID, count in pairs(value) do
				total[field][itemID] = addItemCount(total[field][itemID], count)
			end
		end
	end
end

-- Adds the store's closed epochs that are not shipped yet. Returns the last epoch now shipped.
local function shipEpochs(shipped, store, shippedUpTo)
	for _, name in ipairs(EPOCH_TABLES) do
		local bucket = shipped[name][SHIPPED_EPOCH] or {}
		shipped[name][SHIPPED_EPOCH] = bucket
		for epoch, records in pairs(store[name]) do
			if epoch > shippedUpTo and epoch < store.epoch then
				for key, counts in pairs(records) do
					addCounts(bucket, key, counts)
				end
				-- The shipped counts are one sum; their builds are kept as the list they came from.
				NpcInfoLogic.InternBuild(shipped, NpcInfoLogic.BuildOf(store, store.epochBuilds[epoch]))
			end
		end
	end
	return math.max(shippedUpTo, store.epoch - 1)
end

--- Adds a collector's saved store to the data to ship. Facts overwrite what is shipped; loot counts
--- of closed epochs are added once, however often the same store is shipped. Returns `shipped`.
function SourceLogic.ShipStore(shipped, store)
	shipped = SourceLogic.EnsureStore(shipped)
	shipped.collected = shipped.collected or {}
	shipNpcs(shipped, store)
	shipSold(shipped, store)
	for _, kind in ipairs(TAUGHT_KINDS) do
		shipTaught(shipped, store, kind)
	end
	for _, name in ipairs({ "recipeItems", "instances", "encounters" }) do
		for key, value in pairs(store[name]) do
			shipped[name][key] = value
		end
	end
	shipped.collected[store.collectorID] = shipEpochs(shipped, store, shipped.collected[store.collectorID] or 0)
	return shipped
end

-- Removes the entries of `byKey` that have become empty tables.
local function dropEmpty(byKey)
	for key, value in pairs(byKey) do
		if next(value) == nil then
			byKey[key] = nil
		end
	end
end

-- The places of `places` that `known` has none near.
local function placesNotIn(places, known)
	local kept = {}
	for _, place in ipairs(places) do
		if not hasPlaceNear(known, place[1], place[2], place[3]) then
			kept[#kept + 1] = place
		end
	end
	return kept
end

-- Name, boss encounter and wing: each either unset in the saved entry or the shipped one's.
local function sameKnownFacts(npc, known)
	for _, field in ipairs({ "name", "encounter", "wing" }) do
		if npc[field] ~= nil and npc[field] ~= known[field] then
			return false
		end
	end
	return true
end

-- An NPC is dropped once the shipped data says everything the saved entry says.
local function pruneNpcs(store, shipped)
	for npcKey, npc in pairs(store.npcs) do
		local known = shipped.npcs[npcKey]
		if known then
			npc.places = placesNotIn(npc.places, known.places)
			local sameFacts = sameKnownFacts(npc, known)
			local moreSeen = DensityLogic.PruneSeen(npc, known)
			-- Runs at login on saved data of any age: a record it cannot read is kept as it is.
			local ok, moreInfo = pcall(NpcInfoLogic.Prune, store, npc, shipped, known)
			moreInfo = moreInfo or not ok
			if sameFacts and not moreSeen and not moreInfo and not npc.places[1] and mergeFaction(known.faction, npc.faction) == known.faction then
				store.npcs[npcKey] = nil
			end
		end
	end
end

-- A node or chest is its name and places, so it goes once the shipped data has them all.
local function pruneObjects(store, shipped)
	for objectID, object in pairs(store.objects) do
		local known = shipped.objects[objectID]
		if known then
			object.places = placesNotIn(object.places, known.places)
			if not object.places[1] and (object.name == nil or object.name == known.name) then
				store.objects[objectID] = nil
			end
		end
	end
end

local function pruneSold(store, shipped)
	for itemID, sellers in pairs(store.sold) do
		for npcKey, entry in pairs(sellers) do
			local known = shipped.sold[itemID] and shipped.sold[itemID][npcKey]
			if known and known.price == entry.price and known.limited == entry.limited then
				sellers[npcKey] = nil
			end
		end
	end
	dropEmpty(store.sold)
end

-- Same terms, and every trainer of `service` is among the shipped ones.
local function isShippedService(known, service)
	if not known or known.skillRequired ~= service.skillRequired or known.cost ~= service.cost then
		return false
	end
	for npcKey in pairs(service.npcs) do
		if not known.npcs[npcKey] then
			return false
		end
	end
	return true
end

local function pruneTaught(store, shipped, kind)
	for skillLineKey, services in pairs(store[kind]) do
		for serviceName, service in pairs(services) do
			if isShippedService(shipped[kind][skillLineKey] and shipped[kind][skillLineKey][serviceName], service) then
				services[serviceName] = nil
			end
		end
	end
	dropEmpty(store[kind])
end

-- Drops this collector's epochs that the shipped data already holds, and never reuses their numbers.
local function pruneEpochs(store, shipped)
	local shippedUpTo = shipped.collected and shipped.collected[store.collectorID]
	if not shippedUpTo then
		return
	end
	for _, name in ipairs({ "epochBuilds", unpack(EPOCH_TABLES) }) do
		for epoch in pairs(store[name]) do
			if epoch <= shippedUpTo then
				store[name][epoch] = nil
			end
		end
	end
	store.epoch = math.max(store.epoch, shippedUpTo + 1)
end

-- Calls `visit(records, key, objectID, tally)` for every object tally of every epoch.
local function eachObjectTally(store, visit)
	for _, name in ipairs(EPOCH_TABLES) do
		for _, records in pairs(store[name] or {}) do
			for key, tally in pairs(records) do
				local kind, id = SourceLogic.ParseSourceKey(key)
				if kind == "object" and id then
					visit(records, key, id, tally)
				end
			end
		end
	end
end

--- Deletes the objects that never gave anything counted (quest objects, whose quest items are not
--- counted) and their tallies. Safe to run again.
function SourceLogic.DropEmptyObjects(store)
	local gaveSomething = {}
	eachObjectTally(store, function(_, _, id, tally)
		gaveSomething[id] = gaveSomething[id] or (tally.coin or 0) > 0 or next(tally.items or {}) ~= nil
	end)
	eachObjectTally(store, function(records, key, id)
		if not gaveSomething[id] then
			records[key] = nil
			if store.objects then
				store.objects[id] = nil
			end
		end
	end)
end

-- Whether `tally` holds at least all that `part` does.
local function holdsAllOf(tally, part)
	if tally.opened < part.opened or (tally.coin or 0) < (part.coin or 0) then
		return false
	end
	for itemID, count in pairs(part.items or {}) do
		local held, amount = SourceLogic.ItemCount(count)
		local ofHeld, ofAmount = SourceLogic.ItemCount((tally.items or {})[itemID])
		if ofHeld < held or ofAmount < amount then
			return false
		end
	end
	return true
end

-- Takes what `part` counted out of `tally`, which holds all of it.
local function subtractTally(tally, part)
	tally.opened, tally.coin = tally.opened - part.opened, (tally.coin or 0) - (part.coin or 0)
	for itemID, count in pairs(part.items or {}) do
		local held, amount = SourceLogic.ItemCount(count)
		local ofHeld, ofAmount = SourceLogic.ItemCount(tally.items[itemID])
		tally.items[itemID] = ofAmount > amount and SourceLogic.SavedItemCount(ofHeld - held, ofAmount - amount) or nil
	end
	if tally.coin == 0 then
		tally.coin = nil
	end
end

-- Takes the mob's `kill` tally (nil when it has none) out of its gathering `tally` and returns
-- whether real gathering is left.
local function isGatheringLeft(tally, kill)
	if kill and holdsAllOf(tally, kill) then
		subtractTally(tally, kill)
	end
	return tally.opened > 0 and (tally.coin or 0) == 0
end

--- Kill loot used to be counted a second time as gathered from the corpse: takes it out again, which
--- leaves the real skinning. Coin is never gathered, so a tally still holding some cannot be told
--- apart and is deleted. Runs once per store (`gatheringSeparated`).
function SourceLogic.SeparateGathering(store)
	if store.gatheringSeparated then
		return
	end
	for _, bucket in pairs(store.tallies or {}) do
		for sourceKey, tally in pairs(bucket) do
			if sourceKey:sub(1, 1) == "g" and not isGatheringLeft(tally, bucket["n" .. sourceKey:sub(2)]) then
				bucket[sourceKey] = nil
			end
		end
	end
	store.gatheringSeparated = true
end

--- Deletes from a saved `store` everything the `shipped` data already states. Sightings that differ
--- from or add to the shipped data stay. Only the collector whose store the shipped data was built
--- from is pruned (`shipped.collected` names it): any other player's sightings are their own data,
--- which readers weigh against the shipped data (SourceLogic.Strongest), so they are never deleted.
function SourceLogic.Prune(store, shipped)
	if not (shipped.collected and store.collectorID and shipped.collected[store.collectorID]) then
		return
	end
	pruneSold(store, shipped)
	for _, kind in ipairs(TAUGHT_KINDS) do
		pruneTaught(store, shipped, kind)
	end
	-- Plain lookups: an entry goes when the shipped data holds the same value.
	for _, name in ipairs({ "recipeItems", "instances", "encounters" }) do
		for key, value in pairs(store[name]) do
			if shipped[name][key] == value then
				store[name][key] = nil
			end
		end
	end
	pruneNpcs(store, shipped)
	pruneObjects(store, shipped)
	pruneEpochs(store, shipped)
end
