-- Pure Market tab helpers: snapshot fields, hourly history, deal flags and the browser rows with their filters. No WoW API.
local _, Tradewright = ...

local MarketLogic = {}
Tradewright.MarketLogic = MarketLogic
local FL = Tradewright.ForeverLogic

--- Normalize compact (`p/q/n/h/t/s`) or long snapshot entry fields.
function MarketLogic.NormalizeMarketSnapshotFields(entry)
	if type(entry) ~= "table" then
		return nil
	end
	local price = tonumber(entry.p or entry.marketLow or entry.minBuyout or entry.price)
	if not price or price <= 0 then
		return nil
	end
	return {
		price = price,
		marketHigh = tonumber(entry.h or entry.marketHigh),
		sampleSize = tonumber(entry.q or entry.sampleSize) or 0,
		listingCount = tonumber(entry.n or entry.listingCount) or 0,
		seenAt = tonumber(entry.t or entry.seenAt),
		source = entry.s or entry.source,
	}
end

-- An hour of auction history (`auction.history.hourly[storageKey][hourTs]`) holds the lowest `m`,
-- highest `x` and last `l` price of its scans, the scans `n`, their summed quantity `q`, the average
-- price `a` weighted by quantity and the time of the last scan `t`. Prices are whole copper each.

--- The hour's average price; an hour saved without one falls back to its last price.
function MarketLogic.HourAverage(bucket)
	return tonumber(bucket and bucket.a) or tonumber(bucket and bucket.l)
end

--- The hour's prices times quantities, as the export reports them.
function MarketLogic.HourWeightedSum(bucket)
	return (MarketLogic.HourAverage(bucket) or 0) * (tonumber(bucket and bucket.q) or 0)
end

--- Adds one scan of `quantity` listed at `price` to an hour of auction history. The average stays
--- in whole copper: a saved file holds each different number once, so fractions would cost room.
function MarketLogic.AddScanToHour(bucket, price, quantity, seenAt)
	local oldQuantity = tonumber(bucket.q) or 0
	local oldAverage = MarketLogic.HourAverage(bucket) or price
	bucket.m = math.min(tonumber(bucket.m) or price, price)
	bucket.x = math.max(tonumber(bucket.x) or price, price)
	bucket.l = price
	bucket.n = (tonumber(bucket.n) or 0) + 1
	bucket.q = oldQuantity + quantity
	bucket.a = math.floor((oldAverage * oldQuantity + price * quantity) / bucket.q + 0.5)
	bucket.t = seenAt
	return bucket
end

local CHART_HOURS_SECONDS = 48 * 3600

--- Index of the first of `points` (oldest first, `at` in seconds) within the 48 hours before `now`.
--- Counting by time, not by points: scans days apart would otherwise stretch "48h" over a week. A
--- listing not seen in 48 hours keeps its last 48 points.
function MarketLogic.FirstRecentHour(points, now)
	local first = #points + 1
	while first > 1 and points[first - 1].at >= now - CHART_HOURS_SECONDS do
		first = first - 1
	end
	return first <= #points and first or math.max(1, #points - 47)
end

--- Sorted hourly history points from `auction.history.hourly[storageKey]`.
function MarketLogic.BuildMarketHistorySeries(hourlyByHour)
	local points = {}
	if type(hourlyByHour) ~= "table" then
		return points
	end
	for hourKey, bucket in pairs(hourlyByHour) do
		local at = tonumber(hourKey)
		if at and type(bucket) == "table" and (bucket.l or bucket.m or bucket.x) then
			points[#points + 1] = {
				at = at,
				last = tonumber(bucket.l),
				min = tonumber(bucket.m),
				max = tonumber(bucket.x),
				avg = MarketLogic.HourAverage(bucket),
				qty = tonumber(bucket.q) or 0,
				count = tonumber(bucket.n) or 0,
				seenAt = tonumber(bucket.t),
				server = bucket.server,
			}
		end
	end
	table.sort(points, function(a, b)
		return a.at < b.at
	end)
	return points
end

local DAY = 24 * 3600

--- One pass over `auction.history.hourly[storageKey]`: 7-day and 24-hour averages, range and listed quantity.
--- Listed quantity per hour is the bucket's summed sample size divided by its observation count.
function MarketLogic.SummarizeHourlyHistory(hourlyByHour, now)
	local out = { hours = 0 }
	if type(hourlyByHour) ~= "table" then
		return out
	end
	now = tonumber(now) or 0
	local sum7, sum24, n24, qtySum = 0, 0, 0, 0
	for hourKey, bucket in pairs(hourlyByHour) do
		local at = tonumber(hourKey)
		local avg = type(bucket) == "table" and MarketLogic.HourAverage(bucket) or nil
		if at and avg and avg > 0 and at >= now - 7 * DAY then
			local count = math.max(1, tonumber(bucket.n) or 1)
			local qty = (tonumber(bucket.q) or 0) / count
			out.hours = out.hours + 1
			sum7 = sum7 + avg
			qtySum = qtySum + qty
			local low = tonumber(bucket.m) or avg
			local high = tonumber(bucket.x) or avg
			out.low7d = out.low7d and math.min(out.low7d, low) or low
			out.high7d = out.high7d and math.max(out.high7d, high) or high
			if at >= now - DAY then
				sum24 = sum24 + avg
				n24 = n24 + 1
			end
			if not out.lastAt or at > out.lastAt then
				out.lastAt = at
				out.lastPrice = tonumber(bucket.l) or avg
				out.qtyNow = qty
			end
		end
	end
	if out.hours > 0 then
		out.avg7d = sum7 / out.hours
		out.qtyAvg7d = qtySum / out.hours
	end
	if n24 > 0 then
		out.avg24h = sum24 / n24
	end
	return out
