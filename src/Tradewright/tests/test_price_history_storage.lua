-- Run with: lua5.1 tests/test_price_history_storage.lua (from Tradewright root)
-- How long prices are kept: hourly prices give way to daily ones, old days become weeks, and the
-- saved file is trimmed before it grows past what the game can load.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."
local repo = root .. "/.."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local DAY, HOUR = 86400, 3600
local NOW = 20200 * DAY + 10 * HOUR
_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
_G.C_Timer = { After = function(_, callback) callback() end }
_G.CreateFrame = function() return {} end
_G.GetServerTime = function() return NOW end
_G.GetCurrentRegion = function() return 3 end
_G.GetNormalizedRealmID = function() return 1084 end
local clock = 0
_G.debugprofilestop = function()
	clock = clock + 1
	return clock
end

local pe = {}
local function load(path)
	assert(loadfile(repo .. "/" .. path))("Tradewright", pe)
end
for _, path in ipairs({
	"Tradewright/src/core/Tradewright.lua", "Tradewright/src/util/Tradewright_ForeverLogic.lua",
	"Tradewright/src/util/Tradewright_SavedFormatLogic.lua", "Tradewright/src/util/Tradewright_DailyPackLogic.lua",
	"Tradewright/src/util/Tradewright_MarketSignals.lua", "Tradewright/src/util/Tradewright_MarketLogic.lua",
	"Tradewright/src/util/Tradewright_AuctionFormatLogic.lua", "Tradewright/src/util/Tradewright_CoreHelpers.lua",
	"Tradewright/src/util/Tradewright_Util.lua", "Tradewright/src/core/Tradewright_Data.lua",
	"Tradewright/src/core/Tradewright_SavedSize.lua",
}) do
	load(path)
end
for _, path in ipairs(dofile(root .. "/tests/auction_data_files.lua")(repo)) do
	load(path)
end
for _, file in ipairs({ "Tradewright_PriceSteps.lua", "Tradewright_PriceHistory.lua", "Tradewright_AuctionStorageGuard.lua" }) do
	load("Tradewright_AuctionData/src/modules/" .. file)
