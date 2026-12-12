-- Run with: lua5.1 tests/test_server_data_rules.lua (from Tradewright root); npm test runs it too.
-- How the pack weighs the player's own data against the server's (Tradewright_Data):
--   auction values per item and market: the fresher of the own scan and the server's row, whole;
--   the usual price: the player's own once it rests on 7 days, else the server's;
--   price history: one source a day, the player's own days kept, the server's filling the rest;
-- and that none of it is ever written into a saved table.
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

local function load(pe, path)
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

local function loadDataAddon(calls)
	_G.TradewrightData, _G.TradewrightDataDB = nil, nil
	local chunk = assert(loadfile(root .. "/../Tradewright_Data/Tradewright_Data.lua"))
	chunk("Tradewright_Data", {})
	for _, call in ipairs(calls) do
		TradewrightData.Load(unpack(call))
	end
end

-- A table as text with its keys sorted, so two tables compare equal exactly when every key and value does.
local function serialize(value)
	if type(value) ~= "table" then
		return type(value) .. ":" .. tostring(value)
	end
	local keys = {}
	for key in pairs(value) do
		keys[#keys + 1] = key
	end
	table.sort(keys, function(a, b) return serialize(a) < serialize(b) end)
	local parts = {}
	for _, key in ipairs(keys) do
		parts[#parts + 1] = serialize(key) .. "=" .. serialize(value[key])
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local DAY = 86400
local L = setmetatable({}, { __index = function(_, text) return text end })

-- ---------- Pure rules ----------
do
	local pe = {}
	load(pe, "/src/util/Tradewright_ServerDataLogic.lua")
	local SDL = pe.ServerDataLogic
	local own = { price = 100, quantity = 3, seenAt = 50 }
	local server = { price = 200, quantity = 9, seenAt = 60 }
	local chosen, side = SDL.Fresher(own, server)
	check("Fresher: the newer server row wins whole", chosen == server and side == "server" and chosen.quantity == 9)
	chosen, side = SDL.Fresher({ price = 100, quantity = 3, seenAt = 70 }, server)
	check("Fresher: the newer own scan wins whole", side == "own" and chosen.price == 100 and chosen.quantity == 3)
	chosen, side = SDL.Fresher({ price = 100, quantity = 3, seenAt = 60 }, server)
	check("Fresher: a tie goes to the own scan", side == "own" and chosen.price == 100)
	check("Fresher: one side only", select(2, SDL.Fresher(nil, server)) == "server" and select(2, SDL.Fresher(own, nil)) == "own"
		and SDL.Fresher(nil, nil) == nil)

	local usual, fromServer = SDL.PickUsualPrice({ usual = 80, days = 7 }, 120)
	check("Usual: own of 7 days wins", usual.usual == 80 and not fromServer)
	usual, fromServer = SDL.PickUsualPrice({ usual = 80, days = 6 }, 120)
	check("Usual: the server's beats fewer own days", usual.usual == 120 and fromServer)
	usual, fromServer = SDL.PickUsualPrice({ usual = 80, days = 3 }, nil)
	check("Usual: own of fewer days without a server one", usual.usual == 80 and not fromServer)
	check("Usual: neither", SDL.PickUsualPrice(nil, nil) == nil)

end

-- ---------- The pack with own and server data ----------
local REALM, ITEM, OTHER_ITEM, NPC, ORE = "3:1084", 2589, 2590, 1234, 2770
local today = 20000
local now = today * DAY + 3600
local LISTING = REALM .. ":" .. ITEM

local function newPack()
	_G.time = function() return now end
	_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
	_G.GetServerTime = function() return now end
	local pe = { L = L, IS_RETAIL = true, DAILY_POINT_DAYS = 90, DAILY_RETENTION_DEFAULT_DAYS = 180 }
	for _, file in ipairs({ "Tradewright_CoreHelpers.lua", "Tradewright_DailyPackLogic.lua", "Tradewright_MarketSignals.lua",
		"Tradewright_ForeverLogic.lua", "Tradewright_ServerDataLogic.lua", "Tradewright_PersonalRestoreLogic.lua",
		"Tradewright_TooltipLogic.lua", "Tradewright_SourceLogic.lua", "Tradewright_SourceShipping.lua",
		"Tradewright_SalvageLogic.lua", "Tradewright_DensityLogic.lua", "Tradewright_NpcInfoLogic.lua" }) do
		load(pe, "/src/util/" .. file)
	end
	pe.SALVAGE_DATA = { retail = {} }
	pe.SOURCE_DATA = { npcs = { [NPC] = { name = "Shipped name", places = { { 1, 0.1, 0.1 } } } }, collected = { builder = 3 } }
	local state = { auctionDataRevision = 1 }
	function pe:Now() return now end
	function pe:GetState() return state end
	function pe:InitAuctionDB() return TradewrightAuctionDB end
	function pe:IsCurrentMarketListing(key) return key:sub(1, #REALM) == REALM end
	function pe:GetSetting(_, default) return default end
	function pe:BuildAuctionStorageKey(itemID, scope)
		return scope == "commodity" and ("3:" .. itemID) or (REALM .. ":" .. itemID)
	end
	function pe:GetCharacterKey() return "Ann-Realm" end
	load(pe, "/src/modules/Tradewright_ServerData.lua")
	load(pe, "/src/modules/Tradewright_Sources.lua")
	load(pe, "/../Tradewright_AuctionData/src/modules/Tradewright_PriceHistory.lua")
	load(pe, "/../Tradewright_Professions/src/modules/Tradewright_Integrations.lua")
	return pe
end

-- The player's saved files: two own days of history, an own snapshot, own sightings.
local function savedFiles()
	local pe = { }
	load(pe, "/src/util/Tradewright_DailyPackLogic.lua")
	_G.TradewrightAuctionDB = {
		snapshot = { items = { [LISTING] = { p = 500, q = 4, t = now - 7200 } }, commodities = {} },
		history = { hourly = {}, dailyThrough = today * DAY,
			dailyPacked = { [LISTING] = pe.DailyPackLogic.Pack({ [(today - 1) * DAY] = { p = 50 }, [(today - 3) * DAY] = { p = 70 } }) } },
		indexes = { byItemID = { [tostring(ITEM)] = { [LISTING] = true } } },
		itemLastScanAt = { [LISTING] = now - 7200 },
	}
	_G.TradewrightSourcesDB = {
		collectorID = "player", epoch = 1,
		npcs = { [NPC] = { name = "Own name", places = { { 1, 0.5, 0.5 } }, seenAtOnce = { [1] = 2 } } },
		tallies = { [1] = { ["n" .. NPC] = { opened = 4, items = { [ITEM] = 2 } } } },
		yields = { [1] = { ["p:" .. ORE] = { casts = 2, inputs = 10, items = { [774] = 3 } } } },
	}
end

local function communityStore()
	return {
		npcs = { [NPC] = { name = "Community name", places = { { 1, 0.2, 0.2 }, { 1, 0.3, 0.3 }, { 1, 0.4, 0.4 } },
			seenAtOnce = { [1] = 9 }, seenPlaces = { { 1, 0.7, 0.7 } } } },
		tallies = { [0] = { ["n" .. NPC] = { opened = 10, items = { [ITEM] = 1 } } } },
		yields = { [0] = { ["p:" .. ORE] = { casts = 30, inputs = 150, items = { [774] = 15 } } } },
		dungeons = { [0] = { [33] = { runs = 5, seen = {}, looted = { [NPC] = 10 } } } }, instances = { [33] = "Deadmines" },
		collected = {},
	}
end

local SERVER_UPDATED = now - 600
local function dataFiles()
	loadDataAddon({
		{ "market", REALM, SERVER_UPDATED, ITEM .. ",900,12,1000,,;" .. OTHER_ITEM .. ",40,3,45,," },
		{ "history", REALM, SERVER_UPDATED, ITEM .. "," .. (today - 1) .. ":999|" .. (today - 2) .. ":60;" .. OTHER_ITEM .. "," .. (today - 1) .. ":41" },
		{ "community", "retail", SERVER_UPDATED, communityStore() },
	})
end

-- Auction values: the fresher side, whole; the history merged per day; the usual price from own days.
do
	savedFiles()
	dataFiles()
	local pe = newPack()
	function pe:GetItemEconomySummary(itemID)
		local snap = itemID == ITEM and TradewrightAuctionDB.snapshot.items[LISTING]
		return snap and { lastPrice = snap.p, lastSeenAt = snap.t, snapshot = { sampleSize = snap.q } } or {}
	end
	local price, source, seenAt, quantity = pe:GetMarketEstimateCopper(ITEM)
	check("Values: the server's newer row wins whole", price == 900 and source == "server" and seenAt == SERVER_UPDATED and quantity == 12)
	TradewrightAuctionDB.snapshot.items[LISTING].t = now - 60
	local _
	price, source, _, quantity = pe:GetMarketEstimateCopper(ITEM)
	check("Values: a newer own scan wins whole, its own quantity", price == 500 and source:find("cache") and quantity == 4)
	TradewrightAuctionDB.snapshot.items[LISTING].t = SERVER_UPDATED
	check("Values: a tie goes to the own scan", select(2, pe:GetMarketEstimateCopper(ITEM)):find("cache") ~= nil)
	TradewrightAuctionDB.snapshot.items[LISTING].t = now - 7200

	load(pe, "/../Tradewright_Professions/src/modules/Tradewright_ItemTooltip.lua")
	function pe:GetAuctionCut() return 0.05 end
	function pe:ApplyAhCutToSaleCopper(copper) return copper and copper * 0.95 or nil end
	function pe:GetItemProtectionKeep() return nil end
	local summary = pe:BuildItemGoldSummary(ITEM)
	check("Tooltip: the server's newer price, its quantity and age", summary.price == 900 and summary.listed == 12
		and summary.priceFromServer and summary.priceAge == 600)
	local header = pe.TooltipLogic.BuildLines(summary, { money = tostring, moneyShort = tostring, number = tostring }).header.right
	check("Tooltip: the header names the server", header == "Server, 10 min ago", header)
	check("Tooltip: the server's usual price beats two own days", summary.average == 1000 and summary.usualFromServer)
	TradewrightAuctionDB.snapshot.items[LISTING].t = now - 60
	summary = pe:BuildItemGoldSummary(ITEM)
	check("Tooltip: a newer own scan, whole", summary.price == 500 and summary.listed == 4 and not summary.priceFromServer)
	TradewrightAuctionDB.snapshot.items[LISTING].t = now - 7200

	local merged, filled = pe:GetMergedDailyPriceHistory(LISTING)
	check("History: the own day stays, the server fills the missing one", merged[(today - 1) * DAY].p == 50
		and merged[(today - 2) * DAY].p == 60 and merged[(today - 2) * DAY].server and merged[(today - 3) * DAY].p == 70 and filled == 1)
	local series = pe:GetAuctionPriceSeries(ITEM)
	local filledPoint
	for _, point in ipairs(series) do
		filledPoint = filledPoint or (point.server and point)
	end
	check("History: the item's price series shows the filled day", #series == 3 and filledPoint and filledPoint.at == (today - 2) * DAY
		and filledPoint.last == 60)
	-- GetDailyPriceHistory fills days without a scan from the server, so the usual price counts them too.
	check("Usual price: the server's day fills in", pe:GetEarlyUsualPrice(LISTING).days == 3)
	local neverScanned = pe:GetAuctionPriceSeries(OTHER_ITEM)
	check("History: an item never scanned shows the server's days", #neverScanned == 1 and neverScanned[1].last == 41
		and neverScanned[1].at == (today - 1) * DAY)
end

-- Sightings: the record gates compare with the player's own data, so it keeps growing.
do
	savedFiles()
	dataFiles()
	local pe = newPack()
	check("Gates: a count the community beats is still recorded", pe:RecordSeenAtOnce(NPC, 1, 5)
		and TradewrightSourcesDB.npcs[NPC].seenAtOnce[1] == 5)
	check("Gates: a smaller own count is not", not pe:RecordSeenAtOnce(NPC, 1, 3))
	check("Gates: a seen place the community has is recorded", pe:RecordSeenPlace(NPC, nil, { mapID = 1, x = 0.7, y = 0.7 })
		and #TradewrightSourcesDB.npcs[NPC].seenPlaces == 1)
	check("Gates: seen in a window", pe:RecordSeenInWindow(NPC, 1, 4) and TradewrightSourcesDB.npcs[NPC].seenInWindow[1] == 4)
	check("Gates: an NPC reading is compared with the own data", pe:RecordNpcReading(NPC, "Own name",
		{ build = 1, version = "1.0", level = 12, health = 300 }) and TradewrightSourcesDB.npcs[NPC].level ~= nil)
	check("Read: the community knows the NPC best", pe:GetNpcDetails(NPC) ~= nil and pe:GetSeenAtOnce(NPC, 1) == 9)
	local savedNpc = serialize(TradewrightSourcesDB.npcs[NPC])
	pe.SourceLogic.Prune(TradewrightSourcesDB, pe.SOURCE_DATA)
	check("Prune: a player the shipped data was not built from keeps everything", serialize(TradewrightSourcesDB.npcs[NPC]) == savedNpc)
end

-- Reading everything changes no saved table.
do
	savedFiles()
	dataFiles()
	_G.TradewrightDataDB = { personalApplied = {} }
	local pe = newPack()
	function pe:GetItemEconomySummary() return { lastPrice = 500, lastSeenAt = now - 7200, snapshot = { sampleSize = 4 } } end
	pe.SourceLogic.EnsureStore(TradewrightSourcesDB) -- what the first use does anyway
	local before = serialize({ TradewrightAuctionDB, TradewrightSourcesDB, TradewrightDataDB })
	for _, itemID in ipairs({ ITEM, OTHER_ITEM }) do
		pe:GetMarketEstimateCopper(itemID)
		pe:GetAuctionPriceSeries(itemID)
		pe:GetDropSources(itemID)
		pe:GetSellers(itemID)
	end
	pe:GetMergedDailyPriceHistory(LISTING, (today - 30) * DAY)
	pe:GetUsualPrice(LISTING)
	pe:GetSellsPerDay(LISTING)
	pe:GetLootTallies()
	pe:GetNpcDetails(NPC)
	pe:GetSeenPlaces(NPC)
	pe:GetNpcsSeen(1)
	pe:GetSeenAtOnce(NPC, 1)
	pe:GetDungeon(33)
	pe:GetDungeonNamesByNpc()
	pe:DescribeLootSource("n" .. NPC)
	pe:GetSalvageYield("prospect", { itemID = ORE })
	pe:GetSalvageSources(774)
	pe.SourceLogic.Prune(TradewrightSourcesDB, pe.SOURCE_DATA)
	local after = serialize({ TradewrightAuctionDB, TradewrightSourcesDB, TradewrightDataDB })
	check("Saved tables: byte for byte the same after every read", after == before)
	check("Read: the yield of the strongest dataset", pe:GetSalvageYield("prospect", { itemID = ORE }).basis == "community")
	check("Read: dungeon runs of one dataset", pe:GetDungeon(33).runs == 5)
	check("Read: loot of the dataset that opened it most", pe:GetLootTallies()["n" .. NPC].opened == 10
		and pe:GetLootTallies()["n" .. NPC].dataset == "community")
end

if failed > 0 then
	print(failed .. " server data rule check(s) failed")
	os.exit(1)
end
print("All server data rule checks passed")