end

--- Deal and mover flags for one item. `ref` is the reference price (external value or own average);
--- `opts.refExternal` means it does not need own history. Ratios are fractions (0.3 = 30%).
function MarketLogic.ClassifyMarketItem(price, summary, ref, opts)
	opts = opts or {}
	summary = summary or {}
	price = tonumber(price)
	local out = {}
	local minHours = opts.minHours or 3
	local enoughHistory = (summary.hours or 0) >= minHours
	ref = tonumber(ref)
	if price and price > 0 and ref and ref > 0 and (opts.refExternal or enoughHistory) then
		out.discount = (ref - price) / ref
		out.isDeal = out.discount >= (opts.dealThreshold or 0.3)
		out.gain = Tradewright.AuctionLogic.AfterCut(ref, opts.ahCut) - price
	end
	local avg = tonumber(summary.avg7d)
	if price and price > 0 and avg and avg > 0 and enoughHistory then
		out.change = (price - avg) / avg
		local mover = opts.moverThreshold or 0.15
		out.isRiser = out.change >= mover
		out.isFaller = out.change <= -mover
	end
	local qtyAvg = tonumber(summary.qtyAvg7d)
	if qtyAvg and qtyAvg > 0 and summary.qtyNow and enoughHistory then
		out.supplyChange = (summary.qtyNow - qtyAvg) / qtyAvg
	end
	return out
end