end
local DP, SFL = pe.DailyPackLogic, pe.SavedFormatLogic
local printed = {}
pe.PrintMessage = function(_, text) printed[#printed + 1] = text end
pe.DebugLog = function() end
pe.GetSetting = function(_, _, default) return default end
-- The guard keeps its last count in the saved meta table.
pe.baseDb = { meta = {} }
local KEY = "3:1084:2589"

local function freshAuction()
	TradewrightAuctionDB = { auction = {} }
	pe.db = { auction = TradewrightAuctionDB.auction, settings = { auction = { historyRetentionDays = 7 } } }
	pe:GetState().auctionHistoryTrimmedAt = nil
	pe:ClearDailyPriceCache()
	return pe:InitAuctionDB()
end

-- Hourly prices go after the retention, but never before the daily rollup has them. Latest prices
-- (snapshot rows) stay a month whatever the hourly setting.
local auction = freshAuction()
local today = pe.MarketSignals.DayStart(NOW)
auction.history.dailyThrough = today - 12 * DAY
auction.history.hourly[KEY] = {
	[tostring(today - 20 * DAY)] = { m = 1, l = 1, n = 1, q = 1, a = 1 }, -- rolled up and past the retention
	[tostring(today - 10 * DAY)] = { m = 2, l = 2, n = 1, q = 1, a = 2 }, -- past the retention, not rolled up yet
	[tostring(today - DAY)] = { m = 3, l = 3, n = 1, q = 1, a = 3 },
}
auction.snapshot.items[KEY] = { p = 5, t = NOW - 20 * DAY, s = "classic_full" }
auction.snapshot.items["3:1084:9"] = { p = 5, t = NOW - 40 * DAY, s = "classic_full" }
pe:TrimAuctionHistory()
local hours = auction.history.hourly[KEY]
check("Latest price: kept 30 days though hourly prices are kept 7", auction.snapshot.items[KEY] ~= nil
	and auction.snapshot.items["3:1084:9"] == nil)
check("Hourly: an hour past the retention that is in daily prices goes", hours[tostring(today - 20 * DAY)] == nil)
check("Hourly: an hour not rolled up yet stays, however old", hours[tostring(today - 10 * DAY)] ~= nil and hours[tostring(today - DAY)] ~= nil)

-- The login rollup: new days in, old days into weeks, days past the retention out.
auction = freshAuction()
local oldDays = {}
for back = 1, 400 do
	oldDays[today - back * DAY] = { p = 1000 + back, lo = 900, hi = 1100 + back, q = 5, n = 1 }
end
auction.history.dailyPacked[KEY] = DP.Pack(oldDays)
auction.history.dailyThrough = today - DAY
auction.history.hourly[KEY] = { [tostring(today - DAY + 2 * HOUR)] = { m = 500, x = 500, l = 500, n = 1, q = 3, a = 500 } }
pe:RollupDailyAuctionHistory()
local days = DP.Unpack(auction.history.dailyPacked[KEY])
local foldLine = DP.WeekStart(today - pe.DAILY_POINT_DAYS * DAY)
local wrong, weeks = 0, 0
for at, entry in pairs(days) do
	if entry.d then
		weeks = weeks + 1
		wrong = wrong + ((at >= foldLine or at ~= DP.WeekStart(at)) and 1 or 0)
	elseif at < foldLine then
		wrong = wrong + 1
	end
end
check("Rollup: yesterday comes in from hourly prices", days[today - DAY] and days[today - DAY].p == 500)
check("Rollup: days older than 90 days are kept as weeks", weeks > 0 and wrong == 0, wrong)
local oldest = DP.OldestDay(auction.history.dailyPacked[KEY])
check("Rollup: nothing older than the kept days is kept", oldest >= DP.WeekStart(today - pe.DAILY_RETENTION_DEFAULT_DAYS * DAY), oldest)
check("Rollup: a day 89 days back is still a day", days[today - 89 * DAY] and not days[today - 89 * DAY].d)
check("Price days: an item not in the index has none", pe:GetItemPriceDays(2589) == 0)
auction.indexes.byItemID["2589"] = { [KEY] = true }
pe:ClearDailyPriceCache()
check("Price days: days and the days weeks hold", pe:GetItemPriceDays(2589) >= pe.DAILY_RETENTION_DEFAULT_DAYS - 7,
	pe:GetItemPriceDays(2589))

-- The item details graph: hours while they are kept, days before them.
local series = pe:GetAuctionPriceSeries(2589, today - 30 * DAY)
check("Graph: days before the oldest hour are points too", #series >= 29 and series[1].at >= today - 30 * DAY
	and series[#series].at == today - DAY + 2 * HOUR, #series)
local hourPoints = 0
for _, point in ipairs(series) do
	hourPoints = hourPoints + ((point.at % DAY ~= 0) and 1 or 0)
end
check("Graph: the day with hours is not drawn twice", hourPoints == 1)

-- The size guard: oldest hourly days first, then daily days, until the file is well under the limit.
auction = freshAuction()
auction.history.dailyThrough = today
auction.history.dailyPacked[KEY] = DP.Pack({ [today - 3 * DAY] = { p = 1 } })
for back = 1, 5 do
	auction.history.hourly["item" .. back] = {}
	for hour = 0, 23 do
		local price = back * 1000 + hour
		auction.history.hourly["item" .. back][tostring(today - back * DAY + hour * HOUR)] = { m = price, x = price + 1, l = price + 2,
			n = 1, q = price + 3, a = price + 4, t = price + 5 }
	end
end
auction.history.hourly.today = { [tostring(today + HOUR)] = { m = 7, l = 7, n = 1, q = 1, a = 7 } }
local realLimit = SFL.CONSTANT_LIMIT
-- As the guard counts: without the item index, which is not saved.
local function countNow()
	return SFL.CountConstants({ TradewrightAuctionDB = TradewrightAuctionDB }, nil, nil, pe:UnsavedTables())
end
SFL.CONSTANT_LIMIT = math.floor(countNow() / 0.9) -- the file at 90 % of a smaller limit
pe:GuardAuctionStorage()
local share = countNow() / SFL.CONSTANT_LIMIT
check("Guard: the file ends under 70 %", share <= 0.7, share)
check("Guard: the oldest hourly day goes first", auction.history.hourly.item5 == nil and auction.history.hourly.item1 ~= nil)
check("Guard: today's prices stay", auction.history.hourly.today ~= nil)
check("Guard: the player is told", #printed == 1 and printed[1]:find("hourly prices"), printed[1])
check("Guard: Settings shows the share", pe:GetSavedPriceShareText():find("%d+%%"))
printed = {}
SFL.CONSTANT_LIMIT = countNow() * 10
pe:GuardAuctionStorage()
check("Guard: a file well under the limit is left alone", #printed == 0 and auction.history.hourly.item1 ~= nil)

-- With hourly prices down to the rolled-up days, the items seen longest ago go, not old days.
auction = freshAuction()
auction.history.dailyThrough = today
for index = 1, 300 do
	local key = "3:1084:" .. (5000 + index)
	auction.snapshot.items[key] = { p = 100000 + index, h = 200000 + index, t = today - index * HOUR, s = "classic_full" }
	auction.history.dailyPacked[key] = DP.Pack({ [today - (index + 1) * DAY] = { p = 100000 + index }, [today - 400 * DAY] = { p = 7 } })
end
auction.snapshot.items["3:1084:9999"] = { p = 3, t = today + HOUR, s = "classic_full" }
auction.indexes.byItemID = nil
pe:InitAuctionDB()
printed = {}
SFL.CONSTANT_LIMIT = math.floor(countNow() / 0.9)
pe:GuardAuctionStorage()
check("Guard: then the items seen longest ago are removed, until under 70 %", countNow() / SFL.CONSTANT_LIMIT <= 0.7
	and auction.snapshot.items["3:1084:5300"] == nil and auction.snapshot.items["3:1084:5001"] ~= nil)
check("Guard: the items kept keep all their days", DP.Unpack(auction.history.dailyPacked["3:1084:5001"])[today - 400 * DAY] ~= nil)
check("Guard: an item seen today stays", auction.snapshot.items["3:1084:9999"] ~= nil)
check("Guard: the item index follows", auction.indexes.byItemID["5300"] == nil and auction.indexes.byItemID["5001"] ~= nil)
check("Guard: the player is told about the items", printed[1] and printed[1]:find("items seen longest ago"), printed[1])

-- At a login on a day already rolled up, the guard counts only without a saved count or near the limit.
local function guardAtLogin(savedShare)
	auction = freshAuction()
	auction.history.dailyThrough = today
	for back = 1, 3 do
		auction.history.hourly["login" .. back] = { [tostring(today - back * DAY)] = { m = back, l = back, n = 1, q = 1 } }
	end
	SFL.CONSTANT_LIMIT = math.floor(countNow() / 0.9)
	pe.baseDb.meta.savedFileShares = { Tradewright_AuctionData = savedShare }
	pe:RollupDailyAuctionHistory()
	return auction.history.hourly.login3 == nil
end
check("Guard at login: a saved count under 70 % is trusted", not guardAtLogin(0.5))
check("Guard at login: without a saved count the file is counted", guardAtLogin(nil))
check("Guard at login: a saved count over 70 % is counted again", guardAtLogin(0.75))
check("Guard: the count is saved, rounded", pe.baseDb.meta.savedFileShares.Tradewright_AuctionData * 1000 % 1 == 0)
SFL.CONSTANT_LIMIT = realLimit

-- The daily pass runs a few listings a frame. A logout halfway leaves `dailyThrough` where it was, so
-- the next login runs it again, and each day is still there once.
local timers = {}
_G.C_Timer.After = function(_, callback) timers[#timers + 1] = callback end
local function runFrame()
	local callback = table.remove(timers, 1)
	if callback then
		callback()
	end
	return callback ~= nil
end
auction = freshAuction()
auction.history.dailyThrough = today - 2 * DAY
for index = 1, 40 do
	auction.history.hourly["pass" .. index] = { [tostring(today - DAY + HOUR)] = { m = index, l = index, n = 1, q = 1 } }
	auction.history.dailyPacked["pass" .. index] = DP.Pack({ [today - 3 * DAY] = { p = index } })
end
pe:RollupDailyAuctionHistory()
runFrame()
runFrame()
local rolledSoFar = 0
for index = 1, 40 do
	rolledSoFar = rolledSoFar + (DP.Unpack(auction.history.dailyPacked["pass" .. index])[today - DAY] and 1 or 0)
end
check("Daily pass: starts on the next frame and takes a few listings a frame", rolledSoFar > 0 and rolledSoFar < 40, rolledSoFar)
check("Daily pass: the day is not marked done before the end", auction.history.dailyThrough == today - 2 * DAY)
check("Daily pass: readers see yesterday either way", pe:GetDailyPriceHistory("pass40")[today - DAY] ~= nil)
timers = {}
pe:GetState().dailyPassRunning = nil -- what a new session starts with
_G.C_Timer.After = function(_, callback) callback() end
pe:RollupDailyAuctionHistory()
local twice = 0
for index = 1, 40 do
	local text = auction.history.dailyPacked["pass" .. index]
	twice = twice + ((select(2, text:gsub(";", "")) ~= 1) and 1 or 0)
end
check("Daily pass: run again after a logout, every listing has its two days once", twice == 0, twice)
check("Daily pass: then the day is marked done", auction.history.dailyThrough == today)

-- A shorter "Keep prices for" trims at once, without waiting for the next day.
auction.history.dailyPacked.old = DP.Pack({ [today - 150 * DAY] = { p = 1 }, [today - 3 * DAY] = { p = 2 } })
local keepDays = pe.DAILY_RETENTION_DEFAULT_DAYS
pe.GetSetting = function(_, path, default) return path == "auction.dailyRetentionDays" and keepDays or default end
pe:RollupDailyAuctionHistory()
check("Keep prices for: a login on a day already rolled up changes nothing", DP.OldestDay(auction.history.dailyPacked.old) < today - 100 * DAY)
keepDays = 120
pe:TrimDailyHistoryNow()
check("Keep prices for: shortening it trims at once", DP.OldestDay(auction.history.dailyPacked.old) >= today - 120 * DAY
	and DP.Unpack(auction.history.dailyPacked.old)[today - 3 * DAY] ~= nil)

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All price history storage checks passed")
