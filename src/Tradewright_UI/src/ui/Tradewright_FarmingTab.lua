local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Farming tab: saved farms with their gold an hour when run and at today's prices and the route
-- their runs took, the "What to farm" list from Tradewright_FarmTargets.lua and the Routes view from
-- Tradewright_FarmRoutes.lua.

local FarmingTab = {}
Tradewright.FarmingTab = FarmingTab

local GAP = 12
local PAD = 10
local DETAIL_WIDTH = 300
local ROW_HEIGHT = 24
local MAX_ITEM_ROWS = 5
local MAX_SOURCE_ROWS = 4
local PERIOD_WIDTH = 120
local PERIODS = { { value = 7, label = L["Last 7 days"] }, { value = 30, label = L["Last 30 days"] }, { value = 0, label = L["All runs"] } }

local function duration(seconds)
	local minutes = math.floor((seconds or 0) / 60 + 0.5)
	if minutes >= 60 then
		return string.format("%dh %dm", math.floor(minutes / 60), minutes % 60)
	end
	return minutes .. "m"
end

-- What the farm's runs kept of their way: spots outdoors, the dungeon, or nothing for runs saved
-- before routes were kept.
local function routeText(row)
	if row.route and row.route.spots[1] then
		return string.format(L["%d spots"], #row.route.spots)
	end
	return row.instance and L["Instance"] or L["None"]
end

local function farmColumns(pe)
	return {
		{
			id = "name", label = L["Farm"], width = 200, minWidth = 140, flex = 1, sortable = true, defaultSort = "asc",
			sortValue = function(row) return row.name end,
			getText = function(row)
				return string.format(L["%s  |cff99a1ab%s · last run %s|r"], row.name, row.zone ~= "" and row.zone or L["Unknown zone"],
					pe:FormatScanTimestamp(row.lastRunAt))
			end,
		},
		{
			id = "runs", label = L["Runs"], justifyH = "RIGHT", width = 44, sortable = true, defaultSort = "desc",
			sortValue = function(row) return row.runs end,
			getText = function(row) return tostring(row.runs) end,
		},
		{
			id = "time", label = L["Time"], justifyH = "RIGHT", width = 64, sortable = true, defaultSort = "desc",
			sortValue = function(row) return row.activeSeconds end,
			getText = function(row) return duration(row.activeSeconds) end,
		},
		{
			id = "run", label = L["A run"], justifyH = "RIGHT", width = 56, sortable = true, defaultSort = "desc",
			sortValue = function(row) return row.usualRunSeconds end,
			getText = function(row) return duration(row.usualRunSeconds) end,
		},
		pe:MoneyColumn({ id = "then", label = L["Then"], field = "thenPerHour", width = 74, optional = true }),
		pe:MoneyColumn({ id = "now", label = L["Now"], field = "nowPerHour", width = 74 }),
		{
			id = "change", label = L["Change"], justifyH = "RIGHT", width = 60, sortable = true, defaultSort = "desc", optional = true,
			sortValue = function(row) return row.changePct or 0 end,
			getText = function(row) return pe:FormatSignedPercent(row.changePct) end,
		},
		{
			id = "routeSpots", label = L["Route"], justifyH = "RIGHT", width = 64, sortable = true, defaultSort = "desc",
			sortValue = function(row) return #row.route.spots end,
			getText = routeText,
		},
	}
end

-- The mobs and nodes the farm's runs looted most, an hour, named from the sightings store.
local function sourceRows(pe, row)
	local sources = {}
	for sourceKey, loots in pairs(row.route.sources) do
		sources[#sources + 1] = { sourceKey = sourceKey, loots = loots }
	end
	table.sort(sources, function(a, b) return a.loots > b.loots end)
	local rows, hours = {}, math.max(row.sourceSeconds, 1) / 3600
	for index = 1, math.min(#sources, MAX_SOURCE_ROWS) do
		local source = pe:DescribeLootSource(sources[index].sourceKey)
		rows[index] = { pe:LootSourceName(source), string.format(L["%.0f an hour"], sources[index].loots / hours) }
	end
	return rows
end

-- Gold an hour now and then, the route, what dropped per hour, then what was looted.
local function detailRows(pe, row)
	local rows = {
		{ L["Gold an hour, today's prices"], pe:FormatCopperShort(row.nowPerHour) },
		{ L["When you farmed it"], pe:FormatCopperShort(row.thenPerHour) },
		{ L["Share from items known to sell"], string.format("%d%%", math.floor(row.liquidShare * 100 + 0.5)) },
		{ L["Route from your runs"], routeText(row) },
		{ L["Mobs and nodes looted an hour"], string.format("%.0f", row.targetsPerHour) },
		{ "", "" },
	}
	for index = 1, math.min(#row.perHourByItem, MAX_ITEM_ROWS) do
		local item = row.perHourByItem[index]
		rows[#rows + 1] = {
			string.format(L["%s, %.1f an hour"], pe:GetItemDisplayName(item.itemID), item.qtyPerHour),
			pe:FormatCopperShort(item.valuePerHour),
		}
	end
	local sources = sourceRows(pe, row)
	if sources[1] then
		rows[#rows + 1] = { "", "" }
	end
	for _, source in ipairs(sources) do
		rows[#rows + 1] = source
	end
	return rows
end

-- Starts a run of the selected farm, and follows its route when its runs kept one.
local function startSelected(pe, panel)
	local row = panel.selected
	if not row then
		return
	end
	pe:StartFarmRun(row.name)
	if row.route.spots[1] then
		pe:FollowRoute(row.name, pe:FarmRouteSpots(row.route))
	end
	FarmingTab:Refresh()
end

-- "Start this farm", Rename and Delete at the bottom of the side pane.
local function buildDetailButtons(pe, panel, card)
	card.start = pe:CreateButton(card.body, L["Start this farm"], function() startSelected(pe, panel) end,
		{ tooltip = L["Starts a new run under this name, and follows its route when its runs kept one. Saving it adds it to this farm's totals."] })
	card.start:SetPoint("BOTTOMLEFT")
	card.delete = pe:CreateButton(card.body, L["Delete"], function()
		local row = panel.selected
		if not row then
			return
		end
		-- A second click on the same farm confirms.
		if panel.deleteArmed ~= row.name then
			panel.deleteArmed = row.name
			card.delete:SetText(L["Click again to delete"])
			return
		end
		pe:DeleteFarm(row.name)
		panel.selected, panel.deleteArmed = nil, nil
		FarmingTab:Refresh()
	end)
	card.delete:SetPoint("BOTTOMRIGHT")
	card.rename = pe:CreateButton(card.body, L["Rename"], function()
		if panel.selected then
			pe:AskToRenameFarm(panel.selected.name, function(newName)
				panel.selected.name = newName
				FarmingTab:Refresh()
			end)
		end
	end)
	card.rename:SetPoint("RIGHT", card.delete, "LEFT", -6, 0)
	card.start:SetPoint("RIGHT", card.rename, "LEFT", -6, 0)
end

local function buildDetail(pe, panel)
	local card = pe:CreateInset(panel)
	card:SetWidth(DETAIL_WIDTH)
	card.empty = pe:CreateEmptyState(card)
	card.empty:SetAllPoints()
	card.empty:SetMessage(L["Select a farm"], L["Click a farm to see what dropped and what it is worth today."])
	card.body = CreateFrame("Frame", nil, card)
	card.body:SetPoint("TOPLEFT", PAD, -PAD)
	card.body:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	card.title = pe:CreateText(card.body, "GameFontHighlight")
	card.title:SetPoint("TOPLEFT")
	card.title:SetPoint("TOPRIGHT")
	card.subtitle = pe:CreateText(card.body, "GameFontHighlightSmall", "textMuted")
	card.subtitle:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -2)
	card.subtitle:SetPoint("TOPRIGHT", card.title, "BOTTOMRIGHT", 0, -2)
	card.facts = pe:CreateKeyValueList(card.body)
	card.facts:SetPoint("TOPLEFT", card.subtitle, "BOTTOMLEFT", 0, -10)
	card.facts:SetPoint("TOPRIGHT", card.subtitle, "BOTTOMRIGHT", 0, -10)
	card.facts:SetHeight((8 + MAX_ITEM_ROWS + MAX_SOURCE_ROWS) * 16)
	card.note = pe:CreateParagraph(card.body)
	card.note:SetPoint("TOPLEFT", card.facts, "BOTTOMLEFT", 0, -10)
	card.note:SetPoint("TOPRIGHT", card.facts, "BOTTOMRIGHT", 0, -10)
	card.note:SetText(L["Worth now is the usual price after the cut for items known to sell, and vendor price for the rest."]
		.. L[" Names and spots come from your loot record; a farm only keeps which ones it passed."])
	buildDetailButtons(pe, panel, card)
	return card
end

local function showDetail(pe, panel, row)
	local card = panel.detail
	panel.selected, panel.deleteArmed = row, nil
	card.empty:SetShown(row == nil)
	card.body:SetShown(row ~= nil)
	if not row then
		return
	end
	card.title:SetText(row.name)
	card.subtitle:SetText(string.format(L["%s · %d runs · %s"], row.zone ~= "" and row.zone or L["Unknown zone"], row.runs, duration(row.activeSeconds)))
	card.facts:SetRows(detailRows(pe, row))
	card.delete:SetText(L["Delete"])
	card.start:SetText(row.route.spots[1] and L["Start and follow route"] or L["Start this farm"])
	card.start:SetEnabled(pe:GetCurrentFarmRun() == nil)
end

-- Status text on the left, Start farm on the right.
local function buildToolbar(pe, panel)
	panel.toolbar = CreateFrame("Frame", nil, panel)
	panel.toolbar:SetPoint("TOPLEFT")
	panel.toolbar:SetPoint("TOPRIGHT")
	panel.toolbar:SetHeight(26)
	panel.status = pe:CreateText(panel.toolbar, "GameFontHighlightSmall", "textMuted")
	local lastViewButton = pe:BuildFarmViewButtons(panel, function() FarmingTab:Refresh() end)
	panel.status:SetPoint("LEFT", lastViewButton, "RIGHT", GAP, 0)
	panel.startButton = pe:CreateButton(panel.toolbar, L["Start farm"], function()
		if pe:GetCurrentFarmRun() then
			pe:ToggleFarmWindow()
		else
			pe:StartFarmRun()
		end
		FarmingTab:Refresh()
	end)
	panel.startButton:SetPoint("RIGHT")
	panel.period = pe:CreateSettingDropdown(panel.toolbar, {
		setting = "farming.periodDays", default = 0, width = PERIOD_WIDTH, choices = PERIODS,
		onChanged = function() FarmingTab:Refresh() end,
	})
	panel.period:SetPoint("RIGHT", panel.startButton, "LEFT", -GAP, 0)
	panel.status:SetPoint("RIGHT", panel.period, "LEFT", -GAP, 0)
end

local function buildTable(pe, panel)
	return pe:CreateReusableTable(panel, {
		footer = true,
		rowHeight = ROW_HEIGHT,
		autoFitToScroll = true,
		sortKey = "now",
		sortAsc = false,
		emptyTitle = L["No farms yet"],
		emptyHint = L["Press Start farm, loot for a while, then stop it from the farm window."],
		isRowSelected = function(row)
			return panel.selected ~= nil and row ~= nil and row.name == panel.selected.name
		end,
		onRowClick = function(_, row, _, tableWidget)
			-- The side pane records the selection that the table's highlight reads, so it goes first.
			showDetail(pe, panel, row)
			tableWidget:SetSelectedRow(row)
		end,
	})
end

local function buildPanel(pe, container)
	local panel = CreateFrame("Frame", nil, container)
	panel:SetAllPoints()
	buildToolbar(pe, panel)
	panel.statsRow = CreateFrame("Frame", nil, panel)
	panel.statsRow:SetPoint("TOPLEFT", panel.toolbar, "BOTTOMLEFT", 0, -GAP)
	panel.statsRow:SetPoint("TOPRIGHT", panel.toolbar, "BOTTOMRIGHT", 0, -GAP)
	panel.statsRow:SetHeight(58)
	panel.stats = pe:CreateStats(panel.statsRow, { "timeWeek", "timeMonth", "farmed", "bestFarm" })
	panel.detail = buildDetail(pe, panel)
	panel.detail:SetPoint("TOPRIGHT", panel.statsRow, "BOTTOMRIGHT", 0, -GAP)
	panel.detail:SetPoint("BOTTOMRIGHT")
	panel.table = buildTable(pe, panel)
	panel.table.frame:SetPoint("TOPLEFT", panel.statsRow, "BOTTOMLEFT", 0, -GAP)
	panel.table.frame:SetPoint("BOTTOMRIGHT", panel.detail, "BOTTOMLEFT", -GAP, 0)
	panel.table:SetColumns(farmColumns(pe))
	panel.targets = pe:CreateFarmTargetsView(panel)
	panel.targets:SetPoint("TOPLEFT", panel.toolbar, "BOTTOMLEFT", 0, -GAP)
	panel.targets:SetPoint("BOTTOMRIGHT")
	panel.routes = pe:CreateFarmRoutesView(panel)
	panel.routes:SetPoint("TOPLEFT", panel.toolbar, "BOTTOMLEFT", 0, -GAP)
	panel.routes:SetPoint("BOTTOMRIGHT")
	panel:SetScript("OnSizeChanged", function(self)
		pe:LayoutEvenRow(self.statsRow, self.stats, 0, GAP)
	end)
	showDetail(pe, panel, nil)
	return panel
end

local function refreshStats(pe, panel, rows)
	local best, value, runs = nil, 0, 0
	for _, row in ipairs(rows) do
		if not best or row.nowPerHour > best.nowPerHour then
			best = row
		end
		value, runs = value + row.valueWhenSaved, runs + row.runs
	end
	local bestPerHour = best and (string.format(L["%s an hour"], pe:FormatCopperShort(best.nowPerHour))) or "-"
	panel.stats.timeWeek:SetValues(L["Time farming, 7 days"], duration(pe:GetSecondsFarmed(7)), L["Pauses not counted"])
	panel.stats.timeMonth:SetValues(L["Time farming, 30 days"], duration(pe:GetSecondsFarmed(30)), L["Pauses not counted"])
	panel.stats.farmed:SetValues(L["Farmed"], pe:FormatCopperShort(value), string.format(L["Worth when saved · %d runs"], runs), "success")
	panel.stats.bestFarm:SetValues(L["Best farm at today's prices"], bestPerHour, best and best.name or "")
	pe:LayoutEvenRow(panel.statsRow, panel.stats, 0, GAP)
end

local function refreshStatus(pe, panel)
	local running = pe:GetCurrentFarmRun()
	panel.status:SetText(running and (string.format(L["Farm running: %s"], running.name)) or L["No farm running"])
	panel.startButton:SetText(running and L["Show farm window"] or L["Start farm"])
end

function FarmingTab:Create(container, uiState)
	uiState.farmingPanel = uiState.farmingPanel or buildPanel(Tradewright, container)
	uiState.farmingPanel:Show()
	return uiState.farmingPanel
end

function FarmingTab:ApplyTheme() -- luacheck: ignore 212
end

function FarmingTab:Refresh() -- luacheck: ignore 212
	local pe = Tradewright
	local panel = pe.ui and pe.ui.farmingPanel
	if not panel then
		return
	end
	refreshStatus(pe, panel)
	local view = pe:ApplyFarmView(panel)
	panel.period:SetShown(view == "farms")
	if view ~= "farms" then
		panel[view]:Refresh()
		return
	end
	panel.period:RefreshText()
	local rows = pe:GetFarmRows(tonumber(pe:GetSetting("farming.periodDays", 0)) or 0)
	refreshStats(pe, panel, rows)
	panel.table:SetRows(rows)
	panel.table:SetFooterText(L["Gold an hour: Then at the day's prices, Now at today's"], string.format(L["%d farms"], #rows))
	panel.table:Refresh()
	local keep
	for _, row in ipairs(rows) do
		if panel.selected and row.name == panel.selected.name then
			keep = row
		end
	end
	showDetail(pe, panel, keep)
end