--- The `n` rows with the largest (or smallest, when `asc`) numeric `key`; rows without the key are skipped.
function MarketLogic.TopN(rows, n, key, asc)
	local out = {}
	for _, row in ipairs(rows or {}) do
		if tonumber(row[key]) then
			out[#out + 1] = row
		end
	end
	table.sort(out, function(a, b)
		if asc then
			return a[key] < b[key]
		end
		return a[key] > b[key]
	end)
	for index = #out, (n or #out) + 1, -1 do
		out[index] = nil
	end
	return out
end

-- `row.sortName` is the row's name in lower case (see MarketRows).
local function marketRowMatchesQuery(row, query)
	if tostring(row.itemID or ""):find(query, 1, true) then
		return true
	end
	return row.sortName:find(query, 1, true) ~= nil
end

-- What a row sorts by: its lower-case name, or the number in `sortKey` (0 when it has none).
local function sortValueOf(row, sortKey)
	if sortKey == "name" then
		return row.sortName
	end
	return tonumber(row[sortKey]) or 0
end

-- Compares the fields SortedMarketRows prepared once per row: a sort of 20 000 rows makes about
-- 300 000 comparisons, too many to lower-case names in each.
local function compareMarketRows(a, b, sortAsc)
	local left, right = a.sortValue, b.sortValue
	if left == right then
		if a.sortName == b.sortName then
			return (tonumber(a.itemID) or 0) < (tonumber(b.itemID) or 0)
		end
		return a.sortName < b.sortName
	end
	if sortAsc then
		return left < right
	end
	return left > right
end

-- One item can be saved under several keys: the full scan's entry per item ID, a commodity entry
-- from a live search, and one entry per variant (item level, suffix). True when `row` should be
-- shown instead of `other`: the newer one, and on a tie the full scan's entry (the shortest item key).
local function marketRowWins(row, other)
	local seen, otherSeen = row.seenAt or 0, other.seenAt or 0
	if seen ~= otherSeen then
		return seen > otherSeen
	end
	if row.scope ~= other.scope then
		return row.scope == "item"
	end
	return #row.storageKey < #other.storageKey
end

--- Every Market browser row from snapshot roots, one per item ID (see marketRowWins), in no order.
--- `options.resolveName(itemID)` gives the names; without it rows are named "#<itemID>". `options.yield`,
--- when given, is called after each listing and each row (Tradewright.GiveWay in background work).
function MarketLogic.MarketRows(commodities, items, options)
	options = options or {}
	local resolveName, yield = options.resolveName, options.yield or function() end
	local byItemID = {}
	local function absorb(root, scope)
		for storageKey, entry in pairs(root or {}) do
			yield()
			-- A new table each time, so it can become the row.
			local row = MarketLogic.NormalizeMarketSnapshotFields(entry)
			local itemID = FL.ParseItemIDFromStorageKey(storageKey)
			if row and itemID then
				row.storageKey, row.itemID, row.scope = storageKey, itemID, scope
				row.marketHigh = row.marketHigh or row.price
				if not byItemID[itemID] or marketRowWins(row, byItemID[itemID]) then
					byItemID[itemID] = row
				end
			end
		end
	end
	absorb(commodities, "commodity")
	absorb(items, "item")
	local rows = {}
	for itemID, row in pairs(byItemID) do
		yield()
		row.name = (type(resolveName) == "function" and resolveName(itemID)) or ("#" .. tostring(itemID))
		row.sortName = string.lower(tostring(row.name))
		rows[#rows + 1] = row
	end
	return rows
end

-- Columns that sort most first unless the caller asks otherwise.
local MOST_FIRST = { price = true, marketHigh = true, sampleSize = true, listingCount = true, seenAt = true }

--- MarketRows sorted by `options.sortKey` (default "name") and `options.sortAsc` (numbers default to
--- most first).
function MarketLogic.SortedMarketRows(commodities, items, options)
	options = options or {}
	local sortKey = tostring(options.sortKey or "name")
	local sortAsc = options.sortAsc ~= false
	if options.sortAsc == nil then
		sortAsc = not MOST_FIRST[sortKey]
	end
	local rows = MarketLogic.MarketRows(commodities, items, options)
	for _, row in ipairs(rows) do
		row.sortValue = sortValueOf(row, sortKey)
	end
	table.sort(rows, function(a, b)
		return compareMarketRows(a, b, sortAsc)
	end)
	return rows
end

--- The rows of SortedMarketRows whose name or item ID contains `query` (any case), in their order.
--- Without a query, `rows` itself: read it, do not change it.
function MarketLogic.MarketRowsMatching(rows, query)
	query = string.lower(tostring(query or ""))
	if query == "" then
		return rows
	end
	local matching = {}
	for _, row in ipairs(rows) do
		if marketRowMatchesQuery(row, query) then
			matching[#matching + 1] = row
		end
	end
	return matching
end

--- Market browser rows (SortedMarketRows) that match `options.query` (MarketRowsMatching).
function MarketLogic.BuildMarketBrowserRows(commodities, items, options)
	return MarketLogic.MarketRowsMatching(MarketLogic.SortedMarketRows(commodities, items, options), options and options.query)
end

local function isEmptySelection(set)
	return type(set) ~= "table" or next(set) == nil
end

local function marketInfoMatches(info, filters)
	if not isEmptySelection(filters.classes) and not filters.classes[info.classLabel or ""] then
		return false
	end
	if not isEmptySelection(filters.subclasses) and not filters.subclasses[info.subclassLabel or ""] then
		return false
	end
	return isEmptySelection(filters.qualities) or (info.quality ~= nil and filters.qualities[info.quality])
end

--- Narrows Market rows. filters: classes, subclasses, qualities, expansions (sets keyed by label /
--- quality number / expansion tag; empty or nil = any), owned (set of item IDs, used when ownedOnly), minPrice / maxPrice (copper).
--- getInfo(itemID) returns { classLabel, subclassLabel, quality }, asked once per row after the price
--- and owned checks. A quality filter hides items whose quality is not known yet. getExpansion(itemID)
--- returns the item's expansion tag, asked only under an expansion filter; unknown never matches.
--- Without any filter, `rows` itself: the table then keeps its sorted copy instead of sorting again.
function MarketLogic.FilterMarketRows(rows, filters, getInfo, getExpansion)
	filters = filters or {}
	local minPrice, maxPrice = tonumber(filters.minPrice), tonumber(filters.maxPrice)
	local needInfo = not (isEmptySelection(filters.classes) and isEmptySelection(filters.subclasses) and isEmptySelection(filters.qualities))
	if not (minPrice or maxPrice or filters.ownedOnly or needInfo or not isEmptySelection(filters.expansions)) then
		return rows or {}
	end
	return Tradewright.FilterLogic.KeepRows(rows, {
		{ "minPrice", minPrice ~= nil, function(row)
			return (tonumber(row.price) or 0) >= minPrice
		end },
		{ "maxPrice", maxPrice ~= nil, function(row)
			return (tonumber(row.price) or 0) <= maxPrice
		end },
		{ "owned", filters.ownedOnly, function(row)
			return filters.owned and filters.owned[row.itemID]
		end },
		{ "expansion", not isEmptySelection(filters.expansions), function(row)
			local tag = getExpansion and getExpansion(row.itemID)
			return tag ~= nil and filters.expansions[tag] == true
		end },
		{ "itemInfo", needInfo, function(row)
			return marketInfoMatches(getInfo and getInfo(row.itemID) or {}, filters)
		end },
	})
end

-- Where a click on a dashboard deal goes: left click shows the item details; right click opens the
-- auction house buy page while the auction house is open, else the Market tab.
function MarketLogic.ResolveDealRowClick(button, ahOpen)
	if button ~= "RightButton" then
		return "details"
	end
	return ahOpen and "auction" or "market"
end
