-- Run with: lua5.1 tests/test_mob_density.lua (from Tradewright root)
-- The nameplate tracker (Tradewright_MobDensity.lua) with the game's calls faked: a mob coming into
-- view is noted where the player stands, and counted; in a dungeon without a position only counted.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local units, now, inInstance = {}, 1000, false
local eventFrame
_G.bit = { band = function(a, b) return a % (b * 2) >= b and b or 0 end }
_G.CreateFrame = function()
	eventFrame = { RegisterEvent = function() end, SetScript = function(self, _, handler) self.onEvent = handler end }
	return eventFrame
end
_G.UnitExists = function(unit) return units[unit] ~= nil end
_G.UnitCanAttack = function(_, unit) return units[unit] and units[unit].attackable end
_G.UnitPlayerControlled = function() return false end
_G.UnitGUID = function(unit) return units[unit] and units[unit].guid end
_G.UnitName = function(unit) return units[unit] and units[unit].name end
_G.IsInInstance = function() return inInstance, inInstance and "party" or "none" end
_G.GetInstanceInfo = function() return "Somewhere", "party", 1, "", 5, 0, false, 33 end
_G.time = function() return now end

local pe = { db = {}, sightings = {}, counts = {} }
for _, file in ipairs({ "/src/util/Tradewright_SourceLogic.lua", "/src/util/Tradewright_DensityLogic.lua", "/src/modules/Tradewright_MobDensity.lua" }) do
	local chunk, err = loadfile(root .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
function pe:IsSecret() return false end
local playerPlace = { mapID = 2548, x = 0.5, y = 0.5 }
function pe:GetPlayerPlace() return playerPlace end
pe.logged = {}
function pe:DebugLog(area, text) self.logged[#self.logged + 1] = area .. ": " .. text end
function pe:RunQuietly(area, func, ...)
	local ok, err = pcall(func, ...)
	if not ok then
		self:DebugLog(area, tostring(err))
	end
end
function pe:GetDungeonRun() return nil end
function pe:RecordSeenPlace(npcID, name, place) self.sightings[#self.sightings + 1] = { npcID = npcID, name = name, place = place } end
function pe:RecordSeenInWindow(npcID, _, count) self.counts[npcID] = count end
function pe:RecordSeenAtOnce() end

local function plateAdded(unit, guid, name)
	units[unit] = { guid = guid, name = name, attackable = true }
	eventFrame.onEvent(eventFrame, "NAME_PLATE_UNIT_ADDED", unit)
end

eventFrame.onEvent(eventFrame, "PLAYER_ENTERING_WORLD")
plateAdded("nameplate1", "Creature-0-4460-0-12-259055-00001", "Wildplains Huntress")
check("A mob coming into view is noted where the player stands",
	pe.sightings[1] and pe.sightings[1].npcID == 259055 and pe.sightings[1].name == "Wildplains Huntress" and pe.sightings[1].place.mapID == 2548)
plateAdded("nameplate2", "Creature-0-4460-0-12-259055-00001", "Wildplains Huntress")
check("The same spawn is noted once", #pe.sightings == 1)
plateAdded("nameplate3", "Creature-0-4460-0-12-259055-00002", "Wildplains Huntress")
check("Different spawns are counted", pe.counts[259055] == 2 and #pe.sightings == 2)
units.nameplate4 = { guid = "Creature-0-4460-0-12-1-00009", name = "Townsfolk", attackable = false }
eventFrame.onEvent(eventFrame, "NAME_PLATE_UNIT_ADDED", "nameplate4")
check("A mob that cannot be attacked is not noted", #pe.sightings == 2)
inInstance, playerPlace = true, { mapID = 300 }
pe.counts = {}
plateAdded("nameplate5", "Creature-0-4460-0-12-259055-00003", "Wildplains Huntress")
plateAdded("nameplate7", "Creature-0-4460-0-12-259055-00005", "Wildplains Huntress")
check("In a dungeon without a position: counted, no place noted", #pe.sightings == 2 and pe.counts[259055] == 2)

_G.UnitCanAttack = function() error("not on this client") end
local ok = pcall(plateAdded, "nameplate6", "Creature-0-4460-0-12-259055-00004", "Wildplains Huntress")
check("A failing game call is logged, not raised", ok and #pe.logged == 1, pe.logged[1])

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All mob density checks passed")
