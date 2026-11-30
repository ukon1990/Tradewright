-- Run with: lua5.1 tests/test_saved_file_check.lua (from Tradewright root)
-- A module whose saved file the game refused (damaged or too big) is noticed when it loads, so the
-- player is told before two logouts delete the old file.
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

_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
_G.C_Timer = { After = function() end }
_G.time = function() return 1795400000 end
_G.CreateFrame = function() return {} end

local pe = {}
for _, path in ipairs({ "/src/core/Tradewright.lua", "/src/util/Tradewright_ExpansionLogic.lua", "/src/core/Tradewright_DataInit.lua" }) do
	assert(loadfile(root .. path))("Tradewright", pe)
end
pe.BuildMergedRuntimeDB = function() return { settings = {} } end

-- The core addon loads first: Inventory and AuctionData loaded in earlier sessions, Professions never.
TradewrightDB = { meta = { familyLoaded = { Tradewright_Inventory = 1, Tradewright_AuctionData = 1 } } }
pe:InitDB()

TradewrightAuctionDB = { auction = {} } -- its saved file loaded
pe:CheckModuleSavedFile("Tradewright_AuctionData")
check("Saved file: a file that loaded is fine", pe.lostSavedFiles == nil)

pe:CheckModuleSavedFile("Tradewright_Professions")
check("Saved file: a module loaded for the first time has no file to lose", pe.lostSavedFiles == nil)

pe:CheckModuleSavedFile("Tradewright_Inventory") -- the game refused its file: the empty table stays
check("Saved file: a refused file is noticed", pe.lostSavedFiles and pe.lostSavedFiles[1] == "Tradewright_Inventory"
	and #pe.lostSavedFiles == 1)

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All saved file checks passed")
