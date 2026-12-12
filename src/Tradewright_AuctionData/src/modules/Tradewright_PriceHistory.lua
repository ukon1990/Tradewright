local _, Tradewright = ...

-- Daily price history and the usual price built from it.
-- `auction.history.dailyPacked[storageKey]` holds an item's days as one string (DailyPackLogic):
-- one point a day for the last DAILY_POINT_DAYS days, one a week before that. Usual prices, sales a
-- day and the weekday pattern look back at most 30 days, so they only ever read days. `auction.history.dailyThrough`
-- is the start of the first day that has not been rolled up yet. Everything that reads an item's days
-- goes through GetDailyPriceHistory, which adds the days still only in hourly history, so the chart,
-- the usual price, sales a day and days of prices always count the same days.

local DAY = 24 * 3600
local MIN_USUAL_DAYS = 5

-- One listing's turn in the daily pass: the finished days of its hourly prices go into its daily
-- ones, days past the retention go, and days older than DAILY_POINT_DAYS become weeks.
local function passListing(history, storageKey, pass)
	local DP = Tradewright.DailyPackLogic
	local text, hourly = history.dailyPacked[storageKey], history.hourly[storageKey]
	if hourly and pass.from < pass.today then
		local days = Tradewright.MarketSignals.DaysFromHours(hourly, pass.from, pass.today)
		if next(days) ~= nil then
			text = DP.AddDays(text, days)
		end
	end
	history.dailyPacked[storageKey] = text and DP.FoldWeeks(DP.DropBefore(text, pass.cutoff), pass.foldBefore)
end

-- Every listing with hourly or daily prices, taken before the pass: scans can add listings meanwhile.
local function passListings(history)
	local keys, seen = {}, {}
	for _, root in ipairs({ history.hourly, history.dailyPacked }) do
		for storageKey in pairs(root) do
			if not seen[storageKey] then
				seen[storageKey] = true
				keys[#keys + 1] = storageKey
			end
		end
	end
	return keys
end

--- Days of daily prices kept (Settings › Auction house).
function Tradewright:GetDailyRetentionDays()
	local days = tonumber(self:GetSetting("auction.dailyRetentionDays", self.DAILY_RETENTION_DEFAULT_DAYS))
	return math.max(self.DAILY_POINT_DAYS, days or self.DAILY_RETENTION_DEFAULT_DAYS)
end

--- Forget decoded days, after the packed strings changed.
function Tradewright:ClearDailyPriceCache()
	self:GetState().dailyPriceCache = nil
end

-- The daily pass, one listing at a time in the background (see RollupDailyAuctionHistory). Until it
-- ends, `dailyThrough` stays where it was, so readers keep adding the hours not rolled up yet and a
-- logout halfway runs it again at the next login (adding a day twice keeps one copy of it).
local function runDailyPass(pe, history, from, today)
	local state = pe:GetState()
	if state.dailyPassRunning then
		return
	end
	state.dailyPassRunning = true
	local pass = { from = from, today = today, cutoff = today - pe:GetDailyRetentionDays() * DAY,
		foldBefore = today - pe.DAILY_POINT_DAYS * DAY }
	pe:RunInBackground(function()
		for _, storageKey in ipairs(passListings(history)) do
			passListing(history, storageKey, pass)
			coroutine.yield()
		end
		return true
	end, function(finished)
		state.dailyPassRunning = nil
		if finished then
			history.dailyThrough = math.max(tonumber(history.dailyThrough) or 0, today)
			pe:ClearDailyPriceCache()
		end
		if pe.GuardAuctionStorage then
			pe:GuardAuctionStorage()
		end
	end, "Daily prices")
end

--- At login: folds every finished day of hourly prices into daily prices, drops days past their
--- retention and folds old days into weeks. That only changes on a new day, so on a day already rolled
--- up it does nothing; `trimNow` runs it anyway, after the player shortened how long prices are kept.
function Tradewright:RollupDailyAuctionHistory(trimNow)
	local auction = self:InitAuctionDB()
	local MS = self.MarketSignals
	if not (auction and MS) then
		return
	end
	self:TrimPriceSteps()
	local today = MS.DayStart(Tradewright:Now())
	local from = tonumber(auction.history.dailyThrough) or 0
	if from < today or trimNow then
		runDailyPass(self, auction.history, from, today)
	elseif self.GuardAuctionStorage then
		self:GuardAuctionStorage(true)
	end
end

--- Trims daily prices at once, after the player shortened how long they are kept.
function Tradewright:TrimDailyHistoryNow()
	self:RollupDailyAuctionHistory(true)
end

--- On how many different days the player has scanned prices, counted up to `limit`: the finished
--- days in daily history, plus today once a full scan ran today (today is rolled up tomorrow).
--- Walking every item's history is slow with little history, so the answer is kept until a new
--- day is rolled up or another full scan ends.
function Tradewright:GetScanDayCount(limit)
	local auction = self:InitAuctionDB()
	if not auction then
		return 0
	end
	local state = self:GetState()
	local lastFullScanAt = self:GetLastFullAuctionScanAt()
	local cacheKey = string.format("%s:%s:%s", tostring(auction.history.dailyThrough), tostring(lastFullScanAt), tostring(limit))
	if state.scanDayCountKey ~= cacheKey then
		local days = self.MarketSignals.CountHistoryDays(auction.history.dailyPacked, limit)
		if lastFullScanAt and lastFullScanAt >= self.MarketSignals.DayStart(Tradewright:Now()) then
			days = days + 1
		end
		state.scanDayCount, state.scanDayCountKey = days, cacheKey
	end
	return state.scanDayCount
end

-- An item's saved days from `fromTs` on (all with nil), decoded once until the strings change.
-- A cached decode from an earlier day serves any later `fromTs`: readers skip days before theirs.
local function savedDays(pe, history, storageKey, fromTs)
	local state = pe:GetState()
	state.dailyPriceCache = state.dailyPriceCache or {}
	local cached = state.dailyPriceCache[storageKey]
	fromTs = fromTs or 0
	if not cached or cached.from > fromTs then
		local text = history.dailyPacked and history.dailyPacked[storageKey]
		cached = { from = fromTs, days = pe.DailyPackLogic.Unpack(text, fromTs > 0 and fromTs or nil) }
		state.dailyPriceCache[storageKey] = cached
	end
	return cached.days
end

--- Every day of one stored listing's prices, today included, keyed by day start (see
--- MarketSignals.ItemDays); weeks older than DAILY_POINT_DAYS carry `d`, the days they hold. With
--- `fromTs`, days before it may be left out. Days the player has no scan of come from the server's
--- daily prices (Tradewright_Data) when it has them, marked `server`. The one source of an item's
--- daily prices; nil without auction data.
function Tradewright:GetDailyPriceHistory(storageKey, fromTs)
	local auction = self:InitAuctionDB()
	if not auction then
		return nil
	end
	local history = auction.history
	local byDay = self.MarketSignals.ItemDays(savedDays(self, history, storageKey, fromTs), history.hourly and history.hourly[storageKey],
		history.dailyThrough, Tradewright:Now())
	return self.AddServerPriceDays and self:AddServerPriceDays(byDay, storageKey, fromTs) or byDay
