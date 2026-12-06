-- Run with: lua5.1 tests/test_boss_fights.lua (from Tradewright root)
-- Boss fights (Tradewright_LootSightings.lua) with the game's events faked: the creatures shown as
-- boss units during a won encounter are marked as its bosses; trash, lost fights and secret values
-- mark nothing, and a failing call raises no error.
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

local SECRET = {}
local bossGUIDs = {}
local eventFrame
_G.CreateFrame = function()
	eventFrame = { RegisterEvent = function() end, SetScript = function(self, _, handler) self.onEvent = handler end }
	return eventFrame
end
_G.UnitGUID = function(unit) return bossGUIDs[unit] end

local pe = { db = {}, recorded = {}, logged = {} }
function pe:IsSecret(value) return value == SECRET end
function pe:Now() return 0 end
function pe:DebugLog(area, text) self.logged[#self.logged + 1] = area .. ": " .. text end
function pe:RunQuietly(area, func, ...)
	local ok, err = pcall(func, ...)
	if not ok then
		self:DebugLog(area, tostring(err))
	end
end
function pe:RecordBosses(encounterID, name, npcIDs)
	self.recorded[#self.recorded + 1] = { encounterID = encounterID, name = name, npcIDs = npcIDs }
end
for _, file in ipairs({ "/src/util/Tradewright_SourceLogic.lua", "/src/modules/Tradewright_LootSightings.lua" }) do
	local chunk, err = loadfile(root .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

local function fire(event, ...)
	eventFrame.onEvent(eventFrame, event, ...)
end

local AMNENNAR, ENCOUNTER = 7358, 422
local AMNENNAR_GUID = "Creature-0-4460-129-12-7358-00001"

bossGUIDs.boss1 = AMNENNAR_GUID
fire("ENCOUNTER_START", ENCOUNTER, "Amnennar the Coldbringer", 1, 5)
fire("ENCOUNTER_END", ENCOUNTER, "Amnennar the Coldbringer", 1, 5, 1)
local won = pe.recorded[1]
check("Won fight: the boss unit is marked with the encounter", won and won.encounterID == ENCOUNTER
	and won.name == "Amnennar the Coldbringer" and won.npcIDs[AMNENNAR])

fire("ENCOUNTER_END", ENCOUNTER, "Amnennar the Coldbringer", 1, 5, 1)
check("Trash after the fight: nothing more is marked", #pe.recorded == 1)

fire("ENCOUNTER_START", ENCOUNTER, "Amnennar the Coldbringer", 1, 5)
fire("ENCOUNTER_END", ENCOUNTER, "Amnennar the Coldbringer", 1, 5, 0)
check("Lost fight: nothing is marked", #pe.recorded == 1)

bossGUIDs.boss1 = nil
fire("ENCOUNTER_START", ENCOUNTER, "Amnennar the Coldbringer", 1, 5)
bossGUIDs.boss1 = AMNENNAR_GUID
fire("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
fire("ENCOUNTER_END", ENCOUNTER, SECRET, 1, 5, 1)
check("A boss unit shown later in the fight counts; a secret name is left out",
	pe.recorded[2] and pe.recorded[2].npcIDs[AMNENNAR] and pe.recorded[2].name == nil)

bossGUIDs.boss1 = SECRET
fire("ENCOUNTER_START", ENCOUNTER, "Amnennar the Coldbringer", 1, 5)
fire("ENCOUNTER_END", ENCOUNTER, "Amnennar the Coldbringer", 1, 5, 1)
check("A secret boss guid marks nothing", #pe.recorded == 2)

_G.UnitGUID = function() error("not on this client") end
local ok = pcall(fire, "ENCOUNTER_START", ENCOUNTER, "Amnennar the Coldbringer", 1, 5)
check("A failing game call is logged, not raised", ok and #pe.logged == 1, pe.logged[1])

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All boss fight checks passed")
