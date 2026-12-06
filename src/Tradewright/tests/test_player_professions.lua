-- Run with: lua5.1 tests/test_player_professions.lua (from Tradewright root)
-- GetPlayerProfessions finds every profession, also those after an empty profession slot.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

-- The slots of a WoW Forever rogue: no profession in slots 4 and 6.
local NAMES = { [7] = "Leatherworking", [9] = "Skinning", [6] = "First Aid", [8] = "Cooking", [5] = "Poisons" }
local SKILL_LINES = { [7] = 165, [9] = 393, [6] = 129, [8] = 185, [5] = 40 }

rawset(_G, "GetProfessions", function()
	return 7, 9, 6, nil, 8, nil, 5
end)
rawset(_G, "GetProfessionInfo", function(index)
	return NAMES[index], 0, 1, 75, 1, 0, SKILL_LINES[index]
end)

local pe = {
	SortByNameThenId = function(_, left, right)
		return left.professionName < right.professionName
	end,
}
assert(loadfile(root .. "/src/core/Tradewright_Data.lua"))("Tradewright", pe)

local names = {}
for _, profession in ipairs(pe:GetPlayerProfessions()) do
	names[#names + 1] = profession.professionName
end
local found = table.concat(names, ", ")
assert(found == "Cooking, First Aid, Leatherworking, Poisons, Skinning", "found: " .. found)
print("OK  professions after an empty slot are found")