end

--- An item's daily prices for the chart (GetDailyPriceHistory, server days included) and how many
--- of them came from the server.
function Tradewright:GetMergedDailyPriceHistory(storageKey, fromTs)
	local byDay, serverDays = self:GetDailyPriceHistory(storageKey, fromTs), 0
	for _, day in pairs(byDay or {}) do
		if day.server then
			serverDays = serverDays + 1
		end
	end
	return byDay, serverDays
end

-- Start of the first day a window of `window` days reads.
local function windowStart(window)
	return Tradewright.MarketSignals.DayStart(Tradewright:Now()) - window * DAY
end

-- Signals worked out once per stored listing and kind: `byKind[kind][storageKey]`, false when there is none.
-- Kept until the next scan observation or settings change, for the usual price window read with them.
-- Both are counters, so a lookup costs a few table reads: views ask for every item they list.
local function usualPriceDays(pe)
	return tonumber(pe:GetSetting("auction.usualPriceDays", 14)) or 14
end

-- The cached signals, kept until a scan saves prices or the usual price window changes. Settings
-- change all the time (switching tabs saves the last one), so a new settings revision only reads the
-- window again.
local function signalCache(pe)
	local state = pe:GetState()
	local cache = state.priceSignals
	local dataRevision, settingsRevision = state.auctionDataRevision or 0, state.settingsRevision or 0
	if cache and cache.settingsRevision ~= settingsRevision then
		cache.settingsRevision = settingsRevision
		cache = cache.window == usualPriceDays(pe) and cache or nil
	end
	if not cache or cache.dataRevision ~= dataRevision then
		cache = { dataRevision = dataRevision, settingsRevision = settingsRevision, window = usualPriceDays(pe), byKind = {} }
		state.priceSignals = cache
	end
	return cache
