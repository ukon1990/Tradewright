-- Run with: lua5.1 tests/test_character_key.lua (from Tradewright root)
-- A retail character key always has a realm, written as UnitFullName writes it; Forever's has the surname.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local pe = { IS_RETAIL = true }
assert(loadfile(root .. "/src/util/Tradewright_Util.lua"))("Tradewright", pe)

local function check(name, fullNameRealm, realmName, expected)
	rawset(_G, "UnitFullName", function() return "Ann", fullNameRealm end)
	rawset(_G, "GetRealmName", function() return realmName end)
	local key = pe:GetCharacterKey()
	assert(key == expected, name .. ": " .. key)
	print("OK  " .. name)
end

check("the realm of UnitFullName is used", "EmeraldDream", "Emerald Dream", "Ann-EmeraldDream")
check("an empty realm falls back to the realm name", "", "Draenor", "Ann-Draenor")
check("a missing realm gives the same key as a known one", nil, "Emerald Dream", "Ann-EmeraldDream")
check("a hyphen in the realm name is left out", "", "Azjol-Nerub", "Ann-AzjolNerub")
check("no realm at all is named unknown", "", "", "Ann-UnknownRealm")
check("a missing realm name is named unknown", nil, nil, "Ann-UnknownRealm")

pe.IS_RETAIL = false
check("Forever: the surname is used", "Smith", "Realm 4 PvP", "Ann-Smith")
check("Forever: an empty surname is not replaced by the realm", "", "Realm 4 PvP", "Ann-")
