local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Price charts under the game's item tooltip while Shift is held, and always under the chat link
-- popup: the last 24 and 48 hours hour by hour and the last 30 days day by day, each with its low and
-- high. A frame of its own per tooltip that only follows it, so the game's tooltips are left as
-- they are.

local HOURS, LONG_HOURS, DAYS = 24, 48, 30
local HOUR, DAY = 3600, 86400
local CHART_TTL_SECONDS = 60
local WIDTH, PLOT_HEIGHT, PAD, GAP = 280, 44, 8, 6

local panels = {} -- by tooltip, built the first time a chart shows under it
local placePanel -- defined below createPanel

-- A chart that only draws: the mouse never reaches it while the tooltip shows.
local function createGraph(pe, parent)
	local graph = pe:CreateTimeSeriesGraph(parent, {
		plotHeight = PLOT_HEIGHT, padLeft = 44, padTop = 6, padBottom = 16,
		yFormatter = function(value) return pe:FormatCopperShort(value) end,
	})
	graph.plot:EnableMouse(false)
	graph.plot:SetScript("OnUpdate", nil)
	return graph
end

local function createPanel(pe, tooltip)
	local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	frame:SetFrameStrata("TOOLTIP")
	frame:SetClampedToScreen(true)
	frame:SetWidth(WIDTH)
	pe:StylePanel(frame, "surface2")
	frame.hourly = createGraph(pe, frame)
	frame.twoDays = createGraph(pe, frame)
	frame.daily = createGraph(pe, frame)
	frame:Hide()
	tooltip:HookScript("OnHide", function() frame:Hide() end)
	tooltip:HookScript("OnTooltipCleared", function() frame:Hide() end)
	-- Lines added after the charts were placed (the price block) can make the tooltip too tall for
	-- the charts to fit below it any more.
	tooltip:HookScript("OnSizeChanged", function()
		if frame:IsShown() then
			placePanel(frame, tooltip)
		end
	end)
	return frame
end

-- "Hour by hour, last 24 hours · 1g 20s – 1g 45s"
local function graphTitle(pe, label, points)
	local low, high = pe.ChartLogic.ValueRange(points)
	return string.format("%s · %s – %s", label, pe:FormatCopperShort(low), pe:FormatCopperShort(high))
end

-- Puts the charts that have at least two points under each other; returns the height they take.
local function layout(pe, panel, charts)
	local y = PAD
	for _, chart in ipairs(charts) do
		local shown = #chart.points >= 2
		chart.graph:SetShown(shown)
		if shown then
			chart.graph:ClearAllPoints()
			chart.graph:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -y)
			chart.graph:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
			chart.graph:SetTitle(graphTitle(pe, chart.label, chart.points))
			chart.graph:SetSeries(chart.points)
			chart.graph:Paint()
			y = y + chart.graph:GetHeight() + GAP
		end
	end
	return y - GAP + PAD
end

-- Below the tooltip when it fits on the screen, else above it, else beside it: a tooltip near the
-- screen's bottom edge (an item low in the bags) would otherwise have the charts pushed over it.
function placePanel(panel, tooltip)
	local scale = tooltip:GetEffectiveScale() / panel:GetEffectiveScale()
	local bottom, top = (tooltip:GetBottom() or 0) * scale, (tooltip:GetTop() or 0) * scale
	local height = panel:GetHeight() + 2
	panel:ClearAllPoints()
	if bottom - height >= 0 then
		panel:SetPoint("TOPLEFT", tooltip, "BOTTOMLEFT", 0, -2)
	elseif top + height <= UIParent:GetHeight() then
		panel:SetPoint("BOTTOMLEFT", tooltip, "TOPLEFT", 0, 2)
	elseif ((tooltip:GetRight() or 0) * scale) + panel:GetWidth() <= UIParent:GetWidth() then
		panel:SetPoint("TOPLEFT", tooltip, "TOPRIGHT", 2, 0)
	else
		panel:SetPoint("TOPRIGHT", tooltip, "TOPLEFT", -2, 0)
	end
end

local function shouldShow(pe, tooltip)
	local wanted = tooltip == ItemRefTooltip or (tooltip == GameTooltip and IsShiftKeyDown())
	return wanted and pe.GetAuctionPriceSeries ~= nil
		and pe:GetSetting("auction.tooltipEnabled", true) ~= false
		and pe:GetSetting("tooltip.charts", true) ~= false
		and not (pe._rowTooltipOwner and tooltip:GetOwner() == pe._rowTooltipOwner)
end

local function showCharts(tooltip, data)
	local pe = Tradewright
	if not shouldShow(pe, tooltip) then
		return
	end
	local itemID = pe:GetTooltipItemID(tooltip, data)
	if not itemID then
		return
	end
	local now = pe:Now()
	local panel = panels[tooltip]
	-- The game redraws a tooltip several times a second: the same item's charts are only built again
	-- after a while.
	if panel and panel.itemID == itemID and now - panel.builtAt < CHART_TTL_SECONDS then
		panel:SetShown(panel.hasCharts)
		placePanel(panel, tooltip)
		return
	end
	local series = pe:GetAuctionPriceSeries(itemID, now - DAYS * DAY)
	local hourly, daily = pe.ChartLogic.TooltipPoints(series, now, HOURS, DAYS)
	local twoDays = pe.ChartLogic.StepPoints(series, now - LONG_HOURS * HOUR, HOUR)
	panels[tooltip] = panel or createPanel(pe, tooltip)
	panel = panels[tooltip]
	panel.itemID, panel.builtAt, panel.hasCharts = itemID, now, #twoDays >= 2 or #daily >= 2
	if not panel.hasCharts then
		return
	end
	panel:Show()
	panel:SetHeight(layout(pe, panel, {
		{ graph = panel.hourly, points = hourly, label = L["Hour by hour, last 24 hours"] },
		{ graph = panel.twoDays, points = twoDays, label = L["Hour by hour, last 48 hours"] },
		{ graph = panel.daily, points = daily, label = L["Day by day, last 30 days"] },
	}))
	placePanel(panel, tooltip)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, showCharts)
end
