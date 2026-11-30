-- Run with: lua5.1 tests/test_expansion_logic.lua (from Tradewright root)
-- Expansion tags and the item lookup over the shipped runs, against the real data file.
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

local pe = {}
for _, path in ipairs({ "/src/util/Tradewright_ExpansionLogic.lua", "/src/data/Tradewright_ExpansionData.lua" }) do
	assert(loadfile(root .. path))("Tradewright", pe)
end
local Logic, data = pe.ExpansionLogic, pe.EXPANSION_DATA

check("Classic tag", Logic.TagOf(0) == "classic")
check("Midnight tag", Logic.TagOf(11) == "midnight")
check("Classic client sentinel is no expansion", Logic.TagOf(254) == nil)
check("Text number", Logic.TagOf("10") == "tww")
check("Nil", Logic.TagOf(nil) == nil)

local small = { itemRunStart = { 10, 20, 30, 40 }, itemRunExpansion = "0-b9" }
check("Before the first run", Logic.ItemExpansion(small, 5) == nil)
check("First run start", Logic.ItemExpansion(small, 10) == 0)
check("Inside a run", Logic.ItemExpansion(small, 35) == 11)
check("Run filed under none", Logic.ItemExpansion(small, 25) == nil)
check("Last run start is past the data", Logic.ItemExpansion(small, 40) == nil)
check("No data", Logic.ItemExpansion(nil, 10) == nil)

check("Runs and expansions line up", #data.itemRunStart == #data.itemRunExpansion, #data.itemRunExpansion)
check("Linen Cloth is Classic", Logic.ItemExpansion(data, 2589) == 0)
check("Sundered Onyx Loupe is Dragonflight", Logic.ItemExpansion(data, 193037) == 9)
check("Proficient Pickaxe is The War Within", Logic.ItemExpansion(data, 222481) == 10)
check("Runed Refulgent Copper Rod is Midnight", Logic.ItemExpansion(data, 244175) == 11)
check("Outland Alchemy tier", data.tierLines[2484] == 1)
check("Khaz Algar Blacksmithing tier", data.tierLines[2872] == 10)
check("Midnight Jewelcrafting tier", data.tierLines[2914] == 11)

if failed > 0 then
	print(failed .. " expansion logic check(s) failed")
	os.exit(1)
end
print("All expansion logic checks passed")
