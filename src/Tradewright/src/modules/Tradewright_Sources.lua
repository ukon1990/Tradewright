local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The sightings store: which NPC sells or teaches what, what was looted from where, and where all of
-- that is. It grows from windows the player opens (vendor, trainer, loot) and is read together with
-- the data shipped in Tradewright_SourceData.lua. The rules live in Tradewright_SourceLogic.lua.
-- Nothing here acts for the player; it only writes down what a window showed.

local SourceLogic = Tradewright.SourceLogic
local SalvageLogic = Tradewright.SalvageLogic
local DensityLogic = Tradewright.DensityLogic
local NpcInfoLogic = Tradewright.NpcInfoLogic

local shippedStore = SourceLogic.SetDataset(SourceLogic.EnsureStore(Tradewright.SOURCE_DATA), "shipped")
-- Yields looked up on the web, for this game client; counted outcomes replace them as they grow.
local researchedYields = Tradewright.SALVAGE_DATA[Tradewright.IS_RETAIL and "retail" or "forever"]

-- Tells this player's loot counts apart from other collectors' once data is shipped.
local function newCollectorID()
	return string.format("%08x%04x", time(), math.random(0, 0xffff))
end

-- Only call from an event or later: saved variables are not loaded while the addon's files run.
-- The store is completed on first use each session, so one saved by an earlier version gets the
-- tables added since (EnsureStore keeps what is there, including the collector id). Its dataset
-- label lives outside the saved table (SourceLogic.SetDataset).
local savedStoreReady = false
local function savedStore()
	if not savedStoreReady then
		TradewrightSourcesDB = SourceLogic.SetDataset(SourceLogic.EnsureStore(TradewrightSourcesDB, newCollectorID()), "own")
		savedStoreReady = true
	end
	return TradewrightSourcesDB
end

-- Sightings of all players from the website (Tradewright_Data), read between the shipped ones and the
-- player's own. Looked up on first use: the data addon may load after this file. False when there is none.
local communityStore
local function community()
	if communityStore == nil then
		local sightings = Tradewright.GetCommunitySightings and Tradewright:GetCommunitySightings()
		if sightings then
			-- Players on earlier versions uploaded kill loot as gathered too.
			SourceLogic.SeparateGathering(sightings)
		end
		communityStore = sightings and SourceLogic.SetDataset(SourceLogic.EnsureStore(sightings), "community") or false
	end
	return communityStore or nil
end

-- Vendors looked up on the web (Forever only): the weakest store, for vendors nobody has met yet.
local webStore = Tradewright.IS_FOREVER and Tradewright.VENDOR_DATA
	and SourceLogic.SetDataset(SourceLogic.EnsureStore(Tradewright.VENDOR_DATA), "shipped")

