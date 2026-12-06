-- Run with: lua5.1 tests/test_loot_sightings.lua (from Tradewright root)
-- Loot windows (Tradewright_LootSightings.lua) with the game's events faked: what a corpse's loot counts as.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local CORPSE = "Creature-0-4460-129-12-2956-00001"
local SKINNING, FIREBALL = 8613, 133
local eventFrame
local function setGlobals(globals)
	for name, value in pairs(globals) do
		rawset(_G, name, value)
	end
end
setGlobals({
	CreateFrame = function()
		eventFrame = { RegisterEvent = function() end, SetScript = function(self, _, handler) self.onEvent = handler end }
		return eventFrame
	end,
	UnitGUID = function() return nil end,
	GetNumLootItems = function() return 1 end,
	GetLootSourceInfo = function() return CORPSE, 1 end,
	GetLootSlotType = function() return 2 end,
	GetSpellInfo = function(spellID) return "spell " .. spellID end,
})

local pe = { db = {}, kinds = {} }
function pe:IsSecret() return false end
function pe:Now() return 100 end
function pe:RunQuietly(_, func, ...) func(...) end
function pe:NoteDungeonMet() end
function pe:RecordLootSighting(source) self.kinds[#self.kinds + 1] = source.kind end
for _, file in ipairs({ "/src/util/Tradewright_SourceLogic.lua", "/src/modules/Tradewright_LootSightings.lua" }) do
	assert(loadfile(root .. file))("Tradewright", pe)
end

local function fire(event, ...)
	eventFrame.onEvent(eventFrame, event, ...)
end
local function expect(name, kinds)
	local found = table.concat(pe.kinds, ",")
	assert(found == kinds, name .. ": " .. found)
	print("OK  " .. name)
end
local function openWindow()
	fire("LOOT_READY")
	fire("LOOT_OPENED")
	fire("LOOT_CLOSED")
end

openWindow()
expect("A window reported twice is one kill", "kill")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, FIREBALL)
openWindow()
expect("The corpse opened again counts nothing", "kill")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, SKINNING)
openWindow()
expect("Skinning the corpse is gathering, once", "kill,gather")
