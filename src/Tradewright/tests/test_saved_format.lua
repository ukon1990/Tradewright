-- Run with: lua5.1 tests/test_saved_format.lua (from Tradewright root)
-- Format versions of the saved files: which steps run for data from an older version, and how many
-- constants a saved table costs against the limit the game loads.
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
for _, path in ipairs({
	"/src/core/Tradewright.lua", "/src/util/Tradewright_ForeverLogic.lua", "/src/util/Tradewright_SavedFormatLogic.lua",
	"/src/util/Tradewright_DailyPackLogic.lua", "/src/util/Tradewright_MarketSignals.lua", "/src/util/Tradewright_MarketLogic.lua",
	"/src/util/Tradewright_AuctionFormatLogic.lua", "/src/util/Tradewright_InventoryFormatLogic.lua",
	"/src/core/Tradewright_DataInit.lua", "/src/core/Tradewright_SavedFormat.lua",
}) do
	assert(loadfile(root .. path))("Tradewright", pe)
end
local SFL = pe.SavedFormatLogic

-- The runner
local order = {}
local steps = {
	function(saved) order[#order + 1] = 1; saved.one = true end,
	function(saved) order[#order + 1] = 2; saved.two = true end,
	function(saved) order[#order + 1] = 3; saved.three = true end,
}
local old = {}
local result = SFL.Migrate(old, steps)
check("Runner: data without a version goes through every step, in order",
	table.concat(order, ",") == "1,2,3" and old.formatVersion == 3 and old.three and #result.ran == 3)

order = {}
local atOne = { formatVersion = 1 }
SFL.Migrate(atOne, steps)
check("Runner: version 1 runs steps 2 and 3 only", table.concat(order, ",") == "2,3" and atOne.formatVersion == 3 and not atOne.one)

order = {}
result = SFL.Migrate(atOne, steps)
check("Runner: up-to-date data runs nothing", #order == 0 and #result.ran == 0 and atOne.formatVersion == 3)

local newer = { formatVersion = 9, kept = "as is" }
result = SFL.Migrate(newer, steps)
check("Runner: data from a newer version is left untouched", result.newer and newer.formatVersion == 9 and newer.kept == "as is"
	and #result.ran == 0)

local broken = { formatVersion = 0 }
result = SFL.Migrate(broken, { function() end, function() error("bad data") end, function(saved) saved.after = true end })
check("Runner: a failing step stops there and keeps the version before it",
	result.failed == 2 and broken.formatVersion == 1 and not broken.after and tostring(result.err):find("bad data"))

local fresh = {}
SFL.Stamp(fresh, steps)
check("Runner: new data is marked as the newest version", fresh.formatVersion == 3)

-- Saved files when their addon loads
TradewrightDB = nil
pe:MigrateSavedFiles("Tradewright")
check("Load: a new saved file starts at the newest version",
	TradewrightDB and TradewrightDB.formatVersion == #SFL.STEPS.TradewrightDB
	and TradewrightSourcesDB and TradewrightSourcesDB.formatVersion == #SFL.STEPS.TradewrightSourcesDB)

TradewrightDB = { settings = { opportunities = { minProfitGold = 3 } } }
pe:MigrateSavedFiles("Tradewright")
check("Load: an old base file keeps its profit floor, now in copper",
	TradewrightDB.settings.opportunities.minProfitCopper == 30000 and TradewrightDB.formatVersion == #SFL.STEPS.TradewrightDB)
check("Load: the update is reported once at login", pe.savedFormatResults and pe.savedFormatResults[1].name == "TradewrightDB")
local printed = {}
pe.PrintMessage = function(_, text) printed[#printed + 1] = text end
pe.DebugLog = function() end
pe:ReportSavedFormatResults()
check("Load: an update without problems prints nothing", #printed == 0 and pe.savedFormatResults == nil)

TradewrightDB = { formatVersion = 99 }
pe:MigrateSavedFiles("Tradewright")
pe:ReportSavedFormatResults()
check("Load: a file from a newer version gets one chat line", #printed == 1 and printed[1]:find("TradewrightDB"))

-- Auction step 1: the storage key repair, once
pe.BuildAuctionStorageKey = function(_, itemID) return "3:1084:" .. itemID end
local brokenKey = "3:1084:table: 0x1234"
local function auctionWithBrokenKey(storageKeyVersion)
	return {
		auction = {
			storageKeyVersion = storageKeyVersion,
			snapshot = { items = { [brokenKey] = { p = 50, t = 10 } } },
			history = { hourly = {} },
			indexes = { byItemID = { ["2589"] = { [brokenKey] = true } } },
		},
	}
end
local repaired = auctionWithBrokenKey(nil)
SFL.Migrate(repaired, SFL.STEPS.TradewrightAuctionDB, pe)
check("Auction: data from before the repair is repaired", repaired.auction.snapshot.items["3:1084:2589"]
	and repaired.auction.snapshot.items[brokenKey] == nil and repaired.auction.storageKeyVersion == nil)
local done = auctionWithBrokenKey(2)
done.auction.snapshot.items[brokenKey] = nil
done.auction.indexes.byItemID["2589"] = { ["3:1084:2589"] = true }
done.auction.snapshot.items["3:1084:2589"] = { p = 70, t = 20 }
SFL.Migrate(done, SFL.STEPS.TradewrightAuctionDB, pe)
check("Auction: data the repair already went through keeps its entries",
	done.auction.snapshot.items["3:1084:2589"].p == 70 and done.auction.storageKeyVersion == nil)

-- Base step 2: hourly prices are kept at most 14 days now
local function baseWithHourlyDays(days)
	return { formatVersion = 1, settings = { auction = { historyRetentionDays = days } } }
end
for _, case in ipairs({ { 90, 14 }, { 30, 14 }, { 14, 14 }, { 7, 7 } }) do
	local base = baseWithHourlyDays(case[1])
	SFL.Migrate(base, SFL.STEPS.TradewrightDB)
	check(string.format("Base: hourly prices kept %d days become %d", case[1], case[2]),
		base.settings.auction.historyRetentionDays == case[2])
end

-- Base step 3: supply rows no longer keep what the character held when they were added
do
	local base = { formatVersion = 2, settings = { supplyList = { rows = {
		{ itemID = 5140, quantity = 20, forCharacter = "Brannoc", heldBefore = 20, stocked = 4 },
	} } } }
	SFL.Migrate(base, SFL.STEPS.TradewrightDB)
	local row = base.settings.supplyList.rows[1]
	check("Base: a supply row loses what was held before and keeps the rest",
		row.heldBefore == nil and row.quantity == 20 and row.stocked == 4 and base.formatVersion >= 3)
	check("Base: saved data without a supply list goes through",
		#SFL.Migrate({ formatVersion = 2 }, SFL.STEPS.TradewrightDB).ran == 2)
end

-- Base step 4: recipe cooldowns saved from the global cooldown are dropped
do
	local base = { formatVersion = 3, characters = {
		["Cali-Void"] = { recipeCooldowns = { [17562] = 100 }, money = 5 }, broken = 1 } }
	SFL.Migrate(base, SFL.STEPS.TradewrightDB)
	check("Base: saved recipe cooldowns are dropped, the rest of the character stays",
		base.characters["Cali-Void"].recipeCooldowns == nil and base.characters["Cali-Void"].money == 5
		and base.formatVersion == 4)
	check("Base: saved data without characters goes through",
		#SFL.Migrate({ formatVersion = 3 }, SFL.STEPS.TradewrightDB).ran == 1)
end

-- A saved auction file from 1.1.0, through every step
local DAY, HOUR = 86400, 3600
local today = 20100 * DAY
local DP, MS, ML = pe.DailyPackLogic, pe.MarketSignals, pe.MarketLogic
local function auctionFrom110()
	return {
		auction = {
			storageKeyVersion = 2,
			history = {
				dailyThrough = today,
				hourly = {
					["3:1084:2589"] = {
						[tostring(today - 2 * HOUR)] = { n = 2, q = 30, w = 4700, l = 160, m = 150, x = 170, t = today - HOUR },
						[tostring(today - 3 * HOUR)] = { count = 1, weightedQty = 3, weightedSum = 1000, last = 333, min = 333, max = 333 },
						[tostring(today - 4 * HOUR)] = { n = 1, q = 0, w = 0, l = 210, m = 210, x = 210 },
					},
				},
				daily = {
					["3:1084:2589"] = {
						[today - DAY] = { p = 150, lo = 140, hi = 180, q = 30, n = 5, s = 2.5, g = 23.5, c = 4 },
						[today - 2 * DAY] = { p = 151, lo = 151, hi = 151, q = 28, n = 1 },
						[tostring(today - 3 * DAY)] = { p = 149, lo = 120, hi = 160, q = 31, n = 2 },
						[today - 4 * DAY] = { s = 3, g = 20, c = 2 },
						[today - 5 * DAY] = { p = 152, lo = 150, hi = 152, q = 29, n = 1 },
					},
				},
			},
			priceSteps = { [2589] = { t = today - DAY, l = { 150, 4, 160, 9 } }, ["2589"] = { t = today - 9 * DAY, l = { 1, 1 } },
				[7777] = { t = today, l = { 5, 1 } } }, -- an item the file has no listing of
			itemLastScanAt = { ["2589"] = today - HOUR },
			snapshot = { items = { ["3:1084:2589"] = { p = 160, t = today - HOUR } } },
			indexes = { byItemID = { ["2589"] = { ["3:1084:2589"] = true } }, byCharacterAuction = { ["Me-Realm"] = { { ts = 1 } } } },
		},
	}
end
local before = auctionFrom110()
local saved = auctionFrom110()
SFL.Migrate(saved, SFL.STEPS.TradewrightAuctionDB, pe)
local history, oldHistory = saved.auction.history, before.auction.history
check("1.1.0 auction: every step ran", saved.formatVersion == #SFL.STEPS.TradewrightAuctionDB)
local hours = history.hourly["3:1084:2589"]
check("1.1.0 auction: an hour keeps its average instead of the weighted sum, in whole copper",
	hours[tostring(today - 2 * HOUR)].a == 157 and hours[tostring(today - 2 * HOUR)].w == nil) -- 4700 / 30 = 156.7
check("1.1.0 auction: an hour saved under the long names is read", hours[tostring(today - 3 * HOUR)].a == 333
	and hours[tostring(today - 3 * HOUR)].m == 333 and hours[tostring(today - 3 * HOUR)].n == 1 and hours[tostring(today - 3 * HOUR)].min == nil)
check("1.1.0 auction: an hour without a sum keeps its last price as average", hours[tostring(today - 4 * HOUR)].a == 210)
-- What 1.1.0 showed for each hour, oldest first: the weighted sum over the quantity, else the last price.
local oldAverages = { 210, 1000 / 3, 4700 / 30 }
local newSeries = ML.BuildMarketHistorySeries(hours)
local sameHours = #newSeries == 3
for index, point in ipairs(newSeries) do
	sameHours = sameHours and math.abs(point.avg - oldAverages[index]) < 1
end
check("1.1.0 auction: the hourly chart shows the same prices, within a copper", sameHours)
check("1.1.0 auction: daily prices are one string per item", history.daily == nil and type(history.dailyPacked["3:1084:2589"]) == "string")
local now = today + HOUR
local oldDays = MS.ItemDays(oldHistory.daily["3:1084:2589"], oldHistory.hourly["3:1084:2589"], today, now)
local newDays = MS.ItemDays(DP.Unpack(history.dailyPacked["3:1084:2589"]), hours, today, now)
local sameDaily = true
for day, entry in pairs(oldDays) do
	for field, value in pairs(entry) do
		sameDaily = sameDaily and newDays[tonumber(day)] and newDays[tonumber(day)][field] == value
	end
end
check("1.1.0 auction: every day reads the same", sameDaily)
local oldUsual, newUsual = MS.UsualPrice(oldDays, now, 14), MS.UsualPrice(newDays, now, 14)
check("1.1.0 auction: the usual price is the same", oldUsual and newUsual and oldUsual.usual == newUsual.usual
	and oldUsual.days == newUsual.days and oldUsual.mad == newUsual.mad)
local oldSells, newSells = MS.SellsPerDay(oldDays, now, 14), MS.SellsPerDay(newDays, now, 14)
check("1.1.0 auction: sales a day are the same", oldSells and newSells and oldSells.perDay == newSells.perDay)
check("1.1.0 auction: price steps keyed by the item's listing, the newer kept", saved.auction.priceSteps["3:1084:2589"].l[3] == 160
	and saved.auction.priceSteps[2589] == nil and saved.auction.priceSteps["2589"] == nil)
check("1.1.0 auction: price steps of an item without a listing go", saved.auction.priceSteps[7777] == nil
	and saved.auction.priceSteps["7777"] == nil)
check("1.1.0 auction: scan times keyed by listing", saved.auction.itemLastScanAt["3:1084:2589"] == today - HOUR
	and saved.auction.itemLastScanAt["2589"] == nil)
check("1.1.0 auction: the item index is left out of the file", saved.auction.indexes.byItemID == nil)
local rebuilt = pe.AuctionFormatLogic.BuildItemIndex(saved.auction, pe.ForeverLogic.ParseItemIDFromStorageKey)
check("1.1.0 auction: the item index comes back from the listings", rebuilt["2589"] and rebuilt["2589"]["3:1084:2589"])
check("1.1.0 auction: the unread copy of auction events is gone", saved.auction.indexes.byCharacterAuction == nil)
local again = SFL.Migrate(saved, SFL.STEPS.TradewrightAuctionDB, pe)
check("1.1.0 auction: migrating again runs nothing", #again.ran == 0)
local reran = auctionFrom110()
for _, step in ipairs(SFL.STEPS.TradewrightAuctionDB) do
	step(reran, pe)
end
local twice = auctionFrom110()
for _, step in ipairs(SFL.STEPS.TradewrightAuctionDB) do
	step(twice, pe)
	step(twice, pe)
end
check("1.1.0 auction: running each step twice changes nothing", twice.auction.history.dailyPacked["3:1084:2589"]
	== reran.auction.history.dailyPacked["3:1084:2589"] and twice.auction.history.hourly["3:1084:2589"][tostring(today - 2 * HOUR)].a == 157)

-- A file whose packing step failed once: logins went on adding days to the packed strings. When the
-- step runs at last, the old days join them and none is lost.
local retried = auctionFrom110()
retried.formatVersion = 2
retried.auction.history.dailyPacked = { ["3:1084:2589"] = DP.Pack({ [today] = { p = 999 } }) }
SFL.Migrate(retried, SFL.STEPS.TradewrightAuctionDB, pe)
local retriedDays = DP.Unpack(retried.auction.history.dailyPacked["3:1084:2589"])
check("1.1.0 auction: a late packing step keeps the days added meanwhile", retriedDays[today] and retriedDays[today].p == 999
	and retriedDays[today - DAY].p == 150 and retriedDays[today - 5 * DAY].p == 152)

-- Step 4 without a saved index (it is left out at logout), and run on its own result.
local noIndex = auctionFrom110()
noIndex.auction.indexes.byItemID = nil
noIndex.auction.priceSteps = { ["2589"] = { t = today, l = { 1, 1 } } }
local step4 = SFL.STEPS.TradewrightAuctionDB[4]
step4(noIndex, pe)
check("Auction step 4: without a saved index, the listings give one", noIndex.auction.priceSteps["3:1084:2589"]
	and noIndex.auction.itemLastScanAt["3:1084:2589"] == today - HOUR)
noIndex.auction.indexes.byItemID = pe.AuctionFormatLogic.BuildItemIndex(noIndex.auction, pe.ForeverLogic.ParseItemIDFromStorageKey)
step4(noIndex, pe)
check("Auction step 4: run again it keeps what is keyed by listing", noIndex.auction.priceSteps["3:1084:2589"]
	and noIndex.auction.itemLastScanAt["3:1084:2589"] == today - HOUR)

-- Auction step 5: Forever prices saved under realm 0 move to the auction house key.
do
	local function foreverAuction()
		return {
			snapshot = { items = { ["3:0:2589"] = { t = 10, p = 5 }, ["3:ah111:2590"] = { t = 30, p = 7 } }, commodities = {} },
			history = { hourly = { ["3:0:2589"] = { ["3600"] = { a = 5 } } }, dailyPacked = { ["3:0:2589"] = "x" } },
			priceSteps = { ["3:0:2589"] = { t = 10 } },
			itemLastScanAt = { ["3:0:2589"] = 10, ["3:ah111:2589"] = 20 },
			lastFullScanAt = { ["3:0"] = 100, ["3:ah111"] = 50 },
			lastFullScanRequestAt = { ["3:0"] = 90 },
		}
	end
	local moved = foreverAuction()
	local count = pe.AuctionFormatLogic.MoveMarket(moved, "3:0", "3:ah111")
	check("Move market: listings go to the house", moved.snapshot.items["3:ah111:2589"].p == 5
		and moved.history.hourly["3:ah111:2589"] and moved.history.dailyPacked["3:ah111:2589"] == "x"
		and moved.priceSteps["3:ah111:2589"] and moved.snapshot.items["3:0:2589"] == nil and count == 5)
	check("Move market: the later scan time stays", moved.itemLastScanAt["3:ah111:2589"] == 20)
	check("Move market: other houses' listings stay", moved.snapshot.items["3:ah111:2590"].p == 7)
	check("Move market: full scan times keep the later", moved.lastFullScanAt["3:ah111"] == 100
		and moved.lastFullScanAt["3:0"] == nil and moved.lastFullScanRequestAt["3:ah111"] == 90)
	check("Move market: run again moves nothing", pe.AuctionFormatLogic.MoveMarket(moved, "3:0", "3:ah111") == 0)

	local twoOld = foreverAuction()
	twoOld.snapshot.items["3:6942:2589"] = { t = 5, p = 99 }
	twoOld.snapshot.items["3:6942:2591"] = { t = 5, p = 8 }
	twoOld.lastFullScanAt["3:6942"] = 40
	pe.AuctionFormatLogic.MoveOldMarkets(twoOld, pe.ForeverLogic.IsOldForeverListing, "3:ah113")
	check("Move old markets: the newer market's price wins", twoOld.snapshot.items["3:ah113:2589"].p == 5)
	local DPL = pe.DailyPackLogic
	local merged = foreverAuction()
	merged.history.hourly["3:6942:2589"] = { ["3600"] = { a = 1 }, ["7200"] = { a = 2 } }
	merged.history.dailyPacked["3:0:2589"] = DPL.Pack({ [DAY * 20] = { p = 10 } })
	merged.history.dailyPacked["3:6942:2589"] = DPL.Pack({ [DAY * 20] = { p = 99 }, [DAY * 10] = { p = 7 } })
	merged.lastFullScanAt["3:6942"] = 40
	pe.AuctionFormatLogic.MoveOldMarkets(merged, pe.ForeverLogic.IsOldForeverListing, "3:ah113")
	local mergedHours = merged.history.hourly["3:ah113:2589"]
	local days = DPL.Unpack(merged.history.dailyPacked["3:ah113:2589"])
	check("Move old markets: hours of both are kept, the newer market's hour wins", mergedHours["3600"].a == 5 and mergedHours["7200"].a == 2)
	check("Move old markets: days of both are kept, the newer market's day wins", days[DAY * 20].p == 10 and days[DAY * 10].p == 7)
	check("Move old markets: every old market moves", twoOld.snapshot.items["3:ah113:2591"].p == 8
		and twoOld.snapshot.items["3:6942:2589"] == nil and twoOld.lastFullScanAt["3:ah113"] == 100)

	local step5 = SFL.STEPS.TradewrightAuctionDB[5]
	local unknown = { auction = foreverAuction() }
	step5(unknown, pe)
	check("Auction step 5: without the house known, nothing moves (login does it)", unknown.auction.snapshot.items["3:0:2589"] ~= nil)
	local known = { auction = foreverAuction() }
	step5(known, { MoveForeverRealmPrices = function(_, auction)
		return pe.AuctionFormatLogic.MoveMarket(auction, "3:0", "3:ah114")
	end })
	check("Auction step 5: with the house known, prices move", known.auction.snapshot.items["3:ah114:2589"] ~= nil)
end

-- A day that would not pack back the same stops the step and changes nothing.
local unpackable = auctionFrom110()
unpackable.formatVersion = 2
unpackable.auction.history.daily["3:1084:2589"][today - DAY].p = "not a number"
local stopped = SFL.Migrate(unpackable, SFL.STEPS.TradewrightAuctionDB, pe)
check("1.1.0 auction: a day that does not pack back stops the step", stopped.failed == 3 and unpackable.formatVersion == 2)
check("1.1.0 auction: and leaves daily prices as they were", unpackable.auction.history.dailyPacked == nil
	and unpackable.auction.history.daily["3:1084:2589"][today - 2 * DAY].p == 151)

-- Inventory step 1: item history with nothing in it
local inventory = {
	itemHistory = {
		["10"] = { crafting = { buckets = {} }, quantity = { buckets = {}, latest = { value = 0 }, latestByChar = { A = { b = 0, t = 0 } } } },
		["11"] = { crafting = { buckets = {} }, quantity = { buckets = {}, latest = { value = 3 }, latestByChar = { A = { b = 3, t = 3 } } } },
		["12"] = { crafting = { buckets = { ["3600"] = { c = 1, s = 5, l = 5 } } }, quantity = { buckets = {} } },
	},
	holdings = { A = { bags = { [21] = 2 }, bank = {} } },
	warbandBank = { bank = { [22] = 1 } },
	ledger = {
		events = { { kind = "sale", itemName = "Sold Sword", itemID = 20 }, { kind = "sale", itemName = "Mailed Name" } },
		itemIDsByName = { ["Sold Sword"] = 20, ["Mailed Name"] = 23, ["Bag Item"] = 21, ["Warband Item"] = 22, ["Seen Once"] = 24 },
	},
}
local inventoryBefore = { ledger = { events = inventory.ledger.events, itemIDsByName = {} }, itemHistory = {},
	holdings = inventory.holdings, warbandBank = inventory.warbandBank }
for name, id in pairs(inventory.ledger.itemIDsByName) do inventoryBefore.ledger.itemIDsByName[name] = id end
for key, row in pairs(inventory.itemHistory) do inventoryBefore.itemHistory[key] = row end
SFL.Migrate(inventory, SFL.STEPS.TradewrightInventoryDB, pe)
check("Inventory: item history with nothing in it goes", inventory.itemHistory["10"] == nil)
check("Inventory: owned items and saved prices stay", inventory.itemHistory["11"] and inventory.itemHistory["12"])
local names = inventory.ledger.itemIDsByName
check("Inventory: every remembered item name stays (mail not opened yet may need it)", names["Sold Sword"] == 20
	and names["Mailed Name"] == 23 and names["Bag Item"] == 21 and names["Warband Item"] == 22 and names["Seen Once"] == 24)
check("Inventory: an owned item counts as owned, the warband bank too", pe.InventoryFormatLogic.IsOwned(inventory.holdings,
	inventory.warbandBank, 21) and pe.InventoryFormatLogic.IsOwned(inventory.holdings, inventory.warbandBank, 22)
	and not pe.InventoryFormatLogic.IsOwned(inventory.holdings, inventory.warbandBank, 24))
local inventoryProblems = {}
pe.InventoryFormatLogic.CompareForReaders(inventoryBefore, inventory, inventoryProblems)
check("Inventory: the migration check finds nothing lost", #inventoryProblems == 0, inventoryProblems[1])

-- Counting constants
check("Count: the global's name, strings and numbers", SFL.CountConstants({ a = 1, b = "x" }, "X") == 5)
check("Count: a number and a string with the same digits count twice", SFL.CountConstants({ [1] = "1", ["k"] = 1 }) == 3)
check("Count: array positions cost nothing", SFL.CountConstants({ 500, 600, 700 }) == 3)
check("Count: keys after a gap in the array cost one each", SFL.CountConstants({ [1] = 5, [3] = 5 }) == 2)
check("Count: one value used many times is one constant", SFL.CountConstants({ { p = 9 }, { p = 9 }, { p = 9 } }) == 2)
local inMemory = { ["76078"] = { ["3:506:76078"] = true } }
check("Count: a table kept only in memory is left out, its key too",
	SFL.CountConstants({ keep = 5, index = inMemory }, nil, nil, { [inMemory] = true }) == 2)
local progressCalls = 0
SFL.CountConstants((function()
	local t = {}
	for i = 1, 5000 do t[i] = i end
	return t
end)(), nil, function() progressCalls = progressCalls + 1 end)
check("Count: reports progress while counting", progressCalls == 2, progressCalls)

-- The count matches what the game's compiler accepts: luac5.1 fails at the same count.
local function compiles(count)
	local path = os.tmpname()
	local file = assert(io.open(path, "w"))
	file:write("X = {")
	for i = 1, count do
		file:write(i + 1000000, ",")
	end
	file:write("}\n")
	file:close()
	local probe = io.popen("luac5.1 -p " .. path .. " 2>&1")
	local output = probe:read("*a")
	probe:close()
	os.remove(path)
	return output == "", output
end
local hasLuac = os.execute("luac5.1 -v > /dev/null 2>&1") == 0
if hasLuac then
	local values = {}
	for i = 1, SFL.CONSTANT_LIMIT - 1 do
		values[i] = i + 1000000
	end
	check("Count: a file at the limit is counted at the limit", SFL.CountConstants(values, "X") == SFL.CONSTANT_LIMIT)
	check("Count: the game's compiler loads a file at the limit", compiles(SFL.CONSTANT_LIMIT - 1))
	check("Count: one constant more and it refuses the file", not compiles(SFL.CONSTANT_LIMIT))
else
	print("SKIP luac5.1 not found: limit not checked against the compiler")
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All saved format checks passed")
