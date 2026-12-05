local _, Tradewright = ...

--- Pure helpers for how many mobs the player meets, kept in the sightings store (see
--- Tradewright_SourceLogic.lua). No WoW API.
---
---   npcs[npcID].seenAtOnce   = { [mapID] = the most of that mob seen together there }
---   npcs[npcID].seenInWindow = { [mapID] = the most different ones seen there within ten minutes }
---   npcs[npcID].seenPlaces   = { { mapID, x, y }, … }   where the player stood when it came into view
---   dungeons  = { [epoch] = { [instanceID] = { runs, seen = { [npcID] = mobs met },
---                                                    looted = { [npcID] = mobs looted } } } }
---   instances = { [instanceID] = name }
---
--- Seen at once is a fact (the larger count wins when shipping). Dungeon counts add up, so they are
--- kept per epoch and ship like loot counts (Tradewright_SourceShipping.lua).
--- Readers never add stores together: an NPC's seen data comes from the store that knows the NPC
--- best (SourceLogic.StrongestNpc), a dungeon's counts from the store with the most runs of it.
--- Neither is a spawn count: the game does not tell how many of a mob there are, or when they respawn.
local DensityLogic = {}
Tradewright.DensityLogic = DensityLogic

local SourceLogic = Tradewright.SourceLogic

-- Leaving a dungeon and coming back within this many seconds (a wipe, a repair run) is the same run.
DensityLogic.RUN_CONTINUE_SEC = 600

-- ---------- Seen at once, outside instances ----------

--- How many of each NPC are on screen: `npcByUnit = { [nameplate unit] = npcID }` gives
--- `{ [npcID] = count }`.
function DensityLogic.CountByNpc(npcByUnit)
	local counts = {}
	for _, npcID in pairs(npcByUnit) do
		counts[npcID] = (counts[npcID] or 0) + 1
	end
	return counts
end

-- Counts kept per map where only the largest matters: the most seen together (seenAtOnce) and the
-- most different ones seen within SEEN_WINDOW_SEC (seenInWindow).
local MOST_COUNTS = { "seenAtOnce", "seenInWindow" }

local function npcOf(store, npcID)
	local npc = store.npcs[npcID] or { places = {} }
	store.npcs[npcID] = npc
	return npc
end

-- Writes `count` under `npc[field][mapID]` when larger than kept. Returns whether it was.
local function recordMost(store, npcID, field, mapID, count)
	local npc = npcOf(store, npcID)
	npc[field] = npc[field] or {}
	if count <= (npc[field][mapID] or 0) then
		return false
	end
	npc[field][mapID] = count
	return true
end

-- The largest `field` count of an NPC on `mapID` (any map when nil), from the store that knows the
-- NPC best; nil when never.
local function most(stores, npcID, field, mapID)
	local largest
	local npc = SourceLogic.StrongestNpc(stores, npcID)
	for seenOn, count in pairs(npc and npc[field] or {}) do
		if (mapID == nil or seenOn == mapID) and count > (largest or 0) then
			largest = count
		end
	end
	return largest
end

--- Notes that `count` of an NPC were seen together on `mapID`. Only a larger count than kept is
--- written. Returns whether it was.
function DensityLogic.RecordSeenAtOnce(store, npcID, mapID, count)
	return recordMost(store, npcID, "seenAtOnce", mapID, count)
end

--- The most of an NPC seen together on `mapID` (on any map when nil) over `stores`; nil when never.
function DensityLogic.SeenAtOnce(stores, npcID, mapID)
	return most(stores, npcID, "seenAtOnce", mapID)
end

-- ---------- Seen places and different ones seen ----------

-- A respawn has a new guid, so within this window different guids are about the mobs that are there.
DensityLogic.SEEN_WINDOW_SEC = 600

--- Notes `guid` seen at `now` in `sightings = { [guid] = when seen }` (one mob and map), forgets
--- those seen more than SEEN_WINDOW_SEC ago, and returns how many different ones are left.
function DensityLogic.CountInWindow(sightings, guid, now)
	sightings[guid] = now
	local count = 0
	for seenGUID, at in pairs(sightings) do
		if now - at > DensityLogic.SEEN_WINDOW_SEC then
			sightings[seenGUID] = nil
		else
			count = count + 1
		end
	end
	return count
end

--- Notes that `count` different ones of an NPC were seen on `mapID` within the window; only a new
--- most is written. Returns whether it was.
function DensityLogic.RecordSeenInWindow(store, npcID, mapID, count)
	return recordMost(store, npcID, "seenInWindow", mapID, count)
end

--- The most different ones of an NPC seen on `mapID` (any map when nil) within the window; nil when never.
function DensityLogic.SeenInWindow(stores, npcID, mapID)
	return most(stores, npcID, "seenInWindow", mapID)
end

--- Notes where the player stood when an NPC came into view, `place = { mapID, x, y }`, apart from
--- where it was looted (`places`), and its name when known. Returns whether a place was added.
function DensityLogic.RecordSeenPlace(store, npcID, name, place)
	local npc = npcOf(store, npcID)
	npc.name = npc.name or name
	npc.seenPlaces = npc.seenPlaces or {}
	return SourceLogic.AddPlace(npc.seenPlaces, place)
