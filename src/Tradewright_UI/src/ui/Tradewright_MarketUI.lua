local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
local MAX_ROWS = 500

local DETAIL_WIDTH = 288
local GAP = 12
local PAD = 10

-- "12g 40s over 14 days", or why there is none yet.
local function usualPriceText(pe, rowData)
	local usual, fromServer = pe:GetUsualPriceWithServer(rowData.storageKey)
	if not usual then
		return L["Needs scans on 5 days"]
	elseif fromServer then
		return pe:FormatCopperFull(usual.usual) .. L[" (server)"]
	end
	return string.format(L["%s over %d days"], pe:FormatCopperFull(usual.usual), usual.days)
end

local function usualRangeText(pe, rowData)
	local usual = pe:GetUsualPriceWithServer(rowData.storageKey)
	if not (usual and usual.low) then
		return "-"
	end
	return string.format("%s – %s", pe:FormatCopperShort(usual.low), pe:FormatCopperShort(usual.high))
end

-- Estimated units sold per day for a Market row, or nil when the scans do not say.
local function sellsPerDay(pe, rowData)
	local sells = pe.GetSellsPerDay and pe:GetSellsPerDay(rowData.storageKey)
	return sells and sells.perDay, sells and sells.confidence
end

local function sellsFactText(pe, rowData)
	local perDay, confidence = sellsPerDay(pe, rowData)
	if not perDay then
		return L["Needs two scans a day apart or less"]
	end
	return pe:FormatSellsPerDay(perDay) .. (({ few = L[" (few sales seen)"], server = L[" (server)"] })[confidence] or "")
end

local function supplyFactText(pe, rowData)
	local days = pe.MarketSignals.DaysOfSupply(rowData.sampleSize, (sellsPerDay(pe, rowData)))
	if not days then
		return "-"
	end
	return days < 1 and L["under a day"] or string.format(L["about %d days"], math.floor(days + 0.5))
end

local function sellsColumn(pe)
	return {
		id = "sellsPerDay", label = L["Sales a day"], justifyH = "RIGHT", width = 70, sortable = true, defaultSort = "desc",
		sortValue = function(row) return sellsPerDay(pe, row) or 0 end,
		getText = function(row)
			local perDay = sellsPerDay(pe, row)
			return perDay and pe:FormatSellsPerDay(perDay) or "-"
		end,
	}
end

-- Header tooltips of the Market table and the hourly history table: what each column shows and how
-- it is worked out. The usual price adds its window, which is a setting, when the tooltip opens.
local COLUMN_HELP = {
	price = { L["Lowest price"], L["The cheapest price for one, among the listings of your last scan of this item."] },
	marketHigh = { L["Highest price"], L["The dearest price for one, among the listings of your last scan of this item."] },
	vsUsual = { L["Vs usual"], L["How far the lowest price is from the usual price. Below zero: cheaper than usual, a possible buy."] },
	sellsPerDay = { L["Sales a day, estimated"],
		L["From drops in the listed quantity between scans up to a day apart. Runs high: cancelled and expired auctions count too. Never below your own sales."] },
	sampleSize = { L["Quantity"], L["Units listed in your last scan, all sellers together."] },
	listingCount = { L["Listings"], L["How many auctions those units are spread over."] },
	seenAt = { L["Seen"], L["When a scan last saw this item listed."] },
	at = { L["Hour"], L["Each full scan saves one hour of prices. The desktop app fills hours you did not scan."] },
	last = { L["Price"], L["The lowest price for one at the last scan in that hour."] },
	qty = { L["Quantity"], L["Units listed in that hour."] },
}

local function addColumnHelp(columns)
	for _, column in ipairs(columns) do
		local help = COLUMN_HELP[column.id]
		if help then
			column.tooltipTitle, column.tooltipText = help[1], help[2]
		end
	end
	return columns
end

local function usualHelpLines(pe)
	local days = tonumber(pe:GetSetting("auction.usualPriceDays", 14)) or 14
	return {
		string.format(L["The middle value (median) of each day's lowest price over the last %d days, so one odd day does not move it."], days),
		L["Shown once an item has scans on 5 days."],
	}