-- Web, shipped, community, own: the order SourceLogic.Strongest breaks ties by, so the player's own wins one.
local function stores()
	local all = {}
	for _, store in ipairs({ webStore or false, shippedStore, community() or false, savedStore() }) do
		all[#all + 1] = store or nil
	end
	return all
end

-- Every source's loot from the store that opened it most (SourceLogic.Tallies), kept until the
-- next loot: tooltips ask often.
local mergedTallies
local function tallies()
	mergedTallies = mergedTallies or SourceLogic.Tallies(stores())
	return mergedTallies
end

-- ---------- Creature names the client knows ----------

-- Inside instances the client keeps a unit's name secret, so a dungeon mob is looted without one.
-- Its id is known from the loot, and a tooltip for a creature link built from that id names it once
-- the client has the creature cached, which it does after meeting it. The cache fills from the
-- server: a first look can come back empty and a later one find the name. A failed look is tried
-- again after a while, not on every redraw.
local NAME_RETRY_SECONDS = 30
local creatureNames = {}
local nameTriedAt = {}

-- A tooltip line holds no name while the client still waits for the server.
local function isWaitingText(text)
	return text == RETRIEVING_DATA or text == RETRIEVING_ITEM_INFO
end

-- The first tooltip line of the creature link, or nil. Every step may be missing, empty or secret.
local function readCreatureName(npcID)
	local data = C_TooltipInfo.GetHyperlink(string.format("unit:Creature-0-0-0-0-%d-0000000000", npcID))
	local line = type(data) == "table" and not Tradewright:IsSecret(data.lines) and type(data.lines) == "table"
		and data.lines[1]
	local text = type(line) == "table" and line.leftText
	if Tradewright:IsSecret(text) or type(text) ~= "string" or text == "" or isWaitingText(text) then
		return nil
	end
	return text
end

-- Puts a found name onto the saved NPC looted without one, so the saved data names it on its own.
local function saveCreatureName(npcID, name)
	local npc = name and savedStore().npcs[npcID]
	if npc and not npc.name then
		npc.name = name
	end
end

--- The name the client knows for creature `npcID`, or nil when it has none (yet) or the client
--- lacks the lookup. Never raises: a lookup that fails counts as no name.
function Tradewright:GetCreatureName(npcID)
	if type(npcID) ~= "number" or not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then
		return nil
	end
	if creatureNames[npcID] then
		return creatureNames[npcID]
	end
	local now = self:Now()
	if nameTriedAt[npcID] and now - nameTriedAt[npcID] < NAME_RETRY_SECONDS then
		return nil
	end
	nameTriedAt[npcID] = now
	local ok, name = pcall(readCreatureName, npcID)
	creatureNames[npcID] = ok and name or nil
	saveCreatureName(npcID, creatureNames[npcID])
	return creatureNames[npcID]
end

local NPC_SOURCE_KINDS = { kill = true, gather = true, pickpocket = true }

-- A creature source looted without its name (in a dungeon) gets the one the client knows.
local function nameCreatureSource(pe, source)
	if not source.name and NPC_SOURCE_KINDS[source.kind] then
		source.name = pe:GetCreatureName(source.id)
	end
	return source
end

--- What one `input` gives on average when disenchanted, prospected or milled, from the player's own,
--- the community's or the shipped outcomes, or researched tables: see SalvageLogic.Yield.
function Tradewright:GetSalvageYield(action, input)
	local sources = { own = savedStore(), community = community(), shipped = shippedStore, researched = researchedYields }
	return SalvageLogic.Yield(sources, action, input)
end

--- Which ore or herbs `itemID` has been seen to come from when prospected or milled: see
--- SalvageLogic.SourcesOf.
function Tradewright:GetSalvageSources(itemID)
	return SalvageLogic.SourcesOf(stores(), itemID)
end

--- Writes down what a salvage cast gave: see SalvageLogic.RecordOutcome for `outcome`.
function Tradewright:RecordSalvageOutcome(action, outcome)
	SalvageLogic.RecordOutcome(savedStore(), action, outcome)
end

local function playerFaction()
	return UnitFactionGroup and UnitFactionGroup("player") or nil
end

--- Where the player stands: `{ zone, mapID, x, y }`.
function Tradewright:GetPlayerPlace()
	local place = { zone = GetRealZoneText and GetRealZoneText() or nil }
	local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local position = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
	if position then
		place.mapID = mapID
		place.x, place.y = position:GetXY()
	end
	return place
end

function Tradewright:GetMapName(mapID)
	local map = mapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	return map and map.name or nil
end

--- The item's class (Enum.ItemClass), read without a server round trip; nil when the client lacks the call.
function Tradewright:GetItemClassID(itemID)
	local getItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	if not (itemID and getItemInfoInstant) then
		return nil
	end
	return (select(6, getItemInfoInstant(itemID)))
end

-- Stored places carry a map, not its name.
local function nameZones(pe, placesByName)
	for _, place in pairs(placesByName) do
		place.zone = pe:GetMapName(place.mapID)
	end
	return placesByName
end

--- Records the NPC whose window is open, with where the player stands. Returns its npcKey, or nil
--- when the client names no NPC.
function Tradewright:RememberOpenNpc()
	local guid, name = UnitGUID and UnitGUID("npc"), UnitName and UnitName("npc")
	-- Secret inside instances: an NPC there is remembered without what the client hides.
	local kind, id = SourceLogic.SourceOfGUID(not self:IsSecret(guid) and guid or nil)
	return SourceLogic.RememberNpc(savedStore(), {
		npcID = kind == "npc" and id or nil, name = not self:IsSecret(name) and name or nil,
		faction = playerFaction(), place = self:GetPlayerPlace(),
	})
end

--- Records what the open vendor sells. `entries` as VendorLogic.SellerEntries gives them.
function Tradewright:RecordVendorSighting(entries)
	local npcKey = self:RememberOpenNpc()
	if npcKey then
		SourceLogic.RecordSold(savedStore(), npcKey, entries)
	end
end

--- Records what the open trainer offers: `recipes` and `ranks` as LevelingRouteLogic.TrainerEntries
--- gives them.
function Tradewright:RecordTrainerSighting(recipes, ranks)
	local npcKey = self:RememberOpenNpc()
	if npcKey then
		SourceLogic.RecordTaught(savedStore(), "taught", npcKey, recipes)
		SourceLogic.RecordTaught(savedStore(), "ranks", npcKey, ranks)
	end
end

--- Records that `itemID` is the item teaching a recipe, when its name and class say so.
function Tradewright:RecordRecipeItem(itemID, itemName, classID)
	local recipeName = SourceLogic.RecipeNameOfItem(itemName, classID)
	if itemID and recipeName then
		savedStore().recipeItems[recipeName] = itemID
	end
end

-- The dungeon wing the player is in: the sub-zone text inside an instance, else nil.
local function wingHere(pe)
	if not (IsInInstance and IsInInstance() and GetSubZoneText) then
		return nil
	end
	local wing = GetSubZoneText()
	return not pe:IsSecret(wing) and wing or nil
end

-- A pulled creature belongs where it was first seen (MobDensity), not where it died at `place`.
local function rememberLootedNpc(pe, store, source, place)
	place = pe.FirstSeenPlaceOf and pe:FirstSeenPlaceOf(source.guid) or place
	nameCreatureSource(pe, source)
	SourceLogic.RememberNpc(store, { npcID = source.id, name = source.name, place = place })
	SourceLogic.RememberWing(store, source.id, wingHere(pe))
end

--- Marks the NPCs fought as bosses of a won encounter (SourceLogic.RememberBosses).
function Tradewright:RecordBosses(encounterID, encounterName, bossNpcIDs)
	SourceLogic.RememberBosses(savedStore(), encounterID, encounterName, bossNpcIDs)
end

--- Records one opened loot. `source = { kind, id, guid, name, loot }`: `kind` is "kill", "gather",
--- "pickpocket", "object" or "fishing"; `name` is the creature's or node's when the client gave it;
--- `loot` as SourceLogic.RecordLoot takes it; `guid` the creature's, when known.
function Tradewright:RecordLootSighting(source)
	local store, place = savedStore(), self:GetPlayerPlace()
	if source.kind == "object" then
		SourceLogic.RememberObject(store, source.id, place, source.name)
	elseif source.kind ~= "fishing" then
		rememberLootedNpc(self, store, source, place)
	end
	local difficulty = source.kind ~= "fishing" and self.GetDifficultyKey and self:GetDifficultyKey() or nil
	local sourceKey = SourceLogic.SourceKey(source.kind, source.id, difficulty)
	SourceLogic.RecordLoot(store, sourceKey, source.loot)
	mergedTallies = nil
	-- The farm run and the route being followed (other modules, which may be switched off).
	if self.NoteFarmLoot then
		self:NoteFarmLoot(sourceKey, place)
	end
	if self.NoteRouteLoot then
		self:NoteRouteLoot(place)
	end
	if source.kind == "kill" and self.NoteDungeonLoot then
		self:NoteDungeonLoot(source.id)
	end
end

--- Vendors seen selling `itemID` to this character's faction:
--- `{ [npcName] = { price, limited, zone, mapID, x, y, seenAt } }`.
function Tradewright:GetSellers(itemID)
	return nameZones(self, SourceLogic.SellersOf(stores(), itemID, playerFaction()))
end

--- What trainers have been seen to offer for a profession, to this character's faction:
--- `{ [serviceName] = { skillRequired, cost, seenAt, trainers = { [npcName] = { zone, mapID, x, y } } } }`.
--- `kind` is "taught" (recipes) or "ranks" (rank training).
function Tradewright:GetTrainerOffers(kind, skillLineID)
	local offers = SourceLogic.TaughtOf(stores(), kind, tostring(skillLineID), playerFaction())
	for _, offer in pairs(offers) do
		nameZones(self, offer.trainers)
	end
	return offers
end

--- Where `itemID` has been looted, the likeliest source first; see SourceLogic.DropSources.
function Tradewright:GetDropSources(itemID)
	local sources = SourceLogic.DropSources(stores(), tonumber(itemID), tallies())
	for _, source in ipairs(sources) do
		nameCreatureSource(self, source)
	end
	return sources
end

-- ---------- What an NPC is (see Tradewright_NpcInfoLogic.lua) ----------

--- What the dataset that knows an NPC best says of it: NpcInfoLogic.Details, or nil.
function Tradewright:GetNpcDetails(npcID)
	return NpcInfoLogic.Details(stores(), npcID)
end

--- What the player's own sightings say of an NPC: NpcInfoLogic.Details, or nil. Readings are
--- compared with these, so the own data keeps growing where other datasets know the NPC already.
function Tradewright:GetOwnNpcDetails(npcID)
	return NpcInfoLogic.Details({ savedStore() }, npcID)
end

--- Writes what a reading of an NPC adds (NpcInfoLogic.Merge for `reading`; `faction` is filled in
--- here). `known` is GetOwnNpcDetails when the caller has it. Returns whether anything was written.
function Tradewright:RecordNpcReading(npcID, name, reading, known)
	reading.faction = playerFaction()
	local store = savedStore()
	if not store.npcs[npcID] then
		-- Without a faction: seeing an NPC is not dealing with it (see SourceLogic.SellersOf).
		SourceLogic.RememberNpc(store, { npcID = npcID, name = name })
	end
	local npc = store.npcs[npcID]
	return NpcInfoLogic.Merge(store, npc, reading, known or self:GetOwnNpcDetails(npcID))
end

-- Loot counts are kept per game build: a new build closes the open count, so each count belongs
-- to one build (`epochBuilds`), as the companion website needs.
local function stampEpochBuild(store)
	local ok, version, build = pcall(GetBuildInfo)
	local buildIndex = ok and NpcInfoLogic.InternBuild(store, tonumber(build), type(version) == "string" and version or nil)
	if not buildIndex then
		return
	end
	local stamped = store.epochBuilds[store.epoch]
	if stamped and stamped ~= buildIndex then
		SourceLogic.Seal(store)
	end
	store.epochBuilds[store.epoch] = buildIndex
end

-- ---------- How many mobs the player meets (see Tradewright_DensityLogic.lua) ----------

--- Notes that `count` of an NPC were seen together on `mapID`. Only a new most over the player's
--- own data is written: other datasets never stop the own data from growing.
function Tradewright:RecordSeenAtOnce(npcID, mapID, count)
	return DensityLogic.RecordSeenAtOnce(savedStore(), npcID, mapID, count)
end

--- The most of an NPC seen together on `mapID` (any map when nil), or nil.
function Tradewright:GetSeenAtOnce(npcID, mapID)
	return DensityLogic.SeenAtOnce(stores(), npcID, mapID)
end

--- Notes where the player stood when an NPC came into view (`place = { mapID, x, y }`), unless the
--- player's own data already has a place near it for that NPC, seen or looted. Returns whether it
--- was written.
function Tradewright:RecordSeenPlace(npcID, name, place)
	local own = { savedStore() }
	local npc = SourceLogic.Npc(own, npcID)
	local near = SourceLogic.HasPlaceNear(DensityLogic.SeenPlaces(own, npcID), place.mapID, place.x, place.y)
		or (npc ~= nil and SourceLogic.HasPlaceNear(npc.places, place.mapID, place.x, place.y))
	return not near and DensityLogic.RecordSeenPlace(savedStore(), npcID, name, place)
end

--- Notes that `count` different ones of an NPC were seen on `mapID` within the window; only a new
--- most over the player's own data is written.
function Tradewright:RecordSeenInWindow(npcID, mapID, count)
	return DensityLogic.RecordSeenInWindow(savedStore(), npcID, mapID, count)
end

--- The most different ones of an NPC seen on `mapID` (any map when nil) within the window, or nil.
function Tradewright:GetSeenInWindow(npcID, mapID)
	return DensityLogic.SeenInWindow(stores(), npcID, mapID)
end

--- Where an NPC was seen but not looted: `{ { mapID, x, y }, … }`.
function Tradewright:GetSeenPlaces(npcID)
	return DensityLogic.SeenPlaces(stores(), npcID)
end

--- Every NPC seen on `mapID` (any map when nil): `{ [npcID] = name or false }`.
function Tradewright:GetNpcsSeen(mapID)
	return DensityLogic.NpcsSeen(stores(), mapID)
end

--- The dungeon run in progress or last left, `{ instanceID, leftAt, seen = { [guid] = true } }`,
--- kept in the saved store so a /reload inside the dungeon goes on with it. nil before the first.
function Tradewright:GetDungeonRun()
	return savedStore().run
end

function Tradewright:SetDungeonRun(run)
	savedStore().run = run
end

function Tradewright:RecordDungeonRunStart(instanceID, name)
	DensityLogic.RecordRunStart(savedStore(), instanceID, name)
end

function Tradewright:RecordDungeonSeen(instanceID, npcID)
	DensityLogic.RecordSeen(savedStore(), instanceID, npcID)
end

function Tradewright:RecordDungeonLooted(instanceID, npcID)
	DensityLogic.RecordLooted(savedStore(), instanceID, npcID)
end

--- One dungeon's runs and mobs a run (DensityLogic.Dungeon), or nil when never run.
function Tradewright:GetDungeon(instanceID)
	return DensityLogic.Dungeon(stores(), instanceID)
end

--- Every dungeon run: `{ { instanceID, name }, … }` by name.
function Tradewright:GetDungeons()
	return DensityLogic.Dungeons(stores())
end

--- Whether `itemID` has been looted from anything.
function Tradewright:WasLooted(itemID)
	for _, tally in pairs(tallies()) do
		if tally.items[itemID] then
			return true
		end
	end
	return false
end

--- Every source's loot, each from the dataset that opened it most; see SourceLogic.Tallies.
--- Read only: the same table is handed out until the next loot.
function Tradewright:GetLootTallies()
	return tallies()
end

-- ---------- Pick Pocket ----------

-- The game's creature type id for humanoids, the ones Pick Pocket works on.
local HUMANOID_TYPE = 7
local pickedNpcs, pickedFrom
-- Creatures whose pocket was picked this session; a creature's pocket can be picked once.
local pickedGuids, pickedCount = {}, 0
local MAX_PICKED_GUIDS = 2000

--- Whether Pick Pocket works on the NPC as far as known: its pocket was picked before, or it is a
--- humanoid. `creatureType` is the type id of the unit in view, when there is one; `npcID` may be
--- nil when the client keeps the unit's guid secret.
function Tradewright:IsPickpocketable(npcID, creatureType)
	if not npcID then
		return creatureType == HUMANOID_TYPE
	end
	local current = tallies()
	if pickedFrom ~= current then
		pickedNpcs, pickedFrom = SourceLogic.PickpocketedNpcs(current), current
	end
	if pickedNpcs[npcID] then
		return true
	end
	return (creatureType or (self:GetNpcDetails(npcID) or {}).type) == HUMANOID_TYPE
end

function Tradewright:MarkPocketPicked(guid)
	if pickedCount >= MAX_PICKED_GUIDS then
		pickedGuids, pickedCount = {}, 0
	end
	pickedGuids[guid], pickedCount = true, pickedCount + 1
	if self.OnPocketPicked then
		self:OnPocketPicked(guid)
	end
end

function Tradewright:WasPocketPicked(guid)
	return pickedGuids[guid] == true
end

--- The dungeon each NPC was looted in, by name: `{ [npcID] = dungeonName }`. Inside instances the
--- client hides where the player stands, so a dungeon mob has no zone but this one.
function Tradewright:GetDungeonNamesByNpc()
	local all, names = stores(), {}
	for npcID, instanceID in pairs(DensityLogic.DungeonByNpc(all)) do
		names[npcID] = DensityLogic.DungeonName(all, instanceID)
	end
	return names
end

--- What a loot source key points at: `{ kind, id, name, places }`; see SourceLogic.DescribeSource.
function Tradewright:DescribeLootSource(sourceKey)
	return nameCreatureSource(self, SourceLogic.DescribeSource(stores(), sourceKey))
end

--- Where the item that teaches a recipe comes from: `{ itemID, skillRequired, sellers, drops }`, or nil
--- when no vendor or loot is known to have it. `spellID` is the recipe's crafting spell.
function Tradewright:GetRecipeSource(recipeName, spellID)
	local source = SourceLogic.RecipeSource(stores(), { name = recipeName, spellID = spellID }, playerFaction(), tallies())
	if source then
		nameZones(self, source.sellers)
	end
	return source
end

-- Vendor and trainer sightings were kept by NPC name in two other places before this store existed.
-- Whatever is still there is taken over once; the profession and auction modules may be switched
-- off, in which case their part waits until they are loaded again.
local function moveEarlierSightings(pe)
	local store = savedStore()
	if TradewrightAuctionDB and TradewrightAuctionDB.vendorSellers then
		SourceLogic.MoveVendorSellers(store, TradewrightAuctionDB.vendorSellers)
		TradewrightAuctionDB.vendorSellers = nil
	end
	for _, characterData in pairs(pe.db and pe.db.characters or {}) do
		local faction = characterData.meta and characterData.meta.faction
		SourceLogic.MoveTrainerEntries(store, "taught", characterData.trainerRecipes, faction)
		SourceLogic.MoveTrainerEntries(store, "ranks", characterData.trainerRanks, faction)
		characterData.trainerRecipes, characterData.trainerRanks = nil, nil
	end
end

local function countKeys(byKey)
	local count = 0
	for _ in pairs(byKey) do
		count = count + 1
	end
	return count
end

local function countNpcsWith(store, field)
	local count = 0
	for _, npc in pairs(store.npcs) do
		count = count + (npc[field] and 1 or 0)
	end
	return count
end

--- `/tradewright sources`: how much has been collected. `/tradewright sources seal` closes the loot
--- counts collected so far, so scripts/build-source-data.mjs can build them into the shipped data.
function Tradewright:HandleSourcesSlash(rest)
	local store = savedStore()
	if string.lower(rest or "") ~= "seal" then
		self:PrintMessage(string.format(L["Own sightings: %d NPCs, %d items sold by vendors, %d loot sources in the open count."],
			countKeys(store.npcs), countKeys(store.sold), countKeys(store.tallies[store.epoch] or {})))
		self:PrintMessage(string.format(L["Disenchanting, prospecting and milling: %d kinds of item with counted outcomes in the open count."],
			countKeys(store.yields[store.epoch] or {})))
		self:PrintMessage(string.format(L["Mobs seen: %d with places where they came into view, %d with a seen count."],
			countNpcsWith(store, "seenPlaces"), countNpcsWith(store, "seenInWindow")))
		return
	end
	if SourceLogic.Seal(store) then
		self:PrintMessage(L["Loot counts so far are closed. Log out or /reload so they are written, then run: npm run sources:build"])
	else
		self:PrintMessage(L["No loot counted since the last seal."])
	end
end

--- Looks up a name for every saved NPC kept without one (looted in a dungeon); GetCreatureName saves
--- each name it finds. Returns how many are still unnamed.
function Tradewright:NameUnnamedNpcs()
	local unnamed = 0
	for npcKey, npc in pairs(savedStore().npcs) do
		if type(npcKey) == "number" and not npc.name and not self:GetCreatureName(npcKey) then
			unnamed = unnamed + 1
		end
	end
	return unnamed
end

-- The client asks the server for creatures it has not cached, so a first pass can miss names that a
-- second one, after the retry wait, finds.
local NAME_PASS_DELAYS = { 5, 5 + NAME_RETRY_SECONDS + 5 }

local function nameUnnamedNpcsSoon()
	if not (C_Timer and C_Timer.After) then
		return
	end
	for _, delay in ipairs(NAME_PASS_DELAYS) do
		C_Timer.After(delay, function() Tradewright:RunQuietly("Sources", Tradewright.NameUnnamedNpcs, Tradewright) end)
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
	Tradewright:InitDB()
	moveEarlierSightings(Tradewright)
	-- Whatever the shipped data already states need not be saved a second time; Prune does this only
	-- for the collector the shipped data was built from.
	SourceLogic.Prune(savedStore(), shippedStore)
	nameUnnamedNpcsSoon()
	-- Not needed for anything the player does: a failure costs only this session's build stamp.
	local ok, err = pcall(stampEpochBuild, savedStore())
	if not ok then
		Tradewright:DebugLog("Sources", "build stamp failed: " .. tostring(err))
	end
end)
