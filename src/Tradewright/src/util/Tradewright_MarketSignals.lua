local _, Tradewright = ...

--- Pure price statistics built from scan history (offline-testable, no WoW API).
local MarketSignals = {}
Tradewright.MarketSignals = MarketSignals

local DAY = 24 * 3600

local function sortedNumbers(values)
	local sorted = {}
	for _, value in pairs(values or {}) do
		local n = tonumber(value)
		if n then
			sorted[#sorted + 1] = n
		end
	end
	table.sort(sorted)
	return sorted
end

-- Linear-interpolated quantile of an ascending list; `q` in 0..1.
local function quantile(sorted, q)
	local count = #sorted
	if count == 0 then
		return nil
	end
	local pos = 1 + (count - 1) * q
	local lower = math.floor(pos)
	local upper = math.min(count, lower + 1)
	return sorted[lower] + (sorted[upper] - sorted[lower]) * (pos - lower)
end

--- Sales a day as text: "12" (whole, grouped by `formatNumber`) for a busy item, "0.4" for a slow one.
function MarketSignals.PerDayText(perDay, formatNumber)
	if perDay >= 10 then
		return formatNumber(math.floor(perDay + 0.5))
	end
	return string.format("%.1f", perDay)
end

function MarketSignals.Median(values)
	return quantile(sortedNumbers(values), 0.5)
end

--- Start of the day (UTC) that holds `ts`.
function MarketSignals.DayStart(ts)
	return math.floor((tonumber(ts) or 0) / DAY) * DAY
end

--- How many different days have a saved price for any item in `dailyPacked`
--- (`auction.history.dailyPacked`: item -> packed days, see DailyPackLogic). Weeks are left out:
--- which of their days had scans is not kept. Counting stops at `limit`, when given.
function MarketSignals.CountHistoryDays(dailyPacked, limit)
	local seen, count = {}, 0
	for _, text in pairs(dailyPacked or {}) do
		for _, day in ipairs(Tradewright.DailyPackLogic.DayStarts(text)) do
			if not seen[day] then
				seen[day] = true
				count = count + 1
				if limit and count >= limit then
					return count
				end
			end
		end
	end
	return count
end

local function positive(value)
	local n = tonumber(value)
	if n and n > 0 then
		return n
	end
	return nil
end

-- Hourly buckets use the compact field names: m = lowest, x = highest, l = last, n = scans, q = summed quantity.
local function addHourToDay(day, bucket)
	local low = positive(bucket.m) or positive(bucket.l)
	if not low then
		return
	end
	local count = math.max(1, tonumber(bucket.n) or 1)
	day.lows[#day.lows + 1] = low
	day.lo = math.min(day.lo or low, low)
	day.hi = math.max(day.hi or low, positive(bucket.x) or low)
	day.q = math.max(day.q, (tonumber(bucket.q) or 0) / count)
	day.n = day.n + count
end

local function groupHoursByDay(hourlyByHour, fromTs, toTs)
	local days = {}
	if type(hourlyByHour) ~= "table" then
		return days
	end
	for hourKey, bucket in pairs(hourlyByHour) do
		local at = tonumber(hourKey)
		if at and at >= fromTs and at < toTs and type(bucket) == "table" then
			local dayTs = MarketSignals.DayStart(at)
			days[dayTs] = days[dayTs] or { lows = {}, q = 0, n = 0 }
			addHourToDay(days[dayTs], bucket)
		end
	end
	return days
end

--- One entry per day from `auction.history.hourly[storageKey]` for hours in `[fromTs, toTs)`:
--- `{ p = median of the hourly lowest prices, lo, hi, q = highest listed quantity, n = scans }`.
function MarketSignals.RollupItemDays(hourlyByHour, fromTs, toTs)
	local out = {}
	for dayTs, day in pairs(groupHoursByDay(hourlyByHour, fromTs, toTs)) do
		if #day.lows > 0 then
			local price = math.floor(MarketSignals.Median(day.lows) + 0.5)
			out[dayTs] = { p = price, lo = day.lo, hi = day.hi, q = math.floor(day.q + 0.5), n = day.n }
		end
	end
	return out
end

-- Copy saved daily entries from `fromTs` on into `byDay`; a saved day replaces one rolled up from hours.
local function addSavedDays(byDay, dailyByDay, fromTs)
	if type(dailyByDay) ~= "table" then
		return
	end
	for dayKey, entry in pairs(dailyByDay) do
		-- Day keys may come back as strings from older saved data.
		local at = tonumber(dayKey)
		if at and at >= fromTs then
			byDay[at] = entry
		end
	end
end

--- Points of one item's days (see ItemDays) from `fromTs` on, oldest first: `{ at, p, lo, hi, q }`.
function MarketSignals.DailyPoints(byDay, fromTs)
	local points = {}
	for at, entry in pairs(byDay or {}) do
		if at >= fromTs and type(entry) == "table" and positive(entry.p) then
			points[#points + 1] = { at = at, p = entry.p, lo = entry.lo, hi = entry.hi, q = entry.q or 0 }
		end
	end
	table.sort(points, function(a, b)
		return a.at < b.at
	end)
	return points
end

local function pricesSince(dailyByDay, cutoff)
	local prices = {}
	if type(dailyByDay) ~= "table" then
		return prices
	end
	for dayKey, entry in pairs(dailyByDay) do
		local price = type(entry) == "table" and positive(entry.p)
		if price and (tonumber(dayKey) or 0) >= cutoff then
			prices[#prices + 1] = price
		end
	end
	return prices
end

--- The usual price over the last `windowDays` of an item's days (`GetDailyPriceHistory`):
--- `{ usual = median, mad = median absolute deviation, low, high = quartiles, days }`, or nil without history.
function MarketSignals.UsualPrice(dailyByDay, now, windowDays)
	local cutoff = MarketSignals.DayStart(now) - (tonumber(windowDays) or 14) * DAY
	local sorted = sortedNumbers(pricesSince(dailyByDay, cutoff))
	if #sorted == 0 then
		return nil
	end
	local usual = quantile(sorted, 0.5)
	local deviations = {}
	for index, price in ipairs(sorted) do
		deviations[index] = math.abs(price - usual)
	end
	return {
		usual = usual,
		mad = MarketSignals.Median(deviations),
		low = quantile(sorted, 0.25),
		high = quantile(sorted, 0.75),
		days = #sorted,
	}
end

--- How far `price` sits from the usual price: `pct` as a fraction, and the modified z-score
--- (0.6745 × distance / MAD; below -3.5 is an outlier). `score` is nil when the price never moved.
function MarketSignals.DealScore(price, usual, mad)
	price, usual, mad = tonumber(price), positive(usual), positive(mad)
	if not (price and usual) then
		return nil
	end
	return {
		pct = (price - usual) / usual,
		score = mad and 0.6745 * (price - usual) / mad or nil,
	}
end

-- Listed quantity per scanned hour in `[fromTs, toTs)`, oldest first.
local function quantityPoints(hourlyByHour, fromTs, toTs)
	local points = {}
	if type(hourlyByHour) ~= "table" then
		return points
	end
	for hourKey, bucket in pairs(hourlyByHour) do
		local at = tonumber(hourKey)
		if at and at >= fromTs and at < toTs and type(bucket) == "table" then
			local count = math.max(1, tonumber(bucket.n) or 1)
			points[#points + 1] = { at = at, qty = (tonumber(bucket.q) or 0) / count }
		end
	end
	table.sort(points, function(a, b)
		return a.at < b.at
	end)
	return points
end

--- Units that left the auction house, per day, from drops in listed quantity between consecutive scans
--- no more than `maxGapHours` apart: `{ [dayTs] = { s = units, g = hours covered, c = scan pairs } }`.
--- A drop is counted on the day of the later scan. Cancels and expiries count too, so this runs high.
function MarketSignals.EstimateSoldByDay(hourlyByHour, fromTs, toTs, maxGapHours)
	local maxGap = (tonumber(maxGapHours) or 26) * 3600
	local points = quantityPoints(hourlyByHour, fromTs - maxGap, toTs)
	local out = {}
	for index = 2, #points do
		local previous, current = points[index - 1], points[index]
		local gap = current.at - previous.at
		if current.at >= fromTs and gap <= maxGap then
			local dayTs = MarketSignals.DayStart(current.at)
			local day = out[dayTs] or { s = 0, g = 0, c = 0 }
			day.s = day.s + math.max(0, previous.qty - current.qty)
			day.g = day.g + gap / 3600
			day.c = day.c + 1
			out[dayTs] = day
		end
	end
	return out
end

--- One item's days built from hourly history in `[fromTs, toTs)`, with the fields daily history keeps:
--- the price (RollupItemDays) and the units sold (EstimateSoldByDay).
function MarketSignals.DaysFromHours(hourlyByHour, fromTs, toTs)
	local byDay = MarketSignals.RollupItemDays(hourlyByHour, fromTs, toTs)
	for dayTs, sold in pairs(MarketSignals.EstimateSoldByDay(hourlyByHour, fromTs, toTs)) do
		local day = byDay[dayTs] or {}
		for field, value in pairs(sold) do
			day[field] = value
		end
		byDay[dayTs] = day
	end
	return byDay
end

--- Every day of one item's price history up to and including today, keyed by day start: the saved
--- daily history plus the days still only in hourly history, from `rolledThrough` on (today, and
--- finished days not rolled up yet). The one view of an item's days: prices, sales and charts all read it.
function MarketSignals.ItemDays(dailyByDay, hourlyByHour, rolledThrough, now)
	local byDay = MarketSignals.DaysFromHours(hourlyByHour, tonumber(rolledThrough) or 0, now + 1)
	addSavedDays(byDay, dailyByDay, 0)
	return byDay
end

local function soldSince(dailyByDay, cutoff)
	local sold, hours, scanPairs = 0, 0, 0
	if type(dailyByDay) ~= "table" then
		return sold, hours, scanPairs
	end
	for dayKey, entry in pairs(dailyByDay) do
		if type(entry) == "table" and entry.g and (tonumber(dayKey) or 0) >= cutoff then
			sold = sold + (tonumber(entry.s) or 0)
			hours = hours + (tonumber(entry.g) or 0)
			scanPairs = scanPairs + (tonumber(entry.c) or 0)
		end
	end
	return sold, hours, scanPairs
end

-- Scans alone, or raised to the player's own sales when those are higher.
local function salesSource(own, fromScans)
	if own and own > fromScans then
		return "both"
	end
	return "scans"
end

--- Estimated units sold per day over the last `windowDays` of daily history, never below `ownPerDay`
--- (the player's own sales): `{ perDay, confidence = "good" | "few", pairs, source }`. `source` is "scans", "own"
--- (own sales alone, under 2 scan pairs) or "both" (scans raised to own sales). Without either the result is nil.
function MarketSignals.SellsPerDay(dailyByDay, now, windowDays, ownPerDay)
	local cutoff = MarketSignals.DayStart(now) - (tonumber(windowDays) or 14) * DAY
	local sold, hours, scanPairs = soldSince(dailyByDay, cutoff)
	local own = positive(ownPerDay)
	if scanPairs < 2 or hours <= 0 then
		return own and { perDay = own, confidence = "few", pairs = scanPairs, source = "own" } or nil
	end
	local fromScans = sold / hours * 24
	return {
		perDay = math.max(fromScans, own or 0),
		confidence = scanPairs >= 5 and "good" or "few",
		pairs = scanPairs,
		source = salesSource(own, fromScans),
	}
end

--- Days the listed quantity lasts at `perDay` sales, or nil when nothing is known to sell.
function MarketSignals.DaysOfSupply(quantity, perDay)
	quantity, perDay = tonumber(quantity), positive(perDay)
	if not (quantity and perDay) then
		return nil
	end
	return quantity / perDay
end

--- Add `qty` units at `price` to an ascending list of `{ price, qty }` levels, keeping the cheapest `maxSteps`.
function MarketSignals.AddPriceStep(levels, price, qty, maxSteps)
	for index, level in ipairs(levels) do
		if level[1] == price then
			level[2] = level[2] + qty
			return levels
		end
		if price < level[1] then
			table.insert(levels, index, { price, qty })
			levels[maxSteps + 1] = nil
			return levels
		end
	end
	if #levels < maxSteps then
		levels[#levels + 1] = { price, qty }
	end
	return levels
end

--- Levels as the flat saved form `{ price1, qty1, price2, qty2, … }`, cheapest first.
function MarketSignals.BuildPriceSteps(levels)
	local steps = {}
	for _, level in ipairs(levels or {}) do
		steps[#steps + 1] = level[1]
		steps[#steps + 1] = level[2]
	end
	return steps
end

--- Units and cost of everything listed at or under `upToPrice` in flat price steps.
function MarketSignals.CostToClear(steps, upToPrice)
	local out = { qty = 0, cost = 0 }
	for index = 1, #(steps or {}), 2 do
		if steps[index] > upToPrice then
			break
		end
		out.qty = out.qty + steps[index + 1]
		out.cost = out.cost + steps[index] * steps[index + 1]
	end
	return out
end

--- Average unit price of the cheapest `units`, or nil when the kept steps hold fewer.
function MarketSignals.AverageFill(steps, units)
	local left, cost = units, 0
	for index = 1, #(steps or {}), 2 do
		local take = math.min(left, steps[index + 1])
		cost = cost + take * steps[index]
		left = left - take
		if left <= 0 then
			return cost / units
		end
	end
	return nil
end

--- The largest jump between neighbouring price levels, when it is at least `minGapPct` (a fraction):
--- `{ belowQty, belowCost, floorPrice, nextPrice, gapPct }`, or nil.
function MarketSignals.FindPriceGap(steps, minGapPct)
	local best
	local qty, cost = 0, 0
	for index = 1, #(steps or {}) - 2, 2 do
		local price, nextPrice = steps[index], steps[index + 2]
		qty = qty + steps[index + 1]
		cost = cost + price * steps[index + 1]
		local gapPct = (nextPrice - price) / price
		if gapPct >= (minGapPct or 0) and (not best or gapPct > best.gapPct) then
			best = { belowQty = qty, belowCost = cost, floorPrice = steps[1], nextPrice = nextPrice, gapPct = gapPct }
		end
	end
	return best
end

-- A trend compares the median day of the last TREND_RECENT_DAYS days (today included) with the median
-- day of the TREND_BASE_DAYS before them. Medians, not means: a thin item often has a day or two with
-- one absurd listing, which would swing a mean by thousands of percent. Fewer days than MIN_*_DAYS on
-- either side give no trend.
MarketSignals.TREND_RECENT_DAYS, MarketSignals.TREND_BASE_DAYS = 3, 7
local MIN_RECENT_DAYS, MIN_BASE_DAYS = 2, 3
-- A change beyond ±300% is a market too thin to read (an item listed at 1c most days and 70s on
-- others), not a trend: it gives none.
local MAX_TREND = 3

local function median(values)
	table.sort(values)
	local middle = (#values + 1) / 2
	return (values[math.floor(middle)] + values[math.ceil(middle)]) / 2
end

local function addDay(side, day)
	local price, quantity = tonumber(day.p), tonumber(day.q)
	if price and price > 0 then
		side.prices[#side.prices + 1] = price
	end
	if quantity and quantity > 0 then
		side.quantities[#side.quantities + 1] = quantity
	end
end

local function change(recent, base)
	if #recent < MIN_RECENT_DAYS or #base < MIN_BASE_DAYS then
		return nil
	end
	local recentMedian, baseMedian = median(recent), median(base)
	local moved = (recentMedian - baseMedian) / baseMedian
	if math.abs(moved) > MAX_TREND then
		return nil
	end
	return moved, recentMedian, baseMedian
end

--- How an item's daily prices (`{ [dayTs] = { p, q } }`, see BuildDays) moved: `{ price, quantity }`,
--- each the change of the last few days' median against the week before's as a fraction (0.12 is
--- +12%), nil without enough days; plus `recentPrice` and `basePrice`, the two medians, for a craft's
--- cost trend. nil when neither has a trend.
function MarketSignals.Trend(byDay, now)
	local recentFrom = MarketSignals.DayStart(now) - (MarketSignals.TREND_RECENT_DAYS - 1) * DAY
	local baseFrom = recentFrom - MarketSignals.TREND_BASE_DAYS * DAY
	local recent, base = { prices = {}, quantities = {} }, { prices = {}, quantities = {} }
	for dayTs, day in pairs(byDay or {}) do
		local at = tonumber(dayTs)
		if at and at >= recentFrom then
			addDay(recent, day)
		elseif at and at >= baseFrom then
			addDay(base, day)
		end
	end
	local price, recentPrice, basePrice = change(recent.prices, base.prices)
	local quantity = change(recent.quantities, base.quantities)
	if not (price or quantity) then
		return nil
	end
	return { price = price, quantity = quantity, recentPrice = recentPrice, basePrice = basePrice }
end

--- How a recipe's reagent cost moved: `parts` `{ { quantity, trend } }` with each reagent's Trend.
--- The cost at the recent means against the cost at the week before's, as a fraction; nil when a
--- reagent has no price trend.
function MarketSignals.CostTrend(parts)
	local recent, base = 0, 0
	for _, part in ipairs(parts or {}) do
		local trend = part.trend
		if not (trend and trend.recentPrice) then
			return nil
		end
		recent, base = recent + part.quantity * trend.recentPrice, base + part.quantity * trend.basePrice
	end
	return base > 0 and (recent - base) / base or nil
end

return MarketSignals