end

local function cachedSignal(pe, kind, storageKey, compute)
	local cache = signalCache(pe)
	local values = cache.byKind[kind]
	if not values then
		values = {}
		cache.byKind[kind] = values
	end
	local value = values[storageKey]
	if value == nil then
		value = compute(pe, storageKey, cache.window) or false
		values[storageKey] = value
	end
	return value or nil
end

-- Units of one item the player sold per day over the window, from the ledger. Rebuilt at most once a minute.
local function ownSalesPerDay(pe, itemID, window)
	if not (itemID and pe.GetSalesSummary) then
		return nil
	end
	local state = pe:GetState()
	local cache = state.ownSalesPerDay
	if not cache or cache.window ~= window or Tradewright:Now() - cache.at > 60 then
		cache = { at = Tradewright:Now(), window = window, byItem = {} }
		for _, item in ipairs(pe:GetSalesSummary(window).items) do
			if tonumber(item.itemID) then
				cache.byItem[tonumber(item.itemID)] = item.units / window
			end
		end
		state.ownSalesPerDay = cache
	end
	return cache.byItem[itemID]
end

local NO_WINDOW_SIGNALS = {}

-- What the usual price window's days of one listing say, read from them once: `usual` (nil with fewer
-- than 5 days), `early` (the same from however many days there are) and `sells` (sales a day, from the
-- scans and own sales, else the server's). Items without any share one empty table.
local function computeWindowSignals(pe, storageKey, window)
	local days, now = pe:GetDailyPriceHistory(storageKey, windowStart(window)), Tradewright:Now()
	local usual = pe.MarketSignals.UsualPrice(days, now, window)
	local itemID = tonumber(pe.ForeverLogic.ParseItemIDFromStorageKey(storageKey))
	local sells = pe.MarketSignals.SellsPerDay(days, now, window, ownSalesPerDay(pe, itemID, window))
		or (pe.GetServerSellsPerDay and pe:GetServerSellsPerDay(storageKey))
	if not (usual or sells) then
		return NO_WINDOW_SIGNALS
	end
	return { usual = usual and usual.days >= MIN_USUAL_DAYS and usual or nil, early = usual, sells = sells }
end

local function windowSignals(pe, storageKey)
	return cachedSignal(pe, "window", storageKey, computeWindowSignals)
end

local function computeWeekdayPattern(pe, storageKey)
	local days = pe:GetDailyPriceHistory(storageKey)
	return { pattern = pe.WeekdayPattern.Build(days), coverage = pe.WeekdayPattern.Coverage(days) }
end

--- Weekday price pattern of one stored listing (see Tradewright_WeekdayPattern.lua) from its daily
--- prices, the server's days included, or nil when they do not show one; and the history it had
--- to go on (WeekdayPattern.Coverage).
function Tradewright:GetWeekdayPattern(storageKey)
	local entry = cachedSignal(self, "weekday", storageKey, computeWeekdayPattern)
	return entry and entry.pattern, entry and entry.coverage
end

--- Usual price of one stored listing: `{ usual, mad, low, high, days }`, or nil with fewer than 5 days.
--- Shared table: read it, do not change it.
function Tradewright:GetUsualPrice(storageKey)
	return windowSignals(self, storageKey).usual
end

-- The server's usual price of a listing (Tradewright_Data, a 7-day median over every player's scans), or nil.
local function serverUsualPrice(pe, storageKey)
	local row = pe.GetServerMarketRow and pe:GetServerMarketRow(storageKey)
	local usual = row and tonumber(row.usualPrice)
	return usual and usual > 0 and usual or nil
end

