local _, Tradewright = ...

--- Pure helpers for the sightings store: where things come from, as the player has seen it. No WoW API.
---
--- A store holds
---   npcs    = { [npcKey] = { name, faction, places = { { mapID, x, y }, … }, encounter, wing } }
---             `encounter` the game's encounter id when the NPC is a dungeon boss, `wing` the
---             sub-zone of the dungeon it was looted in (the game's text)
---   encounters = { [encounterID] = name }                     the boss fights seen won
---   objects = { [objectID] = { name, places } }                herb nodes, veins, chests
---   sold    = { [itemID] = { [npcKey] = { price, limited, seenAt } } }
---   taught  = { [skillLineKey] = { [recipeName] = { skillRequired, cost, seenAt, npcs = { [npcKey] = true } } } }
---   ranks   = the same shape as taught, for a trainer's rank training
---   recipeItems = { [recipeName] = itemID }                    the item that teaches a recipe
---   tallies = { [epoch] = { [sourceKey] = { opened, coin, items = { [itemID] = count } } } }
---             `opened` loots, `coin` copper over all of them, and per item a count (see ItemCount);
---             a sourceKey inside an instance ends in "@<difficulty>" (see SourceKey)
---   yields  = { [epoch] = { [yieldKey] = { casts, inputs, items } } }   see Tradewright_SalvageLogic.lua
---   dungeons, instances, npcs[npcID].seenAtOnce                 see Tradewright_DensityLogic.lua
---   npcs[npcKey].level, hp, health, profile; profiles, texts, builds   see Tradewright_NpcInfoLogic.lua
---   epochBuilds = { [epoch] = buildIndex }                      the game build each count was made in
---   collectorID, epoch                                         see Seal and Prune
---
--- An `npcKey` is the NPC's id. Sightings from before ids were kept sit under "name:<npc name>" and
--- are taken over by the id the next time that NPC is met.
--- A `sourceKey` says what was looted: "n<npcID>" a kill, "g<npcID>" gathering from a corpse
--- (skinning), "p<npcID>" picking its pocket, "o<objectID>" a node or chest, "f<mapID>" fishing.
---
--- Readers take `stores`, a list in order: the data shipped with the addon, the community's (when the
--- desktop app brought it) and the player's own sightings last. Datasets are never added together or
--- mixed: for each NPC, object, loot source, vendor entry or trainer, a reader picks the one store
--- that knows it best (Strongest) and uses that store's data whole. The community holds the player's
--- own uploads too, so adding it to the own data would count them twice. Shipping and pruning are in
--- Tradewright_SourceShipping.lua.
local SourceLogic = {}
Tradewright.SourceLogic = SourceLogic

