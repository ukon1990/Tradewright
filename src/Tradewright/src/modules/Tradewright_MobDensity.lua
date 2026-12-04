local _, Tradewright = ...

-- How many mobs the player meets (Tradewright_DensityLogic.lua):
-- - Everywhere, the most of a mob whose nameplates are on screen together, per zone; the
--   most different ones seen within ten minutes; and where the player stood when each came into
--   view (a mob shows a nameplate only within the nameplate range, so it was about there). In a
--   dungeon without a player position, the counts are kept per map and no place is noted.
-- - In a dungeon, each run counts the different mobs met (nameplates, target, mouseover) and
--   looted. The combat log is not read: registering for it is reserved for the Blizzard UI, and an
--   addon that tries is blocked with a popup (a pcall does not stop that). A run starts on entering the dungeon and goes on after leaving and
--   coming back soon; a reset dungeon is a new copy, told apart by its creatures' guids.
-- Mobs are creatures the player can attack (hostile or neutral), not players or their pets. An
-- enemy's own summons count as mobs. Creatures whose guid the client keeps secret (retail
-- instances) are skipped. Reads what the client shows; it never targets or acts.

local SourceLogic = Tradewright.SourceLogic
local DensityLogic = Tradewright.DensityLogic

-- Fewer seen together says nothing about a camp, and would add an entry for every lone mob met.
local MIN_SEEN_AT_ONCE = 2

local npcByPlate = {}
-- Where the player stood when each spawn first came into view this session, by guid: near where
-- it stood before it was pulled. Emptied when it grows large.
local placeNoted, placeNotedCount = {}, 0
local MAX_NOTED_SPAWNS = 5000
-- Per NPC and map, the spawns seen lately (DensityLogic.CountInWindow).
local sightingsByMob = {}
-- The dungeon the player is in, kept from the last zone change: nameplates ask on every one shown.
local dungeonHere

-- A secret guid may not even be compared, so that is checked first.
local function npcIDOfGUID(guid)
	if Tradewright:IsSecret(guid) or guid == nil then
		return nil
	end
	local kind, npcID = SourceLogic.SourceOfGUID(guid)
	return kind == "npc" and npcID or nil
end

-- The guid and NPC id of a mob shown as `unit`, or nil.
local function mobOfUnit(unit)
	if not (UnitExists(unit) and UnitCanAttack("player", unit)) or UnitPlayerControlled(unit) then
		return nil
	end
	local guid = UnitGUID(unit)
	local npcID = npcIDOfGUID(guid)
	return npcID and guid, npcID
end

-- ---------- Dungeon runs ----------

-- The party or raid dungeon the player is in: its instance id and name, or nil.
local function currentDungeon()
	if not (IsInInstance and GetInstanceInfo) then
		return nil
	end
	local inInstance, kind = IsInInstance()
	if not (inInstance and (kind == "party" or kind == "raid")) then
		return nil
	end
	local name, _, _, _, _, _, _, instanceID = GetInstanceInfo()
	return instanceID, name
end

-- The run going on now: this character's, in the dungeon the player is in.
local function activeRun(pe)
	local run = dungeonHere and pe:GetDungeonRun()
	return run and run.instanceID == dungeonHere and run.character == pe:GetCharacterKey() and run or nil
end

local function startRun(pe, instanceID, name)
	local run = { instanceID = instanceID, name = name, character = pe:GetCharacterKey(), seen = {}, lastSeenAt = time() }
	pe:SetDungeonRun(run)
	pe:RecordDungeonRunStart(instanceID, name)
	return run
end

-- Entering a zone: inside a dungeon, go on with this character's recent run there or start one.
local function onZoneChanged(pe)
	local instanceID, name = currentDungeon()
	dungeonHere = instanceID
	if not instanceID then
		return
	end
	local run = pe:GetDungeonRun()
	if DensityLogic.ContinuesRun(run, instanceID, pe:GetCharacterKey(), time()) then
		run.lastSeenAt = time()
	else
		startRun(pe, instanceID, name)
	end
end

-- The run a creature of this copy belongs to: the active one, or a new one when the creature shows
-- the dungeon was reset since (another copy).
local function runOfCopy(pe, run, guid)
	local copy = DensityLogic.CopyOfGUID(guid)
	if run.copy == nil then
		run.copy = copy
	elseif copy and copy ~= run.copy then
		run = startRun(pe, run.instanceID, run.name)
		run.copy = copy
	end
	return run