--- The usual price every view compares a listing's price with: your own once it rests on enough days,
--- else the server's, else your own from fewer days (ServerDataLogic.PickUsualPrice). Returns
--- `{ usual, days, low, high }` (the server's has only `usual`) or nil, and whether it is the server's.
function Tradewright:GetUsualPriceWithServer(storageKey)
	return self.ServerDataLogic.PickUsualPrice(self:GetUsualPrice(storageKey), serverUsualPrice(self, storageKey))
end

--- The price over however many days of history an item has (fewer than 5 allowed): `{ usual, days, … }`, or nil.
--- For early estimates only; everything else uses `GetUsualPrice`.
function Tradewright:GetEarlyUsualPrice(storageKey)
	return windowSignals(self, storageKey).early
end

--- Estimated units sold per day of one stored listing: `{ perDay, confidence, pairs }`, or nil when the
--- scans do not say. Appears once two scans of an item lie within a day of each other; until then the
--- server's sales a day (Tradewright_Data) with confidence "server", when it has them.
function Tradewright:GetSellsPerDay(storageKey)
	return windowSignals(self, storageKey).sells
end

-- Days with a price in one stored listing's history; a week counts the days it holds.
local function pricedDayCount(pe, storageKey)
	local days = 0
	for _, day in pairs(pe:GetDailyPriceHistory(storageKey) or {}) do
		if (tonumber(day.p) or 0) > 0 then
			days = days + (tonumber(day.d) or 1)
		end
	end
	return days
end

-- The server's listing key of an item the player never scanned: realm listings, then commodities.
-- Its hours and days come from the desktop app's data (MergeServerHours, AddServerPriceDays).
local function serverStorageKey(pe, itemID)
	if not (pe.GetServerMarketRow and pe.BuildAuctionStorageKey) then
		return nil
	end
	for _, scope in ipairs({ "item", "commodity" }) do
		local storageKey = pe:BuildAuctionStorageKey(itemID, scope)
		if pe:GetServerMarketRow(storageKey) then
			return storageKey
		end
	end
	return nil
end

-- The stored listing of an item with the most daily history (items can have several variants),
-- and how many days that is; else the server's listing of an item the player never scanned, with 0.
local function bestStorageKey(pe, itemID)
	local auction = pe:InitAuctionDB()
	local keys = auction and auction.indexes.byItemID[tostring(itemID)]
	local best, bestDays
	for storageKey in pairs(keys or {}) do
		local days = pe:IsCurrentMarketListing(storageKey) and pricedDayCount(pe, storageKey) or -1
		if days >= 0 and (not best or days > bestDays) then
			best, bestDays = storageKey, days
		end
	end
	if not best then
		return serverStorageKey(pe, itemID), 0
	end
	return best, bestDays
end

--- Days of scans behind an item's price: those of its listing with the most history, 0 when never scanned.
function Tradewright:GetItemPriceDays(itemID)
	local _, days = bestStorageKey(self, itemID)
	return days
end

--- Usual price (GetUsualPriceWithServer) and sells per day for an item ID: `usual, sells, usualFromServer`,
--- either may be nil.
function Tradewright:GetItemPriceSignals(itemID)
	local storageKey = bestStorageKey(self, itemID)
	if not storageKey then
		return nil, nil
	end
	local usual, fromServer = self:GetUsualPriceWithServer(storageKey)
	return usual, self:GetSellsPerDay(storageKey), fromServer
end

-- The item's listing with the most hours of history (items can have several variants), and its hours.
local function busiestHourlyHistory(pe, itemID)
	local auction = pe:InitAuctionDB()
	local keys = auction and auction.indexes.byItemID[tostring(itemID)]
	local best, bestKey, bestHours = nil, nil, 0
	for storageKey in pairs(keys or {}) do
		local byHour = pe:IsCurrentMarketListing(storageKey) and auction.history.hourly[storageKey]
		local hours = 0
		for _ in pairs(byHour or {}) do
			hours = hours + 1
		end
		if hours > bestHours then
			best, bestKey, bestHours = byHour, storageKey, hours
		end
	end
	return best, bestKey
end

-- One hour of auction history as a series point; the average is weighted by quantity.
local function hourPoint(at, bucket)
	return {
		at = at, last = tonumber(bucket.l), min = tonumber(bucket.m), max = tonumber(bucket.x),
		avg = Tradewright.MarketLogic.HourAverage(bucket), count = tonumber(bucket.n) or 0,
	}
end

local function computeTrend(pe, storageKey)
	local now = Tradewright:Now()
	local days = pe.MarketSignals.TREND_RECENT_DAYS + pe.MarketSignals.TREND_BASE_DAYS
	return pe.MarketSignals.Trend(pe:GetDailyPriceHistory(storageKey, pe.MarketSignals.DayStart(now) - days * DAY), now) or false
end

--- How an item's price and listed quantity moved lately (see MarketSignals.Trend), own scans and the
--- server's days together, or nil. Kept until the next scan.
function Tradewright:GetItemTrend(itemID)
	local storageKey = itemID and bestStorageKey(self, itemID)
	return storageKey and cachedSignal(self, "trend", storageKey, computeTrend) or nil
end

--- How the cost of `reagents` (`{ { itemID or itemId, quantity or quantityRequired } }`, a recipe's or
--- a reagent plan's) moved lately, as a fraction; nil when a reagent has no price trend.
function Tradewright:GetReagentCostTrend(reagents)
	local parts = {}
	for index, reagent in ipairs(reagents or {}) do
		parts[index] = { quantity = tonumber(reagent.quantity or reagent.quantityRequired) or 0,
			trend = self:GetItemTrend(reagent.itemID or reagent.itemId) }
	end
	return #parts > 0 and self.MarketSignals.CostTrend(parts) or nil
end

-- Days before `beforeTs` as series points: hourly prices are kept a short while, and the days
-- before them live on as daily prices. The server's price fills the days the player has none of,
-- also after `beforeTs` (a day without scans); those points carry `server = true`.
local function dayPoint(at, day, price)
	return { at = at, last = price, avg = price, min = tonumber(day.lo) or price, max = tonumber(day.hi) or price,
		count = tonumber(day.n) or 0, server = day.server }
end

local function addDayPoints(pe, points, storageKey, cutoff, beforeTs)
	cutoff = cutoff or 0
	for at, day in pairs(pe:GetMergedDailyPriceHistory(storageKey, cutoff) or {}) do
		local price = tonumber(day.p)
		if price and (at < beforeTs or day.server) and at >= cutoff then
			points[#points + 1] = dayPoint(at, day, price)
		end
	end
end

-- The item's scanned hours and the key they are saved under, with the server's hours (desktop app
-- data) filling the last 48 hours where the player has no scan.
local function hourlyWithServer(pe, itemID)
	local byHour, storageKey = busiestHourlyHistory(pe, itemID)
	storageKey = storageKey or bestStorageKey(pe, itemID)
	if storageKey and pe.MergeServerHours then
		byHour = pe:MergeServerHours(byHour, storageKey)
	end
	return byHour, storageKey
end

--- An item's auction price per scanned hour from `cutoff` on (nil: everything kept), oldest first:
--- `{ { at, last, avg, min, max, count } }` in copper per item, with one point a day (or week) for the
--- days before the oldest kept hour. The Inventory item history reads its market prices from here,
--- so scans keep them only once.
function Tradewright:GetAuctionPriceSeries(itemID, cutoff)
	local points = {}
	local byHour, storageKey = hourlyWithServer(self, itemID)
	local oldestHour = math.huge
	for key, bucket in pairs(byHour or {}) do
		local at = tonumber(key)
		if at and at >= (cutoff or 0) then
			points[#points + 1] = hourPoint(at, bucket)
		end
		oldestHour = math.min(oldestHour, at or math.huge)
	end
	if storageKey then
		addDayPoints(self, points, storageKey, cutoff, self.MarketSignals.DayStart(oldestHour))
	end
	table.sort(points, function(left, right)
		return left.at < right.at
	end)
	return points
end

-- 7-day average, low and high of an item's own price history.
local function sevenDayBaseline(pe, out, itemID)
	local total, count = 0, 0
	for _, p in ipairs(pe:GetItemHistorySeries(itemID, "market", "7d")) do
		local v = tonumber(p.avg or p.last)
		if v and v > 0 then
			total, count = total + v, count + 1
			out.low = math.min(out.low or v, tonumber(p.min) or v)
			out.high = math.max(out.high or v, tonumber(p.max) or v)
		end
	end
	if count >= 2 then
		out.average = total / count
	end
end

--- Fill a tooltip summary with what the price is compared with: the player's usual price once it
-- rests on 7 days, else the server's, else the player's from fewer days (usualDays is then set,
-- usualFromServer for the server's; ServerDataLogic.PickUsualPrice), else the 7-day average. Also
-- notes how many sell a day when the scans say.
function Tradewright:FillPriceBaseline(out, itemID)
	local pe = self
	local usual, sells, fromServer = pe:GetItemPriceSignals(itemID)
	if usual then
		out.usualDays, out.usualFromServer = usual.days, fromServer
		out.average, out.low, out.high = usual.usual, usual.low, usual.high
	elseif pe.GetItemHistorySeries then
		sevenDayBaseline(pe, out, itemID)
	end
	if out.average and out.price then
		out.trend = (out.price - out.average) / out.average * 100
	end
	out.sellsPerDay = sells and sells.perDay or nil
end