-- Places kept per NPC or object on one map, and how close two places are before they count as the
-- same one (a share of the map's width). Together they bound what a much-farmed mob can cost.
SourceLogic.PLACES_PER_MAP = 12
SourceLogic.PLACE_GRID = 0.02
-- Under this many loots a drop chance says nothing and is not shown; under the next it is marked
-- as rough. The website uses the same numbers.
local MIN_LOOTS_FOR_CHANCE = 10
local SURE_LOOTS_FOR_CHANCE = 100

local STORE_TABLES = {
	"npcs", "objects", "sold", "taught", "ranks", "recipeItems", "tallies", "yields", "dungeons", "instances",
	"texts", "builds", "profiles", "epochBuilds", "encounters",
}
SourceLogic.TAUGHT_KINDS = { "taught", "ranks" }
local SOURCE_KIND_BY_PREFIX = { n = "kill", g = "gather", p = "pickpocket", o = "object", f = "fishing" }
local PREFIX_BY_SOURCE_KIND = { kill = "n", gather = "g", pickpocket = "p", object = "o", fishing = "f" }
-- Item classes always tallied in loot, priced or not: gem, reagent, trade goods, recipe.
local TALLIED_CLASS = { [3] = true, [5] = true, [7] = true, [9] = true }
local RECIPE_CLASS = 9
local QUEST_CLASS = 12

-- Which dataset each store is ("shipped", "community" or "own"), kept beside the store so that no
-- saved table carries the label. Weak keys: a store that is dropped takes its label with it.
local datasetOfStore = setmetatable({}, { __mode = "k" })

--- Labels `store` as a dataset: "shipped", "community" or "own". Returns the store.
function SourceLogic.SetDataset(store, dataset)
	datasetOfStore[store] = dataset
	return store
end

--- The dataset `store` was labelled with (SetDataset), or nil.
function SourceLogic.DatasetOf(store)
	return datasetOfStore[store]
end

--- The one store of `stores` that knows an entity best: `strength(store, index)` is a number, or nil
--- when that store does not know the entity. A tie goes to the later store, so with stores in the
--- order shipped, community, own the player's own data wins a tie. Returns `store, strength, index`,
--- or nil when no store knows it.
function SourceLogic.Strongest(stores, strength)
	local best, bestStrength, bestIndex
	for index, store in ipairs(stores) do
		local value = strength(store, index)
		if value and (not bestStrength or value >= bestStrength) then
			best, bestStrength, bestIndex = store, value, index
		end
	end
	return best, bestStrength, bestIndex
end

--- Fills in whatever a store lacks, so readers and writers need no nil checks. Returns the store.
function SourceLogic.EnsureStore(store, collectorID)
	store = store or {}
	for _, name in ipairs(STORE_TABLES) do
		store[name] = store[name] or {}
	end
	store.epoch = store.epoch or 1
	store.collectorID = store.collectorID or collectorID
	return store
end

--- What a GUID stands for: "npc" or "object" and its id; nil for players, pets and items.
function SourceLogic.SourceOfGUID(guid)
	local kind, id = tostring(guid or ""):match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
	if kind == "Creature" or kind == "Vehicle" then
		return "npc", tonumber(id)
	elseif kind == "GameObject" then
		return "object", tonumber(id)
	end
	return nil
end

--- The key loot is tallied under. `difficultyKey` (NpcInfoLogic.DifficultyKey) is given inside
--- instances only, so a heroic or keystone drop is not counted with the normal one.
function SourceLogic.SourceKey(kind, id, difficultyKey)
	local key = PREFIX_BY_SOURCE_KIND[kind] .. tostring(id)
	return difficultyKey and (key .. "@" .. difficultyKey) or key
end

--- "kill", "gather", "pickpocket", "object" or "fishing", the id in the key, and its difficulty key
--- (a number, or a string like "8:12" with a keystone level) or nil.
function SourceLogic.ParseSourceKey(sourceKey)
	local prefix, id, difficulty = tostring(sourceKey):match("^(%a)(%d+)@?([%d:]*)$")
	return SOURCE_KIND_BY_PREFIX[prefix], tonumber(id), tonumber(difficulty) or (difficulty ~= "" and difficulty or nil)
end

--- Whether a looted item is counted: `item = { classID, sellPrice, hasAuctionPrice }`. Crafting
--- items and recipes always are; any other item once it sells to a vendor or at the auction house.
--- Quest items never are.
function SourceLogic.IsTalliedItem(item)
	if item.classID == QUEST_CLASS then
		return false
	end
	return TALLIED_CLASS[item.classID] == true or (tonumber(item.sellPrice) or 0) > 0 or item.hasAuctionPrice == true
end

--- How often a tally saw an item: the loots that held it and the amount over all of them. The count
--- is saved as one number while each loot held exactly one (held = amount, also every count kept
--- before amounts were), else as `{ held, amount }`.
function SourceLogic.ItemCount(count)
	if type(count) == "table" then
		return count.held or 0, count.amount or 0
	end
	return count or 0, count or 0
end

--- The count to save for `held` loots holding `amount` items: see ItemCount.
function SourceLogic.SavedItemCount(held, amount)
	return held == amount and held or { held = held, amount = amount }
end

-- The colon between "Pattern" and the recipe name: a full-width one on Chinese clients, an ASCII one
-- elsewhere (French puts a space before it).
local NAME_COLONS = { "\239\188\154", ":" }

--- The recipe a recipe item teaches, by name: "Pattern: Dusky Belt" gives "Dusky Belt". nil for an
--- item of another class or a name without that form.
function SourceLogic.RecipeNameOfItem(itemName, classID)
	if classID ~= RECIPE_CLASS then
		return nil
	end
	local name = tostring(itemName or "")
	for _, colon in ipairs(NAME_COLONS) do
		local from, to = name:find(colon, 1, true)
		if from and from > 1 then
			local recipeName = name:sub(to + 1):gsub("^%s+", "")
			return recipeName ~= "" and recipeName or nil
		end
	end
	return nil
end

local function gridCell(value)
	return math.floor(value / SourceLogic.PLACE_GRID)
end

--- Whether `places` already has one on the same map within the same grid cell.
function SourceLogic.HasPlaceNear(places, mapID, x, y)
	for _, known in ipairs(places) do
		if known[1] == mapID and gridCell(known[2]) == gridCell(x) and gridCell(known[3]) == gridCell(y) then
			return true
		end
	end
	return false
end

local function placesOnMap(places, mapID)
	local count = 0
	for _, known in ipairs(places) do
		if known[1] == mapID then
			count = count + 1
		end
	end
	return count
end

local function roundToThousandth(value)
	return math.floor(value * 1000 + 0.5) / 1000
end

--- Adds `place = { mapID, x, y }` (named fields) to a list of `{ mapID, x, y }` unless one is
--- already kept nearby or the map is full. Returns whether it was added.
function SourceLogic.AddPlace(places, place)
	local mapID, x, y = place and place.mapID, place and tonumber(place.x), place and tonumber(place.y)
	if not (mapID and x and y) or SourceLogic.HasPlaceNear(places, mapID, x, y) then
		return false
	end
	if placesOnMap(places, mapID) >= SourceLogic.PLACES_PER_MAP then
		return false
	end
	places[#places + 1] = { mapID, roundToThousandth(x), roundToThousandth(y) }
	return true
end

--- Adds each of `more` (a list of `{ mapID, x, y }`) to `places`, as AddPlace does.
function SourceLogic.AddPlaces(places, more)
	for _, known in ipairs(more or {}) do
		SourceLogic.AddPlace(places, { mapID = known[1], x = known[2], y = known[3] })
	end
end
local addPlaces = SourceLogic.AddPlaces

-- Moves byKey[from] to byKey[to]; what is already under `to` stays.
local function rekey(byKey, from, to)
	if byKey[from] ~= nil then
		byKey[to] = byKey[to] or byKey[from]
		byKey[from] = nil
	end
end

-- Hands everything recorded under "name:<name>" to the NPC now known by id.
local function adoptNamedSightings(store, npcID, name)
	local nameKey = "name:" .. name
	local named = store.npcs[nameKey]
	if not named then
		return
	end
	store.npcs[nameKey] = nil
	addPlaces(store.npcs[npcID].places, named.places)
	for _, sellers in pairs(store.sold) do
		rekey(sellers, nameKey, npcID)
	end
	for _, kind in ipairs(SourceLogic.TAUGHT_KINDS) do
		for _, services in pairs(store[kind]) do
			for _, service in pairs(services) do
				rekey(service.npcs, nameKey, npcID)
			end
		end
	end
end

--- Who an NPC deals with, from two sightings: one faction, or "both" once each has met it.
function SourceLogic.MergeFaction(known, seen)
	if known and seen and known ~= seen then
		return "both"
	end
	return known or seen
end
local mergeFaction = SourceLogic.MergeFaction

-- Creates the NPC, or notes that the other faction has met it too.
local function npcSeenBy(store, key, faction)
	local npc = store.npcs[key]
	if not npc then
		npc = { places = {} }
		store.npcs[key] = npc
	end
	npc.faction = mergeFaction(npc.faction, faction)
	return npc
end

--- Records an NPC the player met. `sighting = { npcID, name, faction, place }`: `faction` is the
--- player's ("Horde", "Alliance"), `place = { mapID, x, y }`. An NPC met by both factions is kept
--- as "both". Returns the npcKey, or nil when neither an id nor a name is known.
function SourceLogic.RememberNpc(store, sighting)
	local key = sighting.npcID or (sighting.name and ("name:" .. sighting.name))
	if not key then
		return nil
	end
	local npc = npcSeenBy(store, key, sighting.faction)
	npc.name = sighting.name or npc.name
	if sighting.npcID and sighting.name then
		adoptNamedSightings(store, sighting.npcID, sighting.name)
	end
	SourceLogic.AddPlace(npc.places, sighting.place)
	return key
end

--- Marks the NPCs fought as bosses of a won encounter: `bossNpcIDs` is a set of npc ids.
function SourceLogic.RememberBosses(store, encounterID, encounterName, bossNpcIDs)
	store.encounters[encounterID] = encounterName or store.encounters[encounterID]
	for npcID in pairs(bossNpcIDs) do
		local npc = store.npcs[npcID] or { places = {} }
		store.npcs[npcID] = npc
		npc.encounter = encounterID
	end
end

--- Notes the dungeon wing (sub-zone text) an NPC was met in. An empty text says nothing.
function SourceLogic.RememberWing(store, npcID, wing)
	local npc = store.npcs[npcID]
	if npc and type(wing) == "string" and wing ~= "" then
		npc.wing = wing
	end
end

--- Records a looted node or chest and where it was. `name` is the node's, when the client gave it.
function SourceLogic.RememberObject(store, objectID, place, name)
	local object = store.objects[objectID] or { places = {} }
	store.objects[objectID] = object
	object.name = name or object.name
	SourceLogic.AddPlace(object.places, place)
end

--- Records what a vendor sells. `entries = { [itemID] = { price, limited, seenAt } }`, as
--- VendorLogic.SellerEntries gives them.
function SourceLogic.RecordSold(store, npcKey, entries)
	for itemID, entry in pairs(entries or {}) do
		store.sold[itemID] = store.sold[itemID] or {}
		store.sold[itemID][npcKey] = { price = entry.price, limited = entry.limited, seenAt = entry.seenAt }
	end
end

-- One trainer service seen again: terms from the newer sighting, every trainer kept.
local function mergeService(known, entry, npcKey)
	local service = known or { npcs = {} }
	if not known or (entry.seenAt or 0) >= (known.seenAt or 0) then
		service.skillRequired, service.cost, service.seenAt = entry.skillRequired, entry.cost, entry.seenAt
	end
	service.npcs[npcKey] = true
	return service
end

--- Records what a trainer offers. `kind` is "taught" (recipes) or "ranks" (rank training);
--- `entries = { [skillLineKey] = { [serviceName] = { skillRequired, cost, seenAt } } }`.
function SourceLogic.RecordTaught(store, kind, npcKey, entries)
	for skillLineKey, services in pairs(entries or {}) do
		local stored = store[kind][skillLineKey] or {}
		store[kind][skillLineKey] = stored
		for serviceName, entry in pairs(services) do
			stored[serviceName] = mergeService(stored[serviceName], entry, npcKey)
		end
	end
end

--- Records one opened loot: `sourceKey` was opened once and held `loot = { coin, items = { [itemID] = amount } }`.
function SourceLogic.RecordLoot(store, sourceKey, loot)
	local bucket = store.tallies[store.epoch] or {}
	store.tallies[store.epoch] = bucket
	local tally = bucket[sourceKey] or { opened = 0, items = {} }
	bucket[sourceKey] = tally
	tally.opened = tally.opened + 1
	local coin = math.floor(tonumber(loot and loot.coin) or 0)
	if coin > 0 then
		tally.coin = (tally.coin or 0) + coin
	end
	for itemID, amount in pairs(loot and loot.items or {}) do
		local held, total = SourceLogic.ItemCount(tally.items[itemID])
		tally.items[itemID] = SourceLogic.SavedItemCount(held + 1, total + amount)
	end
end

local function addSlot(loot, slot, quantity)
	if slot.coin then
		loot.coin = loot.coin + quantity
	elseif slot.itemID and slot.tallied then
		loot.items[slot.itemID] = (loot.items[slot.itemID] or 0) + quantity
	end
end

--- Splits one loot window by what it came from; several corpses looted at once share a window.
--- `slots = { { itemID, coin, tallied, sources = { { guid, quantity }, … } } }` as the window lists
--- them: a coin slot has `coin = true` and its quantity is copper. Returns
--- `{ [guid] = { coin, items = { [itemID] = amount } } }` with what each source held of the tallied
--- items; a source that held none still gets an entry, because it was opened.
function SourceLogic.LootBySource(slots)
	local bySource = {}
	for _, slot in ipairs(slots or {}) do
		for _, source in ipairs(slot.sources or {}) do
			local loot = bySource[source.guid] or { coin = 0, items = {} }
			bySource[source.guid] = loot
			addSlot(loot, slot, tonumber(source.quantity) or 1)
		end
	end
	return bySource
end

--- True when a source's loot (as LootBySource gives it) held coin or a counted item. A quest object
--- holds only quest items, so it holds nothing.
function SourceLogic.HoldsAnything(loot)
	return (loot.coin or 0) > 0 or next(loot.items or {}) ~= nil
end

-- How much a store knows of an NPC: 1 for knowing it, plus each place it was looted or seen at.
local function npcStrength(store, npcKey)
	local npc = store.npcs[npcKey]
	return npc and 1 + #(npc.places or {}) + #(npc.seenPlaces or {}) or nil
end

--- The NPC behind `npcKey` as the store that knows it best has it (Strongest by NpcStrength), and
--- that store; nil when no store knows it. The table is the store's own: read it, never change it.
function SourceLogic.StrongestNpc(stores, npcKey)
	local store = SourceLogic.Strongest(stores, function(candidate) return npcStrength(candidate, npcKey) end)
	return store and store.npcs[npcKey], store
end

--- The NPC behind `npcKey`, from the store that knows it best: `{ name, faction, places }`, or nil.
function SourceLogic.Npc(stores, npcKey)
	local npc = SourceLogic.StrongestNpc(stores, npcKey)
	if not npc then
		return nil
	end
	local places = {}
	for index, place in ipairs(npc.places or {}) do
		places[index] = place
	end
	return { name = npc.name, faction = npc.faction, places = places }
end

-- Whether an NPC deals with a player of `faction`. An NPC only ever met by the other faction does not.
local function dealsWith(npc, faction)
	return not (faction and npc.faction) or npc.faction == "both" or npc.faction == faction
end

-- `{ mapID, x, y }` of the first place kept for an NPC, as named fields; empty when none.
local function firstPlace(npc)
	local place = npc.places[1]
	return place and { mapID = place[1], x = place[2], y = place[3] } or {}
end

-- What each vendor asks for `itemID`, one entry per NPC: the most recent sighting of the stores
-- (stores keep no count of how often a vendor was seen), a tie going to the later store.
local function newestSoldEntries(stores, itemID)
	local newest = {}
	for _, store in ipairs(stores) do
		for npcKey in pairs(store.sold[itemID] or {}) do
			if not newest[npcKey] then
				local chosen = SourceLogic.Strongest(stores, function(candidate)
					local entry = candidate.sold[itemID] and candidate.sold[itemID][npcKey]
					return entry and (entry.seenAt or 0)
				end)
				newest[npcKey] = chosen.sold[itemID][npcKey]
			end
		end
	end
	return newest
end

--- Vendors selling `itemID` to a player of `faction`:
--- `{ [npcName] = { price, limited, mapID, x, y, seenAt } }`, the shape VendorLogic.Lookup reads.
function SourceLogic.SellersOf(stores, itemID, faction)
	local sellers = {}
	for npcKey, entry in pairs(newestSoldEntries(stores, itemID)) do
		local npc = SourceLogic.Npc(stores, npcKey)
		if npc and npc.name and dealsWith(npc, faction) then
			local seller = firstPlace(npc)
			seller.price, seller.limited, seller.seenAt = entry.price, entry.limited, entry.seenAt
			-- The web's vendors are keyed by name, so one NPC can be found twice: a real sighting wins.
			local other = sellers[npc.name]
			if not other or (seller.seenAt or 0) > (other.seenAt or 0) then
				sellers[npc.name] = seller
			end
		end
	end
	return sellers
end

-- When `store` last saw each trainer of a skill line: `{ [npcKey] = seenAt }`.
local function trainersSeenAt(store, kind, skillLineKey)
	local seenAt = {}
	for _, service in pairs(store[kind][skillLineKey] or {}) do
		for npcKey in pairs(service.npcs) do
			seenAt[npcKey] = math.max(seenAt[npcKey] or 0, service.seenAt or 0)
		end
	end
	return seenAt
end

-- The store each trainer of a skill line is read from: the one that saw it last (a tie goes to the
-- later store). `{ [npcKey] = store }`.
local function trainerStores(stores, kind, skillLineKey)
	local seenAtByStore, chosen = {}, {}
	for index, store in ipairs(stores) do
		seenAtByStore[index] = trainersSeenAt(store, kind, skillLineKey)
	end
	for _, seenAt in ipairs(seenAtByStore) do
		for npcKey in pairs(seenAt) do
			chosen[npcKey] = chosen[npcKey] or SourceLogic.Strongest(stores, function(_, index) return seenAtByStore[index][npcKey] end)
		end
	end
	return chosen
end

-- Adds one trainer's sighting of a service: the terms of the newest sighting, the trainer when it
-- deals with `faction`.
local function addOffer(offered, serviceName, service, npc, faction)
	local merged = offered[serviceName]
	if not merged or (service.seenAt or 0) >= (merged.seenAt or 0) then
		merged = merged or { trainers = {} }
		offered[serviceName] = merged
		merged.skillRequired, merged.cost, merged.seenAt = service.skillRequired, service.cost, service.seenAt
	end
	if npc and npc.name and dealsWith(npc, faction) then
		merged.trainers[npc.name] = firstPlace(npc)
	end
end

--- What trainers offer for one profession, to a player of `faction`:
--- `{ [serviceName] = { skillRequired, cost, seenAt, trainers = { [npcName] = { mapID, x, y } } } }`.
--- `kind` is "taught" or "ranks". Each trainer's offers come from the one store that saw it last;
--- a service several trainers teach takes the terms of the newest sighting.
function SourceLogic.TaughtOf(stores, kind, skillLineKey, faction)
	local storeOfTrainer = trainerStores(stores, kind, skillLineKey)
	local offered = {}
	for _, store in ipairs(stores) do
		for serviceName, service in pairs(store[kind][skillLineKey] or {}) do
			for npcKey in pairs(service.npcs) do
				if storeOfTrainer[npcKey] == store then
					addOffer(offered, serviceName, service, SourceLogic.Npc(stores, npcKey), faction)
				end
			end
		end
	end
	return offered
end

-- Adds one tally to a merged one.
local function addTally(total, tally)
	total.opened = total.opened + (tally.opened or 0)
	total.coin = total.coin + (tally.coin or 0)
	for itemID, count in pairs(tally.items or {}) do
		local held, amount = SourceLogic.ItemCount(count)
		local item = total.items[itemID] or { held = 0, amount = 0 }
		total.items[itemID] = item
		item.held, item.amount = item.held + held, item.amount + amount
	end
end

-- One store's loot of every source, its epochs and difficulties added up:
-- `{ [sourceKey] = { opened, coin, items } }`. The community's keys carry no difficulty, so with it
-- left in, the same dungeon mob would be one source there and another in the player's own data.
local function storeTallies(store)
	local bySource = {}
	for _, bucket in pairs(store.tallies) do
		for savedKey, tally in pairs(bucket) do
			local sourceKey = savedKey:match("^[^@]+")
			bySource[sourceKey] = bySource[sourceKey] or { opened = 0, coin = 0, items = {} }
			addTally(bySource[sourceKey], tally)
		end
	end
	return bySource
end

--- Every source's loot: `{ [sourceKey] = { opened, coin, items = { [itemID] = { held, amount } },
--- dataset } }`. Per source, the one store that opened it most (a tie goes to the later store, as
--- Strongest), its epochs and difficulties added up; `dataset` names that store (SetDataset).
function SourceLogic.Tallies(stores)
	local bySource = {}
	for _, store in ipairs(stores) do
		for sourceKey, tally in pairs(storeTallies(store)) do
			if not bySource[sourceKey] or tally.opened >= bySource[sourceKey].opened then
				tally.dataset = SourceLogic.DatasetOf(store)
				bySource[sourceKey] = tally
			end
		end
	end
	return bySource
end

--- Every NPC whose pocket was picked, from Tallies: `{ [npcID] = true }`.
function SourceLogic.PickpocketedNpcs(tallies)
	local npcs = {}
	for sourceKey in pairs(tallies) do
		local kind, id = SourceLogic.ParseSourceKey(sourceKey)
		if kind == "pickpocket" then
			npcs[id] = true
		end
	end
	return npcs
end

--- What a source key points at: `{ kind, id, name, places = { { mapID, x, y }, … } }`. Fishing has
--- no name or places: its id is the map.
function SourceLogic.DescribeSource(stores, sourceKey)
	local kind, id = SourceLogic.ParseSourceKey(sourceKey)
	local source = { kind = kind, id = id, places = {} }
	if kind == "kill" or kind == "gather" or kind == "pickpocket" then
		local npc = SourceLogic.Npc(stores, id) or {}
		source.name, source.places = npc.name, npc.places or {}
	elseif kind == "object" then
		local store = SourceLogic.Strongest(stores, function(candidate)
			local object = candidate.objects[id]
			return object and 1 + #(object.places or {})
		end)
		local object = store and store.objects[id]
		if object then
			source.name = object.name
			addPlaces(source.places, object.places)
		end
	end
	return source
end

--- How far a drop chance from this many loots can be trusted: "none" (not shown), "rough" or "sure".
function SourceLogic.ChanceConfidence(loots)
	if loots < MIN_LOOTS_FOR_CHANCE then
		return "none"
	end
	return loots < SURE_LOOTS_FOR_CHANCE and "rough" or "sure"
end

-- Sources with too few loots for a chance come last.
local function byChance(a, b)
	local aKnown = SourceLogic.ChanceConfidence(a.opened) ~= "none"
	local bKnown = SourceLogic.ChanceConfidence(b.opened) ~= "none"
	if aKnown ~= bKnown then
		return aKnown
	elseif a.share ~= b.share then
		return a.share > b.share
	end
	return a.opened > b.opened
end

--- Where `itemID` has been looted, the likeliest source first (those with too few loots last): DescribeSource's fields plus
--- `opened, held, amount, share, dataset`. `share` is the part of the loots opened that held the item, over
--- every loot of that source. Only loots the player opened count: a kill that left an empty corpse,
--- or was looted by someone else, is not known. `tallies` is Tallies(stores) when the caller has it.
function SourceLogic.DropSources(stores, itemID, tallies)
	local sources = {}
	for sourceKey, tally in pairs(tallies or SourceLogic.Tallies(stores)) do
		local item = tally.items[itemID]
		if item and tally.opened > 0 then
			local source = SourceLogic.DescribeSource(stores, sourceKey)
			source.opened, source.held, source.amount, source.dataset = tally.opened, item.held, item.amount, tally.dataset
			source.share = item.held / tally.opened
			sources[#sources + 1] = source
		end
	end
	table.sort(sources, byChance)
	return sources
end

--- Where the recipe item of `recipe = { name, spellID }` comes from, for a player of `faction`:
--- `{ itemID, skillRequired, sellers, drops }` (see SellersOf and DropSources), or nil when the item is
--- not known. The web's vendor data finds it by crafting spell, which works in every language.
function SourceLogic.RecipeSource(stores, recipe, faction, tallies)
	local itemID, skillRequired
	for _, store in ipairs(stores) do
		local fromWeb = store.recipeItemBySpell and store.recipeItemBySpell[recipe.spellID]
		itemID = store.recipeItems[recipe.name] or fromWeb or itemID
	end
	if not itemID then
		return nil
	end
	for _, store in ipairs(stores) do
		skillRequired = store.recipeSkill and store.recipeSkill[itemID] or skillRequired
	end
	return {
		itemID = itemID, skillRequired = skillRequired, sellers = SourceLogic.SellersOf(stores, itemID, faction),
		drops = SourceLogic.DropSources(stores, itemID, tallies),
	}
end

--- Takes over vendor sightings kept before this store existed:
--- `vendorSellers = { [itemID] = { [npcName] = { price, limited, mapID, x, y, seenAt } } }`.
function SourceLogic.MoveVendorSellers(store, vendorSellers)
	for itemID, sellers in pairs(vendorSellers or {}) do
		for npcName, entry in pairs(sellers) do
			local npcKey = SourceLogic.RememberNpc(store, { name = npcName, place = entry })
			SourceLogic.RecordSold(store, npcKey, { [itemID] = entry })
		end
	end
end

--- Takes over one character's trainer sightings kept before this store existed:
--- `entries = { [skillLineKey] = { [serviceName] = { skillRequired, cost, seenAt, trainers = { [npcName] = place } } } }`,
--- seen by a character of `faction`. `kind` is "taught" or "ranks".
function SourceLogic.MoveTrainerEntries(store, kind, entries, faction)
	for skillLineKey, services in pairs(entries or {}) do
		for serviceName, entry in pairs(services) do
			for npcName, place in pairs(entry.trainers or {}) do
				local npcKey = SourceLogic.RememberNpc(store, { name = npcName, faction = faction, place = place })
				SourceLogic.RecordTaught(store, kind, npcKey, { [skillLineKey] = { [serviceName] = entry } })
			end
		end
	end
end

return SourceLogic