end

--- Where an NPC was seen, from the store that knows it best, as a list of `{ mapID, x, y }`,
--- leaving out places near one it was looted at (those show as looted).
function DensityLogic.SeenPlaces(stores, npcID)
	local seen = {}
	local npc = SourceLogic.StrongestNpc(stores, npcID)
	local looted = npc and npc.places or {}
	for _, place in ipairs(npc and npc.seenPlaces or {}) do
		if not SourceLogic.HasPlaceNear(looted, place[1], place[2], place[3]) then
			SourceLogic.AddPlace(seen, { mapID = place[1], x = place[2], y = place[3] })
		end
	end
	return seen
end

local function seenOnMap(npc, mapID)
	for _, place in ipairs(npc.seenPlaces or {}) do
		if mapID == nil or place[1] == mapID then
			return true
		end
	end
	return false
end

--- Every NPC seen on `mapID` (any map when nil), each as the store that knows it best has it:
--- `{ [npcID] = name or false }`.
function DensityLogic.NpcsSeen(stores, mapID)
	local seen, checked = {}, {}
	for _, store in ipairs(stores) do
		for npcID in pairs(store.npcs) do
			if type(npcID) == "number" and not checked[npcID] then
				checked[npcID] = true
				local npc = SourceLogic.StrongestNpc(stores, npcID)
				if seenOnMap(npc, mapID) then
					seen[npcID] = npc.name or false
				end
			end
		end
	end
	return seen
end

-- ---------- Shipping the seen data ----------

--- Shipping: adds what `npc` says about seeing it to `target`: the larger count per map, and its
--- seen places.
function DensityLogic.MergeSeen(target, npc)
	for _, field in ipairs(MOST_COUNTS) do
		for mapID, count in pairs(npc[field] or {}) do
			target[field] = target[field] or {}
			target[field][mapID] = math.max(target[field][mapID] or 0, count)
		end
	end
	if npc.seenPlaces then
		target.seenPlaces = target.seenPlaces or {}
		SourceLogic.AddPlaces(target.seenPlaces, npc.seenPlaces)
	end
end

local function pruneCounts(npc, known, field)
	for mapID, count in pairs(npc[field] or {}) do
		if count <= ((known[field] or {})[mapID] or 0) then
			npc[field][mapID] = nil
		end
	end
	if npc[field] and not next(npc[field]) then
		npc[field] = nil
	end
end

