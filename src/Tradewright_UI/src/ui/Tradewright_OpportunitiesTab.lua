local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Opportunities tab: one table and side pane, switched between lists (views).
-- Each view lives in Tradewright_OpportunityViews.lua and supplies its rows, columns and side-pane text.

local OpportunitiesTab = {}
Tradewright.OpportunitiesTab = OpportunitiesTab

local GAP = 12
local PAD = 10
local DETAIL_WIDTH = 300
local TALL_ROW = 36

local function currentView(pe)
	local views = pe.OpportunityViews
	local wanted = pe:GetSetting("opportunities.view", views[1].id)
	for _, view in ipairs(views) do
		if view.id == wanted then
			return view
		end
	end
	return views[1]
end

-- Puts the selected row's suggested quantity in the auction house cart; sits above "Open in auction house".
local function createAddToCartButton(pe, panel, card)
	local button = pe:CreateButton(card.body, L["Add to cart"], function()
		local row = panel.selected
		if row and pe.AddAuctionCartItem then
			pe:AddAuctionCartItem(row.itemID, row.buyQty or 1, row.price, currentView(pe).label)
			card.openHint:SetText(string.format(L["Added %s to the cart."], pe:FormatNumberGrouped(row.buyQty or 1)))
		end
	end)
	button:SetPoint("BOTTOMLEFT", card.open, "TOPLEFT", 0, 4)
	button:SetPoint("BOTTOMRIGHT", card.open, "TOPRIGHT", 0, 4)
	return button
end

-- A list's own button for the selected row (`view.rowAction = { label, isShown(row), run(pe, row) }`),
-- in the place of "Add to cart": no list has both.
local function createRowActionButton(pe, panel, card)
	local button = pe:CreateButton(card.body, "", function()
		local action = currentView(pe).rowAction
		if action and panel.selected then
			action.run(pe, panel.selected)
			OpportunitiesTab:Refresh()
		end
	end)
	button:SetPoint("BOTTOMLEFT", card.open, "TOPLEFT", 0, 4)
	button:SetPoint("BOTTOMRIGHT", card.open, "TOPRIGHT", 0, 4)
	return button
end

local function buildDetail(pe, panel)
	local card = pe:CreateInset(panel)
	card:SetWidth(DETAIL_WIDTH)
	card.empty = pe:CreateEmptyState(card)
	card.empty:SetAllPoints()
	card.body = CreateFrame("Frame", nil, card)
	card.body:SetPoint("TOPLEFT", PAD, -PAD)
	card.body:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	card.header = pe:CreateDetailHeader(card.body, nil, function() pe:ShowItemDetailsWindow(card.header.itemID) end)
	card.header:SetPoint("TOPLEFT")
	card.header:SetPoint("TOPRIGHT")
	card.facts = pe:CreateKeyValueList(card.body)
	card.facts:SetPoint("TOPLEFT", card.header, "BOTTOMLEFT", 0, -10)
	card.facts:SetPoint("TOPRIGHT", card.header, "BOTTOMRIGHT", 0, -10)
	card.facts:SetHeight(10 * 16)
	card.riskHeading = pe:CreateHeading(card.body, L["What could go wrong"])
	card.riskHeading:SetPoint("TOPLEFT", card.facts, "BOTTOMLEFT", 0, -10)
	card.riskHeading:SetPoint("TOPRIGHT", card.facts, "BOTTOMRIGHT", 0, -10)
	card.risk = pe:CreateParagraph(card.body)
	card.risk:SetPoint("TOPLEFT", card.riskHeading, "BOTTOMLEFT", 0, -6)
	card.risk:SetPoint("TOPRIGHT", card.riskHeading, "BOTTOMRIGHT", 0, -6)
	card.open = pe:CreateButton(card.body, L["Open in auction house"], function()
		if panel.selected then
			pe:OpenItemInAuctionHouse(panel.selected.itemID)
		end
	end)
	card.open:SetPoint("BOTTOMLEFT")
	card.open:SetPoint("BOTTOMRIGHT")
	card.addToCart = createAddToCartButton(pe, panel, card)
	card.rowAction = createRowActionButton(pe, panel, card)
	card.openHint = pe:CreateText(card.body, "GameFontHighlightSmall", "textMuted")
	card.openHint:SetPoint("BOTTOMLEFT", card.addToCart, "TOPLEFT", 0, 6)
	card.openHint:SetPoint("BOTTOMRIGHT", card.addToCart, "TOPRIGHT", 0, 6)
	return card
end