end

-- A creature met in a run counts once, however often it shows up again.
local function noteMet(pe, guid, npcID)
	local run = activeRun(pe)
	if not (run and guid and npcID) then
		return
	end
	run = runOfCopy(pe, run, guid)
	run.lastSeenAt = time()
	if not run.seen[guid] then
		run.seen[guid] = true
		pe:RecordDungeonSeen(run.instanceID, npcID)
	end
end

--- A mob met another way than by its unit: looted or pickpocketed, the loot window gives its guid
--- in the clear where the unit's is secret. Counts it as seen in the run in progress, once.
function Tradewright:NoteDungeonMet(guid, npcID)
	noteMet(self, guid, npcID)
end

--- Where the player stood when the creature `guid` first came into view this session, `{ zone,
--- mapID, x, y }`; nil when it was not seen with a position. A pulled mob is looted where it died,
--- often far from where it stood.
function Tradewright:FirstSeenPlaceOf(guid)
	return guid and placeNoted[guid] or nil
end

--- A mob of `npcID` was looted (Tradewright:RecordLootSighting): counts for the run in progress.
function Tradewright:NoteDungeonLoot(npcID)
	local run = activeRun(self)
	if run then
		run.lastSeenAt = time()
		self:RecordDungeonLooted(run.instanceID, npcID)
	end
end

-- ---------- Seen at once ----------

-- The unit's name, unless the client keeps it secret.
local function nameOfUnit(pe, unit)
	local name = UnitName(unit)
	return not pe:IsSecret(name) and name or nil
end

-- A spawn newly in view: where the player stands (when the client gives a position), and how many different ones
-- of that mob were seen lately.
local function noteSeenSpawn(pe, unit, guid, npcID, place)
	if place.x and not placeNoted[guid] then
		if placeNotedCount >= MAX_NOTED_SPAWNS then
			placeNoted, placeNotedCount = {}, 0
		end
		placeNoted[guid], placeNotedCount = place, placeNotedCount + 1
		pe:RecordSeenPlace(npcID, nameOfUnit(pe, unit), place)
	end
	local key = npcID .. ":" .. place.mapID
	sightingsByMob[key] = sightingsByMob[key] or {}
	local different = DensityLogic.CountInWindow(sightingsByMob[key], guid, time())
	if different >= MIN_SEEN_AT_ONCE then
		pe:RecordSeenInWindow(npcID, place.mapID, different)
	end
end

local function onPlateAdded(pe, unit)
	local guid, npcID = mobOfUnit(unit)
	if not npcID then
		return
	end
	npcByPlate[unit] = npcID
	noteMet(pe, guid, npcID)
	-- Dungeons have a map but often no player position: counts are kept per map there, a place only
	-- where the client gives one.
	local place = pe:GetPlayerPlace()
	if not place.mapID then
		return
	end
	noteSeenSpawn(pe, unit, guid, npcID, place)
	local count = DensityLogic.CountByNpc(npcByPlate)[npcID]
	if count >= MIN_SEEN_AT_ONCE then
		pe:RecordSeenAtOnce(npcID, place.mapID, count)
	end
end

local function onUnitShown(pe, unit)
	local guid, npcID = mobOfUnit(unit)
	if npcID then
		noteMet(pe, guid, npcID)
	end
end

local HANDLERS = {
	NAME_PLATE_UNIT_ADDED = onPlateAdded,
	NAME_PLATE_UNIT_REMOVED = function(_, unit) npcByPlate[unit] = nil end,
	PLAYER_TARGET_CHANGED = function(pe) onUnitShown(pe, "target") end,
	UPDATE_MOUSEOVER_UNIT = function(pe) onUnitShown(pe, "mouseover") end,
	PLAYER_ENTERING_WORLD = onZoneChanged,
	ZONE_CHANGED_NEW_AREA = onZoneChanged,
}

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	if Tradewright.db then
		Tradewright:RunQuietly("Density", HANDLERS[event], Tradewright, ...)
	end
end)
-- pcall: an event name the client does not know (or no longer lets addons see) raises an error.
for event in pairs(HANDLERS) do
	pcall(frame.RegisterEvent, frame, event)
end
