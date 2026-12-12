-- Profiles the pack outside the game: loads every module from its TOC with a stubbed WoW API, the
-- saved files of a SavedVariables folder and, when given, the files the desktop app wrote, then logs
-- in, opens the window and its tabs, and builds the lists. Prints, per action, the time spent at once,
-- the frames used by work spread over frames, the busiest frame and the garbage made. Reads the
-- folders, never writes them.
--
--   lua5.1 scripts/profile.lua "<SavedVariables folder>" ["<Tradewright_Data folder>"] [--retail] [--garbage] [--hot] [--debug]
--
-- Times are taken with the garbage collector running, as in game, where collecting what an action
-- throws away is part of its cost. --garbage stops the collector instead and reports how much each
-- action allocates (its times then leave the collecting out). --retail loads the Mainline TOCs
-- (default: Forever). --hot also prints the functions that took the most time per action (sampled;
-- the sampling makes every action several times slower, and work inside coroutines is not sampled).
-- --debug turns the pack's debug mode on, so its chat lines (each tab's time, each background job's
-- frames) print under the action. Without it chat prints too, but debug lines stay off.

local repo = arg[0]:match("^(.*)[/\\]scripts[/\\]") or "."
local args = { files = {} }
for _, value in ipairs(arg) do
	if value == "--retail" then
		args.retail = true
	elseif value == "--hot" then
		args.hot = true
	elseif value == "--garbage" then
		args.garbage = true
	elseif value == "--debug" then
		args.debug = true
	else
		args.files[#args.files + 1] = value
	end
end
local savedFolder, dataFolder = args.files[1], args.files[2]
if not savedFolder then
	print("usage: lua5.1 scripts/profile.lua <SavedVariables folder> [<Tradewright_Data folder>] [--retail] [--garbage] [--hot] [--debug]")
	os.exit(1)
end

local MODULES = {
	{ name = "Tradewright", saved = "Tradewright.lua" },
	{ name = "Tradewright_AuctionData", saved = "Tradewright_AuctionData.lua" },
	{ name = "Tradewright_Professions", saved = "Tradewright_Professions.lua" },
	{ name = "Tradewright_Inventory", saved = "Tradewright_Inventory.lua" },
	{ name = "Tradewright_UI" },
}
local DATA_FILES = { "Data_Market.lua", "Data_History.lua", "Data_Community.lua", "Data_Personal.lua", "Data_Cart.lua" }

-- The globals a saved file sets, read in a sandbox (the addon gets them when its module loads).
local function readSavedFile(path)
	local chunk = loadfile(path)
	if not chunk then
		return {}
	end
	local globals = {}
	setfenv(chunk, globals)
	chunk()
	return globals
end

-- The region and the realm part ("ah113" on Forever, a realm id on retail) most listings are saved under.
local function busiestMarket(auctionGlobals)
	local counts = {}
	local db = auctionGlobals.TradewrightAuctionDB
	for storageKey in pairs(db and db.auction and db.auction.snapshot and db.auction.snapshot.items or {}) do
		local market = storageKey:match("^([^:]+:[^:]+):")
		if market then
			counts[market] = (counts[market] or 0) + 1
		end
	end
	local best, bestCount = "3:0", 0
	for market, count in pairs(counts) do
		if count > bestCount then
			best, bestCount = market, count
		end
	end
	return best:match("^([^:]+):(.+)$")
end

local saved = {}
for _, module in ipairs(MODULES) do
	if module.saved then
		saved[module.name] = readSavedFile(savedFolder .. "/" .. module.saved)
	end
end
local region, realmPart = busiestMarket(saved.Tradewright_AuctionData)
local build = args.retail and { version = "12.0.7", interface = 120007, tocSuffix = "_Mainline.toc" }
	or { version = "1.16.1", interface = 16001, tocSuffix = "_Forever.toc" }
build.region = tonumber(region) or 3
build.realmID = tonumber(realmPart) or 0
local Stubs = dofile(repo .. "/scripts/profile/stubs.lua")(build)

local function loadAddonFiles(name)
	local dir = repo .. "/src/" .. name .. "/"
	local addonTable = {}
	for line in io.lines(dir .. name .. build.tocSuffix) do
		line = line:gsub("\r", "")
		-- The bundled minimap libraries need more of the API than the stub has; nothing measured uses them.
		if not line:match("^#") and line:match("%.lua$") and not line:match("^Libs") then
			local chunk, err = loadfile(dir .. line:gsub("\\", "/"))
			local ok, runErr = chunk ~= nil, err
			if chunk then
				ok, runErr = pcall(chunk, name, addonTable)
			end
			if not ok then
				print("  could not load " .. line .. ": " .. tostring(runErr))
			end
		end
	end
end

local function loadDataAddon()
	assert(loadfile(repo .. "/src/Tradewright_Data/Tradewright_Data.lua"))("Tradewright_Data", {})
	for _, file in ipairs(DATA_FILES) do
		local chunk = loadfile((dataFolder or (repo .. "/src/Tradewright_Data")) .. "/" .. file)
		if chunk then
			chunk()
		end
	end
	Stubs.Fire("ADDON_LOADED", "Tradewright_Data")
end

-- Sampling profiler for --hot: time per function, counted with the functions it calls.
local hot
local function startHot()
	hot = { inclusive = {}, names = {}, samples = 0 }
	debug.sethook(function()
		hot.samples = hot.samples + 1
		local seen = {}
		for level = 2, 80 do
			local info = debug.getinfo(level, "Sn")
			if not info then
				break
			end
			local key = (info.short_src:match("[^/]+$") or "?") .. ":" .. (info.linedefined or 0)
			hot.names[key] = hot.names[key] or info.name
			if not seen[key] then
				seen[key] = true
				hot.inclusive[key] = (hot.inclusive[key] or 0) + 1
			end
		end
	end, "", 1000)
end

local function printHot()
	debug.sethook()
	local list = {}
	for key, count in pairs(hot.inclusive) do
		if not key:match("^profile") and not key:match("^%[C%]") and not key:match("^stubs") then
			list[#list + 1] = { key = key, count = count }
		end
	end
	table.sort(list, function(a, b) return a.count > b.count end)
	for i = 1, math.min(12, #list) do
		print(string.format("      %5.1f%%  %s %s", 100 * list[i].count / hot.samples, list[i].key, hot.names[list[i].key] or ""))
	end
end

print(string.format("%-30s %8s %7s %9s %9s %9s %7s %10s", "action", "at once", "frames", "worst ms", "total ms", "widget k",
	"made", args.garbage and "garbage MB" or ""))

--- Runs `fn`, then the timers it queued (one frame each), and prints one line about it.
local function measure(label, fn)
	collectgarbage("collect")
	if args.garbage then
		collectgarbage("stop")
	end
	local before = collectgarbage("count")
	local counts = Stubs.counts
	local callsBefore, madeBefore = counts.calls, counts.frames + counts.regions
	if args.hot then
		startHot()
	end
	local started = os.clock()
	local ok, err = pcall(fn)
	local atOnce = (os.clock() - started) * 1000
	local frames, worstTimer = Stubs.RunTimers()
	local total = (os.clock() - started) * 1000
	local garbage = args.garbage and string.format("%10.1f", (collectgarbage("count") - before) / 1024) or ""
	collectgarbage("restart")
	print(string.format("%-30s %8.0f %7d %9.0f %9.0f %9.1f %7d %s%s", label, atOnce, frames, math.max(atOnce, worstTimer), total,
		(counts.calls - callsBefore) / 1000, counts.frames + counts.regions - madeBefore, garbage, ok and "" or ("  failed: " .. tostring(err))))
	if args.hot then
		printHot()
	end
end

loadDataAddon()
for _, module in ipairs(MODULES) do
	loadAddonFiles(module.name)
	for key, value in pairs(saved[module.name] or {}) do
		_G[key] = value
	end
	saved[module.name] = nil
	measure("load: " .. module.name, function() Stubs.Fire("ADDON_LOADED", module.name) end)
end

local pe = _G.Tradewright
-- The stub has no Forever ruleset, so the auction house most listings were saved at stands in for it.
local houseID = tonumber(tostring(realmPart):match("^ah(%d+)$"))
if houseID and pe.IS_FOREVER then
	pe.GetForeverAuctionHouseID = function() return houseID end
end
-- The minimap button and Blizzard settings need library and API parts the stub lacks.
pe.EnsureMinimapButton = function() end
if args.debug then
	pe.IsDebugEnabled = function() return true end
end
pe.RegisterBlizzardSettings = function() end
measure("login: PLAYER_LOGIN", function()
	Stubs.Fire("PLAYER_LOGIN")
	Stubs.Fire("PLAYER_ENTERING_WORLD", true, false)
end)

measure("open window", function() pe:ToggleDashboard() end)
for _, tab in ipairs({ "overview", "market", "opportunities" }) do
	measure("tab " .. tab, function() pe:ShowDashboardTab(tab) end)
	measure("tab " .. tab .. " again", function() pe:ShowDashboardTab(tab) end)
end

-- Fresh builds: caches keyed on the build time or the data revision start over.
local function startOver()
	Stubs.clock.now = Stubs.clock.now + 120
	local state = pe:GetState()
	state.marketInsights, state.priceSignals, state.dailyPriceCache = nil, nil, nil
	state.auctionDataRevision = (state.auctionDataRevision or 0) + 1
	state.dataRevision = (state.dataRevision or 0) + 1
end
startOver()
measure("insights build", function() pe:GetMarketInsights(function() end) end)
local insights = pe:GetState().marketInsights
measure("list: coverage", function() pe:GetHistoryCoverage(insights) end)
measure("list: flips", function() pe:GetFlipRows(function() end) end)
measure("list: price gaps", function() pe:GetGapRows(function() end) end)
measure("list: sure things", function() pe:GetVendorRows(function() end) end)
measure("list: sell now", function() pe:GetSellNowRows(function() end) end)
measure("market rows", function() pe:CollectMarketBrowserRows() end) -- starts the background build
measure("craft evaluation", function() pe:BuildCraftOpportunityRows({}) end)
startOver()
measure("daily rollup (next day)", function()
	Stubs.clock.now = Stubs.clock.now + 24 * 3600
	pe:RollupDailyAuctionHistory()
end)
collectgarbage("collect")
print(string.format("memory in use at the end: %.0f MB", collectgarbage("count") / 1024))