local function showDetail(pe, panel, row)
	local card = panel.detail
	local view = currentView(pe)
	panel.selected = row
	card.empty:SetShown(row == nil)
	card.body:SetShown(row ~= nil)
	if not row then
		card.empty:SetMessage(pe:GetOpportunityHelp(view))
		return
	end
	card.header:SetItem(row.itemID, pe:GetItemDisplayName(row.itemID), view.subtitle(pe, row))
	card.facts:SetRows(view.detailRows(pe, row))
	card.riskHeading:SetText(view.riskHeading or L["What could go wrong"])
	card.risk:SetText(view.riskText(pe, row))
	local ahOpen = pe.IsAuctionHouseFrameOpen and pe:IsAuctionHouseFrameOpen()
	card.open:SetEnabled(ahOpen == true)
	-- Only lists of things to buy fill the cart; "Sell now" rows are items the player owns.
	card.addToCart:SetShown(row.buyQty ~= nil or row.cost ~= nil)
	local action = view.rowAction
	card.rowAction:SetShown(action ~= nil and action.isShown(row))
	card.rowAction:SetText(action and action.label or "")
	card.openHint:SetText(ahOpen and "" or L["Open the auction house to go to this item."])
end

local function buildTable(pe, panel)
	return pe:CreateReusableTable(panel, {
		footer = true,
		rowHeight = TALL_ROW,
		autoFitToScroll = true,
		sortKey = "profit",
		sortAsc = false,
		isRowSelected = function(row)
			return panel.selected ~= nil and row ~= nil and row.itemID == panel.selected.itemID
		end,
		onRowEnter = function(rowFrame, row)
			pe:ShowItemRowTooltip(rowFrame, row and row.itemID, currentView(pe).tooltipPairs(pe, row),
				L["Click for the sums · Right-click to open in the auction house · Shift-click to link"])
		end,
		onRowLeave = function()
			GameTooltip:Hide()
		end,
		onRowClick = function(_, row, button, tableWidget)
			if not row or pe:HandleItemRowModifiedClick(row.itemID) then
				return
			end
			-- The side pane records the selection that the table's highlight reads, so it goes first.
			showDetail(pe, panel, row)
			tableWidget:SetSelectedRow(row)
			if button == "RightButton" and pe:IsAuctionHouseFrameOpen() then
				pe:OpenItemInAuctionHouse(row.itemID)
			end
		end,
	})
end

