-- Run with: lua5.1 tests/test_settings_db.lua (from Tradewright root)
-- The database is set up when a module loads; reading or changing a setting afterwards must not
-- rebuild it. Settings are read inside per-item loops, and what lives only in `self.db` (the recipe
-- aggregate) has to survive a settings read.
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
_G.CreateFrame = function() return {} end

local pe = {}
for _, path in ipairs({ "/src/core/Tradewright.lua", "/src/util/Tradewright_ExpansionLogic.lua", "/src/util/Tradewright_ThemeLogic.lua",
	"/src/core/Tradewright_DataInit.lua", "/src/ui/Tradewright_Theme.lua" }) do
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
function pe:GetState()
	self.state = self.state or {}
	return self.state
end
-- The auction module keeps its own copy of the auction settings.
local auction = { settings = {} }
function pe:InitAuctionDB()
	return auction
end

TradewrightDB = { settings = { auction = { priceFreshnessMinutes = 30 } } }
pe:SetUpDB()
local db = pe.db
db.aggregate = { characterKeys = {} } -- built at runtime, never saved

check("Setup: defaults applied", db.settings.auction.scanOnOpen == true)
check("Setup: auction settings copied to the module", auction.settings.priceFreshnessMinutes == 30)
check("Read: saved value", pe:GetSetting("auction.priceFreshnessMinutes", 15) == 30)
check("Read: default for a missing path", pe:GetSetting("auction.nothing.here", 7) == 7)
check("Read: does not rebuild the database", pe.db == db)
check("Read: the aggregate survives", pe.db.aggregate and pe.db.aggregate.characterKeys ~= nil)

pe:SetSetting("market.sortColumn", "price")
check("Write: value stored at the path", db.settings.market.sortColumn == "price")
check("Write: does not rebuild the database", pe.db == db and pe.db.aggregate ~= nil)
check("Write: caches of settings-based values start over", pe.state.settingsRevision == 1)
pe:SetSetting("auction.priceFreshnessMinutes", 60)
check("Write: an auction setting reaches the module's copy", auction.settings.priceFreshnessMinutes == 60)

pe:InitDB()
check("InitDB: nothing to do once set up", pe.db == db)
pe.db = nil
pe:InitDB()
check("InitDB: sets up a missing database", pe.db ~= nil and pe.db.settings == TradewrightDB.settings)

if failed > 0 then
	print(failed .. " settings check(s) failed")
	os.exit(1)
end
print("All settings checks passed")
