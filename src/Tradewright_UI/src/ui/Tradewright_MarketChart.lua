local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The price chart of the Market item view: the last 48 scanned hours, or 14 days, 90 days or a year
-- of daily prices with the usual price drawn as a flat line. Days older than 90 days are kept one a
-- week, so the year shows weekly points before the last 90 days. A range only gets its button once
-- the item has more history than the next shorter range shows; the labels are short so all four fit
-- beside the heading on the narrow side pane.

local DAY = 24 * 3600
-- Longest first: the buttons are laid out right to left. `days` is also how much history a range covers.
local RANGES = {
	{ id = "y1", label = L["1y"], days = 365 },
	{ id = "d90", label = L["90d"], days = 90 },
	{ id = "d14", label = L["14d"], days = 14 },
	{ id = "hours", label = L["48h"], hourly = true, days = 2 },
}

--- Which ranges an item with history back to `oldestAt` can show, as a set of range ids: 48 hours
--- always, each longer range once the history reaches past the next shorter one.
function Tradewright.MarketChartRanges(oldestAt, now)
	local shown = { hours = true }
	local span = oldestAt and (now - oldestAt) or 0
	for index = 1, #RANGES - 1 do
		shown[RANGES[index].id] = span > RANGES[index + 1].days * DAY
	end
	return shown
end

-- The chosen range when the item can show it, else the longest one it can.
local function pickRange(id, shown)
	for _, range in ipairs(RANGES) do
		if range.id == id and shown[id] then
			return range
		end
	end
	for _, range in ipairs(RANGES) do
		if shown[range.id] then
			return range
		end
	end
end

-- Start of the item's oldest day with a price, own or the server's, or nil without history.
local function oldestDay(pe, storageKey)
	local oldest
	for dayTs in pairs(pe:GetMergedDailyPriceHistory(storageKey) or {}) do
		oldest = math.min(oldest or dayTs, dayTs)
	end
	return oldest
end

-- Show the buttons of the ranges in `shown`, packed to the right; a lone 48 hours button is hidden.
local function layoutRangeButtons(view, shown, selected)
	local visible = {}
	for _, button in ipairs(view.rangeButtons) do
		button:Hide()
		if shown[button.rangeId] then
			visible[#visible + 1] = button
		end
	end
	if #visible < 2 then
		visible = {}
	end
	local previous
	for _, button in ipairs(visible) do
		button:Show()
		button:ClearAllPoints()
		if previous then
			button:SetPoint("RIGHT", previous, "LEFT", 1, 0)
		else
			button:SetPoint("TOPRIGHT", view.facts, "BOTTOMRIGHT", 0, -8)
		end
		Tradewright:StyleShellButton(button, button.rangeId == selected.id)
		previous = button
	end
	local heading = view.chartHeading
	heading:ClearAllPoints()
	heading:SetPoint("TOPLEFT", view.facts, "BOTTOMLEFT", 0, -10)
	if previous then
		heading:SetPoint("RIGHT", previous, "LEFT", -8, 0)
	else
		heading:SetPoint("TOPRIGHT", view.facts, "BOTTOMRIGHT", 0, -10)
	end
end

-- Daily points of one stored listing, oldest first, covering today and the `days - 1` days before it,
-- the server's price filling days the player has none of; and how many days that is. Shows whatever
-- days are known so far, so a range is never empty just because it is not full yet.
local function dailyPoints(pe, storageKey, days)
	local MS = pe.MarketSignals
	local fromTs = MS.DayStart(Tradewright:Now()) - (days - 1) * DAY
	local byDay, serverDays = pe:GetMergedDailyPriceHistory(storageKey, fromTs)
	return MS.DailyPoints(byDay, fromTs), serverDays
end

-- Chart series for a daily range: the day's middle price, the usual price as a flat line, listed
-- quantity; `serverDays` the days the server's price fills.
local function dailySeries(pe, storageKey, days)
	local usual = pe.GetUsualPriceWithServer and pe:GetUsualPriceWithServer(storageKey)
	local points, serverDays = dailyPoints(pe, storageKey, days)
	local series = { primary = {}, secondary = {}, quantity = {}, serverDays = serverDays }
	for index, point in ipairs(points) do
		series.primary[index] = { at = point.at, value = point.p, meta = { min = point.lo, max = point.hi } }
		series.quantity[index] = { at = point.at, value = point.q }
		if usual then
			series.secondary[index] = { at = point.at, value = usual.usual }
		end
	end
	return series
end

--- The hour of an hourly history point, saying so when the desktop app brought it.
function Tradewright:FormatHistoryHour(point)
	local hour = self:FormatScanTimestamp(point.at)
	return point.server and string.format(L["%s · app"], hour) or hour
end

--- Heading above the Market item chart with its range buttons. Replaces the plain "Hourly price" heading.
function Tradewright:CreateMarketChartHeading(view)
	local pe = self
	local heading = self:CreateHeading(view, L["Price history"])
	heading:SetPoint("TOPLEFT", view.facts, "BOTTOMLEFT", 0, -10)
	heading:SetPoint("TOPRIGHT", view.facts, "BOTTOMRIGHT", 0, -10)
	view.chartHeading = heading
	view.rangeButtons = {}
	for _, range in ipairs(RANGES) do
		local button = self:CreateButton(view, range.label, function()
			pe:SetSetting("market.chartRange", range.id)
			if view.chartRow then
				view:ShowRow(view.chartRow)
			end
		end, { small = true })
		button.rangeId = range.id
		button:Hide()
		view.rangeButtons[#view.rangeButtons + 1] = button
	end
	return heading
end

--- Draw the chart of `view` for a Market row in the chosen range. `hourly` holds the series the view
--- already built from the last 48 scanned hours: `{ primary, secondary, quantity }`.
function Tradewright:ShowMarketChart(view, rowData, hourly)
	local shown = Tradewright.MarketChartRanges(oldestDay(self, rowData.storageKey), Tradewright:Now())
	local range = pickRange(self:GetSetting("market.chartRange", "hours"), shown)
	view.chartRow = rowData
	layoutRangeButtons(view, shown, range)
	local series = hourly
	if not range.hourly then
		series = dailySeries(self, rowData.storageKey, range.days)
		local priceLabel = series.serverDays > 0 and string.format(L["Daily price (%d days from the server)"], series.serverDays)
			or L["Daily price"]
		view.graph:SetSeriesLabels(priceLabel, L["Usual price"], "Listed", L["Above usual"])
	else
		view.graph:SetSeriesLabels("Price", "Lowest", "Listed", nil)
	end
	view.graph:SetSeries(series.primary)
	view.graph:SetSecondarySeries(series.secondary)
	view.graph:SetQuantitySeries(series.quantity)
	view.graph:SetTooltipBuilder(nil)
	view.graph:Refresh()
end