-- One button per list, left to right, above the stats.
local function buildViewButtons(pe, panel)
	panel.viewRow = CreateFrame("Frame", nil, panel)
	panel.viewRow:SetPoint("TOPLEFT")
	panel.viewRow:SetPoint("TOPRIGHT")
	panel.viewRow:SetHeight(26)
	panel.viewButtons = {}
	local previous
	for _, view in ipairs(pe.OpportunityViews) do
		local button = pe:CreateButton(panel.viewRow, view.label, function()
			pe:SetSetting("opportunities.view", view.id)
			panel.selected = nil
			OpportunitiesTab:Refresh()
		end)
		button.view = view
		if previous then
			button:SetPoint("LEFT", previous, "RIGHT", -1, 0)
		else
			button:SetPoint("LEFT")
		end
		previous = button
		panel.viewButtons[#panel.viewButtons + 1] = button
	end
end

-- The spending limit in whole gold; empty or 0 means all the gold the character has. When it was
-- set (epoch seconds) is saved beside it, for the website to show.
local function createLimitBox(pe, parent)
	local box = pe:CreateSearchBox(parent, L["All my gold"], function(text)
		local limitGold = tonumber(text)
		limitGold = limitGold and limitGold > 0 and limitGold or nil
		if limitGold ~= tonumber(pe:GetSetting("opportunities.budgetGold", nil)) then
			pe:SetSetting("opportunities.budgetGold", limitGold)
			pe:SetSetting("opportunities.budgetUpdatedAt", time())
		end
		OpportunitiesTab:Refresh()
	end, 0.4)
	box:SetNumeric(true)
	box:SetMaxLetters(6)
	box:SetWidth(84)
	box:SetJustifyH("RIGHT")
	local limitGold = tonumber(pe:GetSetting("opportunities.budgetGold", nil))
	box:SetText(limitGold and tostring(limitGold) or "")
	return box
end

-- The fewest sales a day a flip's item must have: the same setting as in Settings, Opportunities.
local function createSellsDropdown(pe, parent)
	local choices = {}
	for _, perDay in ipairs(pe.FlipLogic.MIN_SELLS_PER_DAY_CHOICES) do
		choices[#choices + 1] = { value = perDay, label = string.format(L["Sells %s+ a day"], perDay) }
	end
	return pe:CreateSettingDropdown(parent, {
		setting = "opportunities.minSellsPerDay", default = pe.FlipLogic.DEFAULT_MIN_SELLS_PER_DAY, width = 124, choices = choices,
		onChanged = function() OpportunitiesTab:Refresh() end,
		tooltip = L["Leaves out items that sell less often than this. Few sales a day means a flip may sit unsold."],
	})
end

-- Shows the controls the list uses (`usesBudget`, `usesLimit`, `usesSellsFilter`) and closes the room
-- of a hidden spending limit.
local function showBudgetControls(controls, view)
	controls:SetShown(view.usesBudget == true)
	controls.limit:SetShown(view.usesLimit == true)
	controls.limitLabel:SetShown(view.usesLimit == true)
	controls.sells:SetShown(view.usesSellsFilter == true)
	controls.fit:ClearAllPoints()
	if view.usesLimit then
		controls.fit:SetPoint("RIGHT", controls.limitLabel, "LEFT", -16, 0)
	else
		controls.fit:SetPoint("RIGHT")
	end
end

-- The sales filter, "Fit my gold" and the spending limit, at the right end of the list buttons' row.
local function buildBudgetControls(pe, panel)
	local controls = CreateFrame("Frame", nil, panel.viewRow)
	controls:SetPoint("RIGHT")
	controls:SetSize(1, 26)
	controls.limit = createLimitBox(pe, controls)
	-- A skinned edit box draws its surface 6px outside itself on each side.
	controls.limit:SetPoint("RIGHT", -6, 0)
	controls.limitLabel = pe:CreateText(controls, "GameFontHighlightSmall", "textMuted")
	controls.limitLabel:SetPoint("RIGHT", controls.limit, "LEFT", -12, 0)
	controls.limitLabel:SetText(L["Spend at most, gold"])
	controls.fit = pe:CreateCheckbox(controls, L["Fit my gold"], function(checked)
		pe:SetSetting("opportunities.fitBudget", checked)
		OpportunitiesTab:Refresh()
	end)
	controls.fit.check:SetChecked(pe:GetSetting("opportunities.fitBudget", true) == true)
	controls.sells = createSellsDropdown(pe, controls)
	controls.sells:SetPoint("RIGHT", controls.fit, "LEFT", -16, 0)
	panel.budgetControls = controls
end

local function buildPanel(pe, container)
	local panel = CreateFrame("Frame", nil, container)
	panel:SetAllPoints()
	buildViewButtons(pe, panel)
	buildBudgetControls(pe, panel)
	panel.statsRow = CreateFrame("Frame", nil, panel)
	panel.statsRow:SetPoint("TOPLEFT", panel.viewRow, "BOTTOMLEFT", 0, -GAP)
	panel.statsRow:SetPoint("TOPRIGHT", panel.viewRow, "BOTTOMRIGHT", 0, -GAP)
	panel.statsRow:SetHeight(58)
	panel.stats = {}
	for index = 1, 4 do
		panel.stats[index] = pe:CreateStat(panel.statsRow)
	end
	panel.detail = buildDetail(pe, panel)
	panel.detail:SetPoint("TOPRIGHT", panel.statsRow, "BOTTOMRIGHT", 0, -GAP)
	panel.detail:SetPoint("BOTTOMRIGHT")
	panel.table = buildTable(pe, panel)
	panel.table.frame:SetPoint("TOPLEFT", panel.statsRow, "BOTTOMLEFT", 0, -GAP)
	panel.table.frame:SetPoint("BOTTOMRIGHT", panel.detail, "BOTTOMLEFT", -GAP, 0)
	panel:SetScript("OnSizeChanged", function(self)
		pe:LayoutEvenRow(self.statsRow, self.stats, 0, GAP)
	end)
	showDetail(pe, panel, nil)
	return panel
end

-- Button labels carry each list's row count once the lists are built (`ready`).
local function refreshViewButtons(pe, panel, active, ready)
	for _, button in ipairs(panel.viewButtons) do
		local rows = ready and button.view.getRows(pe)
		-- The count changes the label's length, so the button is resized to it.
		pe:SetButtonLabel(button, rows and string.format("%s (%d)", button.view.label, #rows) or button.view.label)
		pe:StyleShellButton(button, button.view == active)
	end
end

-- Keep the selected row when it is still listed; otherwise show the empty side pane.
local function reselect(pe, panel, rows)
	local keep
	for _, row in ipairs(rows) do
		if panel.selected and row.itemID == panel.selected.itemID then
			keep = row
		end
	end
	showDetail(pe, panel, keep)
end

function OpportunitiesTab:Create(container, uiState)
	uiState.opportunitiesPanel = uiState.opportunitiesPanel or buildPanel(Tradewright, container)
	uiState.opportunitiesPanel:Show()
	return uiState.opportunitiesPanel
end

function OpportunitiesTab:ApplyTheme() -- luacheck: ignore 212
end

--- The flip plan follows the gold at hand, so its list is redrawn when the gold changes.
function Tradewright:RefreshOpportunitiesForGold()
	local panel = self.ui and self.ui.opportunitiesPanel
	if panel and panel:IsVisible() and currentView(self).usesBudget then
		OpportunitiesTab:Refresh()
	end
end

-- Redraws the list once the market insights are built. One function for every refresh, so the
-- build keeps it once however often the tab refreshes meanwhile.
local function refreshWhenReady()
	local panel = Tradewright.ui and Tradewright.ui.opportunitiesPanel
	if panel and panel:IsVisible() then
		OpportunitiesTab:Refresh()
	end
end

-- The lists of one insights build (its `builtAt`) are built in the background, one after another,
-- before the tab draws them: the view buttons show every list's count, more work than one frame holds.
local listsBuiltFor, listsBuilding

-- True when every list of the current insights is built. Otherwise starts building them (once) and
-- redraws when they are; nil while there are no insights yet (their build redraws first).
local function listsReady(pe)
	local insights = pe:GetMarketInsights(refreshWhenReady)
	if not insights then
		return nil
	end
	if listsBuiltFor == insights.builtAt then
		return true
	end
	if not listsBuilding then
		listsBuilding = true
		pe:RunInBackground(function()
			for _, view in ipairs(pe.OpportunityViews) do
				view.getRows(pe)
				coroutine.yield()
			end
			-- The Flips view's tiles count it.
			pe:GetHistoryCoverage(insights)
		end, function()
			listsBuilding, listsBuiltFor = nil, insights.builtAt
			refreshWhenReady()
		end, "Opportunity lists")
	end
	return false
end

-- The view's columns, set again only for another view or changed settings (shown columns, sales
-- window): setting them measures and draws the whole table.
local function setColumns(pe, panel, view)
	local revision = pe:GetState().settingsRevision
	if panel.columnsView ~= view or panel.columnsRevision ~= revision then
		panel.table:SetColumns(view.columns(pe))
		panel.columnsView, panel.columnsRevision = view, revision
	end
end

-- New lists are being built for the view on screen: the last ones stay until they are.
local function keepsLastLists(panel, view, ready)
	return ready == false and panel.shownView == view and panel.showsRows
end

-- No rows yet (the insights or the lists are still being built): an empty table with the loading note.
local function showLoading(panel)
	panel.table:SetRows({})
	panel.table:SetFooterText(L["Reading the last scan…"], "")
	panel.table:Refresh()
end

function OpportunitiesTab:Refresh()
	local pe = Tradewright
	local panel = pe.ui and pe.ui.opportunitiesPanel
	if not panel then
		return
	end
	local view, ready = currentView(pe), listsReady(pe)
	if keepsLastLists(panel, view, ready) then
		return
	end
	local rows, insights, funnel
	if ready then
		rows, insights, funnel = view.getRows(pe, refreshWhenReady)
	end
	panel.showsRows = rows ~= nil
	if panel.shownView ~= view then
		-- SetColumns redraws at once: drop the previous list's rows so its columns never draw them.
		panel.table:SetRows({})
		panel.shownView = view
	end
	showBudgetControls(panel.budgetControls, view)
	-- The setting may have been changed in Settings since the dropdown was last drawn.
	panel.budgetControls.sells:RefreshText()
	setColumns(pe, panel, view)
	panel.table:SetEmptyText(view.emptyTitle, view.emptyHint)
	refreshViewButtons(pe, panel, view, ready)
	panel.table:SetLoading(not rows and pe.MarketInsightsLoadingNote or nil)
	if not rows then
		return showLoading(panel)
	end
	panel.table:SetEmptyText(pe:GetOpportunityEmptyText(view, funnel, insights))
	view.setStats(pe, panel.stats, rows, insights)
	pe:LayoutEvenRow(panel.statsRow, panel.stats, 0, GAP)
	panel.table:SetRows(rows)
	panel.table:SetFooterText(view.footer(pe, rows, insights))
	reselect(pe, panel, rows)
end