end

-- The Market table's "Usual" and "Vs usual" columns; "-" until an item has 5 days of scans.
local function usualColumns(pe)
	local function usualOf(row)
		local usual = pe:GetUsualPriceWithServer(row.storageKey)
		return usual and usual.usual
	end
	local function vsUsual(row)
		local usual = usualOf(row)
		return usual and row.price and (row.price - usual) / usual
	end
	-- As wide as Lowest, whose prices it shares: measuring it would work out every row's usual price.
	local usual = pe:MoneyColumn({ id = "usual", label = L["Usual"], width = 86, value = usualOf, fitWidthOf = "price" })
	usual.tooltipTitle = L["Usual price"]
	usual.getTooltipLines = function() return usualHelpLines(pe) end
	return usual, {
		id = "vsUsual", label = L["Vs usual"], justifyH = "RIGHT", width = 64, sortable = true, defaultSort = "asc",
		sortValue = function(row) return vsUsual(row) or 0 end,
		getText = function(row) return pe:FormatSignedPercent(vsUsual(row)) end,
	}
end

-- "26g x4 · 30g x12 · 38g x70": the cheapest price levels from the last full scan.
local function priceStepsText(pe, rowData)
	local steps = pe.GetPriceSteps and pe:GetPriceSteps(rowData.itemID)
	if not steps or #steps == 0 then
		return "-"
	end
	local parts = {}
	for index = 1, math.min(#steps, 6), 2 do
		parts[#parts + 1] = pe:FormatCopperShort(steps[index]) .. " x" .. pe:FormatNumberGrouped(steps[index + 1])
	end
	return table.concat(parts, " · ")
end

-- "+46% after 9 for 26g 40s": the largest jump between price levels and what clearing up to it costs.
local function priceGapText(pe, rowData)
	local steps = pe.GetPriceSteps and pe:GetPriceSteps(rowData.itemID)
	local gap = steps and pe.MarketSignals.FindPriceGap(steps, 0.1)
	if not gap then
		return "-"
	end
	return string.format(L["+%d%% after %s for %s"], math.floor(gap.gapPct * 100 + 0.5),
		pe:FormatNumberGrouped(gap.belowQty), pe:FormatCopperShort(gap.belowCost))
end

local WEEKDAYS = { L["Mon"], L["Tue"], L["Wed"], L["Thu"], L["Fri"], L["Sat"], L["Sun"] }

-- Why there is no weekday pattern: "Needs 5 weeks of prices, has 10 days", or none stands out.
local function noWeekdayText(coverage)
	if coverage and coverage.weeks < coverage.minWeeks then
		return string.format(L["Needs %d weeks of prices, has %d days"], coverage.minWeeks, coverage.days)
	end
	return L["No day stands out"]
end

-- "Cheapest Wed -6%, dearest Tue +8% (6 weeks)", from the item's daily prices (website days included).
local function weekdayText(pe, rowData)
	local pattern, coverage = pe:GetWeekdayPattern(rowData.storageKey)
	if not pattern then
		return noWeekdayText(coverage)
	end
	local function part(weekday)
		return string.format("%s %+d%%", WEEKDAYS[weekday], math.floor(pattern.byDay[weekday] * 100 + 0.5))
	end
	return string.format(L["Cheapest %s, priciest %s (%d weeks)"], part(pattern.cheapest), part(pattern.dearest), pattern.weeks)
end

-- Key facts of one Market row for the item view.
local function marketFactRows(pe, rowData)
	return {
		{ "Lowest", pe:FormatCopperFull(rowData.price) },
		{ "Highest", pe:FormatCopperFull(rowData.marketHigh or rowData.price) },
		{ L["Usual price"], usualPriceText(pe, rowData) },
		{ L["Usual range"], usualRangeText(pe, rowData) },
		{ L["Sales a day, estimated"], sellsFactText(pe, rowData) },
		{ L["Sale rate, estimated"], pe:SaleRateFactText(rowData) },
		{ L["Listed supply lasts"], supplyFactText(pe, rowData) },
		{ L["By weekday"], weekdayText(pe, rowData) },
		{ L["Cheapest steps"], priceStepsText(pe, rowData) },
		{ L["Biggest price jump"], priceGapText(pe, rowData) },
		{ "Quantity", pe:FormatNumberGrouped(rowData.sampleSize or 0) },
		{ "Listings", (tonumber(rowData.listingCount) or 0) > 0 and pe:FormatNumberGrouped(rowData.listingCount) or "-" },
		{ "Seen", pe:FormatScanTimestamp(rowData.seenAt) },
	}
end

function Tradewright:BuildMarketTableColumns()
	local pe = self
	local function count(id, label, field, width, optional)
		return {
			id = id, label = label, justifyH = "RIGHT", width = width, sortable = true, defaultSort = "desc", optional = optional,
			sortValue = function(row) return row[field] or 0 end,
			getText = function(row)
				local n = tonumber(row[field]) or 0
				return n > 0 and pe:FormatNumberGrouped(n) or "-"
			end,
		}
	end
	local usual, vsUsual = usualColumns(pe)
	return addColumnHelp({
		self:CreateItemColumn({
			label = L["Item"], defaultSort = "asc",
			getItemID = function(row) return row.itemID end,
			getName = function(row) return pe:GetItemDisplayName(row.itemID) end,
			sortValue = function(row) return row.name or "" end,
		}),
		pe:MoneyColumn({ id = "price", label = L["Lowest"], width = 86 }),
		pe:MoneyColumn({ id = "marketHigh", label = L["Highest"], width = 86, value = function(row) return row.marketHigh or row.price end }),
		usual, vsUsual, pe:PriceTrendColumn(), pe:ListedTrendColumn(), sellsColumn(pe), pe:SaleRateColumn(),
		count("sampleSize", L["Qty"], "sampleSize", 60),
		count("listingCount", L["Listings"], "listingCount", 60, true),
		{
			id = "seenAt", label = L["Seen"], justifyH = "RIGHT", width = 64, sortable = true, defaultSort = "desc", optional = true,
			sortValue = function(row) return row.seenAt or 0 end,
			getText = function(row) return pe:FormatShortTime(row.seenAt) end,
		},
	})
end

function Tradewright:LayoutMarketPanel(panel)
	if not panel then
		return
	end
	local selected = self.ui.marketSelectedRow ~= nil
	panel.detailEmpty:SetShown(not selected)
	panel.detailBody:SetShown(selected)
end

-- One auction listing's history: optional header, key facts, hourly price graph and the recent hours.
-- Used by the Market tab detail card and the item details window. `opts.noHeader` hides the header.
-- The newest 48 hours of a listing's history as chart series, and as table rows newest first.
function Tradewright:BuildMarketChartSeries(points)
	local primary, secondary, quantity, recent = {}, {}, {}, {}
	for i = self.MarketLogic.FirstRecentHour(points, self:Now()), #points do
		local p = points[i]
		primary[#primary + 1] = { at = p.at, value = p.last or p.avg or p.min or 0, meta = { min = p.min, max = p.max } }
		if p.min then
			secondary[#secondary + 1] = { at = p.at, value = p.min }
		end
		quantity[#quantity + 1] = { at = p.at, value = p.qty or 0 }
		table.insert(recent, 1, p)
	end
	for index, p in ipairs(recent) do
		p._rowIdentity = index
	end
	return { primary = primary, secondary = secondary, quantity = quantity }, recent
end

-- The hourly history points of one auction storage key, own scans and the app's hours, oldest first.
function Tradewright:GetMarketHistoryPoints(storageKey)
	local auction = self:InitAuctionDB()
	local hourly = auction and auction.history and auction.history.hourly and auction.history.hourly[storageKey]
	local MarketLogic = self.MarketLogic
	return MarketLogic and MarketLogic.BuildMarketHistorySeries and MarketLogic.BuildMarketHistorySeries(self:MergeServerHours(hourly, storageKey)) or {}
end

local function createHistoryTable(pe, view)
	view.historyTable = pe:CreateReusableTable(view, {
		autoFitToScroll = true,
		emptyTitle = L["No history"],
		emptyHint = L["Each full scan saves one hour of prices."],
	})
	view.historyTable.frame:SetPoint("TOPLEFT", view.graph, "BOTTOMLEFT", 0, -8)
	view.historyTable.frame:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 0, 0)
	view.historyTable:SetColumns(addColumnHelp({
		{ id = "at", label = L["Hour"], width = 80, flex = 1, minWidth = 60, getText = function(p) return pe:FormatHistoryHour(p) end },
		{ id = "last", label = L["Price"], width = 78, justifyH = "RIGHT", fitContent = true,
			getText = function(p) return pe:FormatCopperShort(p.last or p.avg or p.min) end },
		{ id = "qty", label = L["Qty"], width = 52, justifyH = "RIGHT", getText = function(p) return pe:FormatNumberGrouped(p.qty or 0) end },
	}))
end

-- The optional item header and the key facts list below it.
local function createHistoryFacts(pe, view, opts)
	local top = view
	if not opts.noHeader then
		view.header = pe:CreateDetailHeader(view, nil, function()
			local row = view.row
			if row then
				pe:ShowItemDetailsWindow(row.itemID, row.storageKey)
			end
		end)
		view.header:SetPoint("TOPLEFT")
		view.header:SetPoint("TOPRIGHT")
		top = view.header
	end
	view.facts = pe:CreateKeyValueList(view)
	view.facts:SetPoint("TOPLEFT", top, top == view and "TOPLEFT" or "BOTTOMLEFT", 0, top == view and 0 or -10)
	view.facts:SetPoint("TOPRIGHT", top, top == view and "TOPRIGHT" or "BOTTOMRIGHT", 0, top == view and 0 or -10)
end

function Tradewright:CreateMarketHistoryView(parent, opts)
	opts = opts or {}
	local pe = self
	local view = CreateFrame("Frame", nil, parent)
	createHistoryFacts(self, view, opts)
	local graphHeading = self:CreateMarketChartHeading(view)
	view.graph = self:CreateTimeSeriesGraph(view, {
		showTitle = false,
		plotHeight = opts.plotHeight or 96,
		emptyText = L["No price history for this range yet. Run a full scan at the auction house."],
		yFormatter = function(v) return pe:FormatCopperShort(v) end,
	})
	view.graph:SetPoint("TOPLEFT", graphHeading, "BOTTOMLEFT", 0, -6)
	createHistoryTable(self, view)
	view:SetScript("OnSizeChanged", function(self, width)
		self.graph:SetWidth(width)
	end)

	-- rowData: a Market browser row (storageKey, itemID, price, marketHigh, sampleSize, listingCount, seenAt).
	function view:ShowRow(rowData)
		self.row = rowData
		if self.header then
			-- Not rowData.name: that was read when the list was built and may still be the "#id" placeholder.
			self.header:SetItem(rowData.itemID, pe:GetItemDisplayName(rowData.itemID),
				string.format(L["Item %s · %s"], tostring(rowData.itemID or "?"), rowData.scope == "commodity" and "commodity" or "item"))
		end
		self.facts:SetRows(marketFactRows(pe, rowData))
		local series, recent = pe:BuildMarketChartSeries(pe:GetMarketHistoryPoints(rowData.storageKey))
		self.historyTable:SetRows(recent)
		pe:ShowMarketChart(self, rowData, series)
	end
	return view
end

-- The Market browser row for one storage key, or nil when nothing is saved under it.
function Tradewright:GetMarketRowForStorageKey(storageKey)
	local auction = self:InitAuctionDB()
	if not (auction and storageKey) then
		return nil
	end
	local commodity = auction.snapshot.commodities[storageKey]
	local item = self.ServerDataLogic.FresherListing(auction.snapshot.items[storageKey], self:GetServerListings()[storageKey])
	if not (commodity or item) then
		return nil
	end
	return self.MarketLogic.BuildMarketBrowserRows(
		commodity and { [storageKey] = commodity } or {},
		item and { [storageKey] = item } or {},
		{ resolveName = function(itemID) return Tradewright:GetItemDisplayName(itemID, true) end })[1]
end

function Tradewright:OnMarketFilterChanged()
	self:SaveMarketFilters()
	self:RefreshMarketTab()
end

-- A dropdown editing the market filter `key` (a multi-choice selection).
function Tradewright:CreateMarketFilterDropdown(parent, key, config)
	local pe, filters = self, self:GetMarketFilters()
	config.getSelection = function() return filters[key] end
	config.setSelection = config.setSelection or function(selection) filters[key] = selection end
	config.onChanged = function() pe:OnMarketFilterChanged() end
	return self:CreateMultiSelectDropdown(parent, config)
end

-- Row 1: search, item class, subclass, expansion (retail), quality.
function Tradewright:CreateMarketToolbar(panel)
	local pe, filters = self, self:GetMarketFilters()
	panel.toolbar = CreateFrame("Frame", nil, panel)
	panel.toolbar:SetPoint("TOPLEFT")
	panel.toolbar:SetPoint("TOPRIGHT")
	panel.toolbar:SetHeight(26)
	panel.qualityDropdown = self:CreateMarketFilterDropdown(panel.toolbar, "qualities", {
		width = 128, allLabel = L["Any quality"], getOptions = function() return pe:GetQualityFilterOptions() end })
	panel.qualityDropdown:SetPoint("RIGHT")
	panel.subclassDropdown = self:CreateMarketFilterDropdown(panel.toolbar, "subclasses", { width = 150, allLabel = L["All subclasses"] })
	panel.classDropdown = self:CreateMarketFilterDropdown(panel.toolbar, "classes", { width = 150, allLabel = L["All classes"],
		setSelection = function(selection)
			filters.classes = selection
			filters.subclasses = {}
		end })
	local chain = { panel.qualityDropdown }
	if self.IS_RETAIL then
		panel.expansionDropdown = self:CreateMarketFilterDropdown(panel.toolbar, "expansions", {
			width = 140, allLabel = L["All expansions"], getOptions = function() return pe:GetExpansionFilterOptions() end })
		chain[#chain + 1] = panel.expansionDropdown
	end
	chain[#chain + 1] = panel.subclassDropdown
	chain[#chain + 1] = panel.classDropdown
	self:ChainLeft(chain, 8)
	self.ui.marketSearchBox = self:CreateSearchBox(panel.toolbar, L["Search the last scan"], function()
		pe:RefreshMarketTab()
	end)
	self.ui.marketSearchBox:SetPoint("LEFT", 6, 0)
	self.ui.marketSearchBox:SetPoint("RIGHT", panel.classDropdown, "LEFT", -14, 0)
end

-- A gold amount box for the market filter `key`.
function Tradewright:CreateMarketPriceBox(parent, placeholder, key)
	local pe, filters = self, self:GetMarketFilters()
	local box = self:CreateSearchBox(parent, placeholder, function(text)
		filters[key] = tonumber(text)
		pe:OnMarketFilterChanged()
	end, 0.4)
	box:SetNumeric(true)
	box:SetMaxLetters(7)
	box:SetWidth(64)
	box:SetJustifyH("RIGHT")
	return box
end

local NAME_PROGRESS_SEC = 0.5

-- Right end of the filter row: how far the background lookup of item names is, gone once done.
-- Search misses the items still to come.
function Tradewright:CreateMarketNameProgress(panel)
	local pe = self
	local progress = CreateFrame("Frame", nil, panel.filterRow)
	progress:SetPoint("TOPLEFT", panel.resetFilters, "TOPRIGHT", 14, 0)
	progress:SetPoint("BOTTOMRIGHT", panel.filterRow, "BOTTOMRIGHT")
	local text = self:CreateText(progress, "GameFontHighlightSmall", "gold", "RIGHT")
	text:SetAllPoints()
	text:SetWordWrap(false)
	local sinceUpdate, wasPending = NAME_PROGRESS_SEC, false
	progress:SetScript("OnUpdate", function(_, elapsed)
		sinceUpdate = sinceUpdate + elapsed
		if sinceUpdate < NAME_PROGRESS_SEC then
			return
		end
		sinceUpdate = 0
		local pending, total = pe:GetPendingItemNameCount()
		text:SetText(pending > 0 and string.format(L["Looking up item names: %s of %s"],
			pe:FormatNumberGrouped(total - pending), pe:FormatNumberGrouped(total)) or "")
		if wasPending ~= (pending > 0) then
			wasPending = pending > 0
			pe:RefreshMarketTab(true)
		end
	end)
end

-- Row 2: owned only, price range in gold, reset; when the last full scan ran on the right.
function Tradewright:CreateMarketFilterRow(panel)
	local pe, filters = self, self:GetMarketFilters()
	local row = CreateFrame("Frame", nil, panel)
	row:SetPoint("TOPLEFT", panel.toolbar, "BOTTOMLEFT", 0, -8)
	row:SetPoint("TOPRIGHT", panel.toolbar, "BOTTOMRIGHT", 0, -8)
	row:SetHeight(26)
	panel.filterRow = row
	panel.ownedOnly = self:CreateCheckbox(row, L["Only items I own"], function(checked)
		filters.ownedOnly = checked
		pe:OnMarketFilterChanged()
	end)
	panel.ownedOnly:SetPoint("LEFT")
	panel.priceLabel = self:CreateText(row, "GameFontHighlightSmall", "textMuted")
	panel.priceLabel:SetPoint("LEFT", panel.ownedOnly, "RIGHT", 16, 0)
	panel.priceLabel:SetText(L["Lowest price"])
	panel.minGold = self:CreateMarketPriceBox(row, L["Min g"], "minGold")
	panel.minGold:SetPoint("LEFT", panel.priceLabel, "RIGHT", 12, 0)
	panel.priceDash = self:CreateText(row, "GameFontHighlightSmall", "textMuted")
	panel.priceDash:SetPoint("LEFT", panel.minGold, "RIGHT", 10, 0)
	panel.priceDash:SetText("to")
	panel.maxGold = self:CreateMarketPriceBox(row, L["Max g"], "maxGold")
	panel.maxGold:SetPoint("LEFT", panel.priceDash, "RIGHT", 12, 0)
	panel.resetFilters = self:CreateButton(row, L["Reset filters"], function() pe:ResetMarketFilters() end, { small = true })
	panel.resetFilters:SetPoint("LEFT", panel.maxGold, "RIGHT", 14, 0)
	self:CreateMarketNameProgress(panel)
end

-- Detail pane, always shown: empty state until a row is picked.
function Tradewright:CreateMarketDetailCard(panel)
	panel.detailCard = self:CreateInset(panel)
	panel.detailCard:SetPoint("TOPRIGHT", panel.filterRow, "BOTTOMRIGHT", 0, -GAP)
	panel.detailCard:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
	panel.detailCard:SetWidth(DETAIL_WIDTH)
	panel.detailEmpty = self:CreateEmptyState(panel.detailCard)
	panel.detailEmpty:SetAllPoints()
	panel.detailEmpty:SetMessage(L["Select an item"], L["Click a row to see its prices and hourly history from past scans."])
	panel.detailBody = self:CreateMarketHistoryView(panel.detailCard)
	panel.detailBody:SetPoint("TOPLEFT", PAD, -PAD)
	panel.detailBody:SetPoint("BOTTOMRIGHT", -PAD, PAD)
end

function Tradewright:OnMarketRowClick(panel, rowData, tableWidget)
	if self:HandleItemRowModifiedClick(rowData and rowData.itemID) then
		return
	end
	self.ui.marketSelectedStorageKey = rowData and rowData.storageKey
	self.ui.marketSelectedRow = rowData
	tableWidget:SetSelectedRow(rowData)
	self:RenderMarketDetails(rowData)
	self:LayoutMarketPanel(panel)
end

-- Table fills the rest.
function Tradewright:CreateMarketTable(panel)
	local pe, ui = self, self.ui
	local marketTable = self:CreateReusableTable(panel, {
		footer = true, columnsKey = "market",
		emptyTitle = L["No prices yet"],
		emptyHint = L["Open the auction house and run a full scan."],
		isRowSelected = function(rowData)
			return rowData and rowData.storageKey ~= nil and rowData.storageKey == ui.marketSelectedStorageKey
		end,
		maxRows = MAX_ROWS, viewportVirtualize = true, virtualOverscan = 8, autoFitToScroll = true,
		sortKey = self:GetSetting("market.sortColumn", "name"),
		sortAsc = self:GetSetting("market.sortAsc", true) ~= false,
		onSortChanged = function(key, asc)
			pe:SetSetting("market.sortColumn", key)
			pe:SetSetting("market.sortAsc", asc)
		end,
		onRowEnter = function(rowFrame, rowData)
			pe:ShowItemRowTooltip(rowFrame, rowData and rowData.itemID, {
				{ L["Highest listing"], pe:FormatCopperShort(rowData and (rowData.marketHigh or rowData.price)) },
			}, L["Click for history · Shift-click to link"])
		end,
		onRowLeave = function() GameTooltip:Hide() end,
		onRowClick = function(_, rowData, _, tableWidget) pe:OnMarketRowClick(panel, rowData, tableWidget) end,
	})
	marketTable.frame:SetPoint("TOPLEFT", panel.filterRow, "BOTTOMLEFT", 0, -GAP)
	marketTable.frame:SetPoint("BOTTOMRIGHT", panel.detailCard, "BOTTOMLEFT", -GAP, 0)
	marketTable:SetColumns(self:BuildMarketTableColumns())
	-- Under the empty list's message, while the filters are what empties it (RefreshMarketTableTexts).
	local empty = marketTable.emptyFrame
	marketTable.emptyReset = self:CreateButton(empty, L["Reset filters"], function() pe:ResetMarketFilters() end, { small = true })
	-- From the middle, not from the hint: its anchors give it no usable bottom edge.
	marketTable.emptyReset:SetPoint("TOP", empty, "CENTER", 0, -28)
	marketTable.emptyReset:SetFrameLevel(marketTable.scrollFrame:GetFrameLevel() + 20)
	marketTable.emptyReset:Hide()
	return marketTable
end

function Tradewright:EnsureMarketPanel(container)
	local ui = self.ui
	if ui.marketPanel then
		return ui.marketPanel
	end
	local panel = CreateFrame("Frame", nil, container)
	panel:SetAllPoints()
	ui.marketPanel = panel
	self:CreateMarketToolbar(panel)
	self:CreateMarketFilterRow(panel)
	self:CreateMarketDetailCard(panel)
	ui.marketTable = self:CreateMarketTable(panel)
	panel.marketTable = ui.marketTable
	panel:SetScript("OnSizeChanged", function()
		Tradewright:LayoutMarketPanel(panel)
	end)
	self:LayoutMarketPanel(panel)
	return panel
end

-- Market filter state, kept in settings so it survives a reload.
function Tradewright:GetMarketFilters()
	local ui = self.ui
	if not ui.marketFilters then
		local saved = self:GetSetting("market.filters", {}) or {}
		ui.marketFilters = {
			classes = saved.classes or {},
			subclasses = saved.subclasses or {},
			qualities = saved.qualities or {},
			expansions = saved.expansions or {},
			ownedOnly = saved.ownedOnly == true,
			minGold = tonumber(saved.minGold),
			maxGold = tonumber(saved.maxGold),
		}
	end
	return ui.marketFilters
end

function Tradewright:SaveMarketFilters()
	self:SetSetting("market.filters", self:GetMarketFilters())
end

function Tradewright:ResetMarketFilters()
	local panel = self.ui.marketPanel
	self.ui.marketFilters = { classes = {}, subclasses = {}, qualities = {}, expansions = {}, ownedOnly = false }
	self:SaveMarketFilters()
	if panel then
		panel.minGold:SetText("")
		panel.maxGold:SetText("")
		panel.minGold:UpdatePlaceholder()
		panel.maxGold:UpdatePlaceholder()
	end
	self:RefreshMarketTab()
end

-- Switches to the Market tab with this listing selected (shown when the current filters include it).
function Tradewright:OpenMarketItem(storageKey)
	self.ui.marketSelectedStorageKey = storageKey
	self:ShowDashboardTab("market")
end

function Tradewright:RenderMarketDetails(rowData)
	local ui = self.ui
	local panel = ui and ui.marketPanel
	if not panel then
		return
	end
	if not rowData then
		self:LayoutMarketPanel(panel)
		return
	end

	panel.detailBody:ShowRow(rowData)
	self:LayoutMarketPanel(panel)
end

-- Fills the class and subclass dropdowns from the listed items and syncs the other filter controls.
function Tradewright:RefreshMarketFilterControls(panel, filters, allRows)
	local classOptions, subclassesFor = self:BuildItemClassOptions(allRows)
	filters.classes = self:NormalizeFilterSelection(filters.classes, classOptions)
	local subclassOptions = subclassesFor(filters.classes)
	filters.subclasses = self:NormalizeFilterSelection(filters.subclasses, subclassOptions)
	panel.classDropdown:SetOptions(classOptions)
	panel.subclassDropdown:SetOptions(subclassOptions)
	panel.qualityDropdown:RefreshText()
	if panel.expansionDropdown then
		panel.expansionDropdown:RefreshText()
	end
	panel.ownedOnly.check:SetChecked(filters.ownedOnly)
	-- Restore a saved gold bound into an empty box, but never overwrite what the player is typing.
	for _, key in ipairs({ "minGold", "maxGold" }) do
		local box = panel[key]
		if filters[key] and box:GetText() == "" and not box:HasFocus() then
			box:SetText(tostring(filters[key]))
		end
	end
end

-- Empty-state and footer texts: an empty table means "no prices" before any scan, "no match yet" while
-- item names are looked up, else "nothing matches". `foundCount`: rows the search found, before the filters.
function Tradewright:RefreshMarketTableTexts(marketTable, shownCount, totalCount, foundCount)
	marketTable.emptyReset:SetShown(foundCount > 0)
	if foundCount > 0 then
		marketTable:SetEmptyText(L["Hidden by your filters"],
			string.format(L["Items found by the search: %s."], self:FormatNumberGrouped(foundCount)))
	elseif totalCount > 0 and self:GetPendingItemNameCount() > 0 then
		marketTable:SetEmptyText(L["No match yet"], L["Item names are still being looked up. Matches appear here as they are found."])
	elseif totalCount > 0 then
		marketTable:SetEmptyText(L["Nothing matches"], L["Change the search."])
	else
		marketTable:SetEmptyText(L["No prices yet"], L["Open the auction house and run a full scan."])
	end
	marketTable:SetFooterText(string.format(L["%s of %s items"], self:FormatNumberGrouped(shownCount), self:FormatNumberGrouped(totalCount)),
		L["Works away from the auction house"])
end

-- The shown row with the selected storage key, or nil when the filters hide it.
local function findRowByStorageKey(rows, storageKey)
	if not storageKey then
		return nil
	end
	for _, row in ipairs(rows) do
		if row.storageKey == storageKey then
			return row
		end
	end
	return nil
end

--- Redraws the Market tab when it is the active one. `noRebuild`: outdated rows stay as they are
--- instead of starting a new build (see CollectMarketBrowserRows).
function Tradewright:RefreshMarketTab(noRebuild)
	self:InitDB()
	local ui = self.ui
	if not ui or not ui.marketPanel then
		return
	end
	if ui.activeMainTab and ui.activeMainTab ~= "market" then
		return
	end
	local panel = ui.marketPanel
	local allRows, building, pricedCount = self:CollectMarketBrowserRows(noRebuild)
	local filters = self:GetMarketFilters()
	-- Not before the first rows: the class choices come from them, and none would drop the saved ones.
	if #allRows > 0 or not building then
		self:RefreshMarketFilterControls(panel, filters, allRows)
	end
	local rows = self:FilterMarketBrowserRows(allRows, filters)
	ui.marketWorkingRows = rows
	ui.marketTable:SetLoading(building and #allRows == 0 and L["Reading the last scan…"] or nil)
	ui.marketTable:SetRows(rows)
	self:RefreshMarketTableTexts(ui.marketTable, #rows, pricedCount, #allRows)

	ui.marketSelectedRow = findRowByStorageKey(rows, ui.marketSelectedStorageKey)
	self:RenderMarketDetails(ui.marketSelectedRow)
	self:LayoutMarketPanel(panel)
end