-- Keeps the seen places neither the shipped data (seen or looted) nor the NPC's own looted places hold.
local function pruneSeenPlaces(npc, known)
	local kept = {}
	for _, place in ipairs(npc.seenPlaces or {}) do
		local x, y = place[2], place[3]
		local covered = SourceLogic.HasPlaceNear(known.seenPlaces or {}, place[1], x, y)
			or SourceLogic.HasPlaceNear(known.places or {}, place[1], x, y) or SourceLogic.HasPlaceNear(npc.places, place[1], x, y)
		if not covered then
			kept[#kept + 1] = place
		end
	end
	npc.seenPlaces = kept[1] and kept or nil
end

--- Pruning: drops what `npc` says about seeing it that the shipped `known` NPC already says.
--- Returns whether anything seen is left.
function DensityLogic.PruneSeen(npc, known)
	for _, field in ipairs(MOST_COUNTS) do
		pruneCounts(npc, known, field)
	end
	pruneSeenPlaces(npc, known)
	return npc.seenAtOnce ~= nil or npc.seenInWindow ~= nil or npc.seenPlaces ~= nil
end

-- ---------- Dungeon runs ----------

--- Which copy of a dungeon a creature is in: the zone part of its guid
--- (`Creature-0-server-map-zone-npc-spawn`). A reset dungeon is a new copy with a new one. nil for
--- other guids.
function DensityLogic.CopyOfGUID(guid)
	return tostring(guid or ""):match("^%a+%-%d+%-%d+%-%d+%-(%d+)%-%d+%-")
end

--- Whether `character` entering `instanceID` at `now` goes on with `run = { instanceID, character,
--- lastSeenAt }` rather than starting a new one: the same character in the same dungeon, last there
--- at most RUN_CONTINUE_SEC ago. A reset copy is told apart later, by its creatures (CopyOfGUID).
function DensityLogic.ContinuesRun(run, instanceID, character, now)
	if not run or run.instanceID ~= instanceID or run.character ~= character then
		return false
	end
	return now - (run.lastSeenAt or 0) <= DensityLogic.RUN_CONTINUE_SEC
end

local function dungeonRecord(store, instanceID)
	local bucket = store.dungeons[store.epoch] or {}
	store.dungeons[store.epoch] = bucket
	bucket[instanceID] = bucket[instanceID] or { runs = 0, seen = {}, looted = {} }
	return bucket[instanceID]
end

--- A new run of a dungeon began.
function DensityLogic.RecordRunStart(store, instanceID, name)
	local record = dungeonRecord(store, instanceID)
	record.runs = record.runs + 1
	store.instances[instanceID] = name or store.instances[instanceID]
end

--- One more mob of `npcID` met in this run (each creature once a run; the caller keeps track).
function DensityLogic.RecordSeen(store, instanceID, npcID)
	local record = dungeonRecord(store, instanceID)
	record.seen[npcID] = (record.seen[npcID] or 0) + 1
end

--- One more mob of `npcID` looted in this run.
function DensityLogic.RecordLooted(store, instanceID, npcID)
	local record = dungeonRecord(store, instanceID)
	record.looted[npcID] = (record.looted[npcID] or 0) + 1
end

local function addCounts(total, counts)
	for npcID, count in pairs(counts or {}) do
		total[npcID] = (total[npcID] or 0) + count
	end
end

-- One store's counts of a dungeon over its epochs: `{ runs, seen, looted }`, or nil when it has none.
local function storeDungeon(store, instanceID)
	local total
	for _, bucket in pairs(store.dungeons) do
		local record = bucket[instanceID]
		if record then
			total = total or { runs = 0, seen = {}, looted = {} }
			total.runs = total.runs + (record.runs or 0)
			addCounts(total.seen, record.seen)
			addCounts(total.looted, record.looted)
		end
	end
	return total
end

-- One dungeon's counts from the store with the most runs of it (SourceLogic.Strongest), never added
-- over stores: `{ name, runs, seen, looted }`.
local function dungeonTotals(stores, instanceID)
	local totals = {}
	local _, _, index = SourceLogic.Strongest(stores, function(store, storeIndex)
		totals[storeIndex] = storeDungeon(store, instanceID)
		return totals[storeIndex] and totals[storeIndex].runs
	end)
	local total = index and totals[index] or { runs = 0, seen = {}, looted = {} }
	total.name = DensityLogic.DungeonName(stores, instanceID)
	return total
end

-- Every dungeon any store has counts of: `{ [instanceID] = true }`.
local function instanceIDs(stores)
	local ids = {}
	for _, store in ipairs(stores) do
		for _, bucket in pairs(store.dungeons) do
			for instanceID in pairs(bucket) do
				ids[instanceID] = true
			end
		end
	end
	return ids
end

--- One dungeon over `stores` and every epoch: `{ instanceID, name, runs, byNpc = { [npcID] =
--- { seenPerRun, lootedPerRun } } }`, or nil when it was never run. Seen a run is nil for a mob
--- never seen (retail hides creatures in dungeons; looting still counts).
function DensityLogic.Dungeon(stores, instanceID)
	local total = dungeonTotals(stores, instanceID)
	if total.runs == 0 then
		return nil
	end
	local byNpc = {}
	for _, counts in ipairs({ total.seen, total.looted }) do
		for npcID in pairs(counts) do
			byNpc[npcID] = {
				seenPerRun = total.seen[npcID] and total.seen[npcID] / total.runs,
				lootedPerRun = (total.looted[npcID] or 0) / total.runs,
			}
		end
	end
	return { instanceID = instanceID, name = total.name, runs = total.runs, byNpc = byNpc }
end

-- How often each NPC was looted in each dungeon, each dungeon from the store with the most runs
-- of it: `{ [npcID] = { [instanceID] = loots } }`.
local function lootsByNpcAndDungeon(stores)
	local loots = {}
	for instanceID in pairs(instanceIDs(stores)) do
		for npcID, count in pairs(dungeonTotals(stores, instanceID).looted) do
			loots[npcID] = loots[npcID] or {}
			loots[npcID][instanceID] = count
		end
	end
	return loots
end

-- The dungeon with the most loots; the lower id wins a tie, so the answer does not hang on table order.
local function mostLooted(lootsByDungeon)
	local best, bestLoots
	for instanceID, loots in pairs(lootsByDungeon) do
		if not best or loots > bestLoots or (loots == bestLoots and instanceID < best) then
			best, bestLoots = instanceID, loots
		end
	end
	return best
end

--- The dungeon each NPC was looted in: `{ [npcID] = instanceID }`. An NPC looted in more than one
--- (a mob some dungeons share) goes with the one where it was looted most. Inside instances the
--- client hides where the player stands, so this is the only place a dungeon mob's loot knows.
function DensityLogic.DungeonByNpc(stores)
	local dungeonOf = {}
	for npcID, lootsByDungeon in pairs(lootsByNpcAndDungeon(stores)) do
		dungeonOf[npcID] = mostLooted(lootsByDungeon)
	end
	return dungeonOf
end

--- The name of dungeon `instanceID` as a run recorded it, or nil.
function DensityLogic.DungeonName(stores, instanceID)
	local name
	for _, store in ipairs(stores) do
		name = store.instances[instanceID] or name
	end
	return name
end

--- Every dungeon run, by name: `{ { instanceID, name }, … }`.
function DensityLogic.Dungeons(stores)
	local list = {}
	for instanceID in pairs(instanceIDs(stores)) do
		list[#list + 1] = { instanceID = instanceID, name = DensityLogic.DungeonName(stores, instanceID) or ("#" .. instanceID) }
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

return DensityLogic
