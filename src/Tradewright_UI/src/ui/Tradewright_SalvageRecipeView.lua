local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })

-- The Recipe view of the profession panel for a salvage recipe (Prospecting, Milling). In place of
-- the facts and the one-row reagent table it shows the items the recipe takes, most profitable
-- first, and what one cast of the picked item gives. A click picks an item: the tiles, the queue and
-- (when the bags hold enough) the game's Reagents slot then use it. Rows come from
-- SalvageRecipeLogic; every figure is for one cast.

local GAP = 10
local RESULT_ROWS_SHOWN = 3

-- Shown text per action, as the game names each action differently.
local ACTION_TEXT = {
	mill = {
		inputsHeading = L["Herbs this recipe takes"],
		worthTile = L["One mill gives"], costTile = L["Herbs for one mill"], profitTile = L["Profit a mill"],
		subtitle = L["Showing %s · one mill takes %d"],
		resultsHeading = L["One mill of %s gives"],
		counted = L["Counted · %d mills"],
		takes = L["One mill takes"],
		noYield = L["Mill it once and what it gave shows here."],
	},
	prospect = {
		inputsHeading = L["Ore this recipe takes"],
		worthTile = L["One prospect gives"], costTile = L["Ore for one prospect"], profitTile = L["Profit a prospect"],
		subtitle = L["Showing %s · one prospect takes %d"],
		resultsHeading = L["One prospect of %s gives"],
		counted = L["Counted · %d prospects"],
		takes = L["One prospect takes"],
		noYield = L["Prospect it once and what it gave shows here."],
	},
}

-- The open salvage recipe: `{ recipeID, action, text, perCast, plannedItemID, itemIDs }`, the last
-- three being how many items one cast destroys, the item the evaluation was priced with and every
-- item the recipe takes. nil for any other recipe, and on Forever, which has no salvage recipes.
local function openSalvageRecipe(pe, context)
	local evaluation = context.eval or {}
	local planned = evaluation.isSalvage and evaluation.reagentPlan and evaluation.reagentPlan[1]
	local action = planned and pe:GetSalvageRecipeAction(evaluation.recipeSpellID)
	if not (action and C_TradeSkillUI.GetSalvagableItemIDs) then
		return nil
	end
	return {
		recipeID = context.recipeID, action = action, text = ACTION_TEXT[action],
		perCast = math.max(1, tonumber(planned.quantityRequired) or 1), plannedItemID = planned.itemID,
		itemIDs = C_TradeSkillUI.GetSalvagableItemIDs(evaluation.recipeSpellID) or {},
	}
end

-- Ranks of a herb or ore are items of their own with the same name, told apart by the rank icon.
local function nameWithRank(pe, itemID)
	local getRank = C_TradeSkillUI.GetItemReagentQualityByItemInfo
	return pe:GetItemDisplayName(itemID) .. pe:GetRankMarkup(getRank and getRank(itemID))
end

local function inputRows(pe, recipe)
	return pe.SalvageRecipeLogic.InputRows({
		itemIDs = recipe.itemIDs, perCast = recipe.perCast,
		priceOf = function(itemID) return (pe:GetMarketEstimateCopper(itemID)) end,
		yieldOf = function(itemID) return pe:GetSalvageYield(recipe.action, { itemID = itemID }) end,
		valueOfItem = function(itemID) return pe:GetSalvagedItemValue(itemID) end,
		bagCountOf = function(itemID) return (pe:GetItemCountByLocation(itemID)) end,
		nameOf = function(itemID) return nameWithRank(pe, itemID) end,
	})
end

local function resultRows(pe, recipe, inputItemID)
	local yield = inputItemID and pe:GetSalvageYield(recipe.action, { itemID = inputItemID })
	if not yield then
		return {}
	end
	return pe.SalvageRecipeLogic.ResultRows(yield, recipe.perCast, function(itemID)
		return pe:GetSalvagedItemValue(itemID)
	end)
end

-- Where a row's yield comes from, as badge text and tone: counted casts, researched tables, or nothing known.
local function yieldSource(text, row)
	if row.basis == "researched" then
		return L["Researched"], nil
	elseif row.basis then
		return string.format(text.counted, row.casts), "success"
	end
	return nil, nil
end

-- The game's slot changed since the last look (the player picked in the game's own list): the pick follows it.
local function followGameSlot(pe, view, recipe)
	local slotItemID = pe:GetSalvageSlotItemID()
	if slotItemID and slotItemID ~= view.seenSlotItemID then
		pe:SetPickedSalvageInput(recipe.recipeID, slotItemID)
	end
	view.seenSlotItemID = slotItemID
end

-- The picked item. Nothing picked yet: the most profitable item, or the one the evaluation was
-- priced with while no profit is known. That choice is saved as the pick, so the queue uses the
-- item the view shows.
local function pickedItemID(pe, recipe, rows)
	local picked = pe:GetPickedSalvageInput(recipe.recipeID)
	if not picked then
		picked = rows[1] and rows[1].profit and rows[1].itemID or recipe.plannedItemID
		pe:SetPickedSalvageInput(recipe.recipeID, picked)
	end
	return picked
end

local function pickInput(pe, view, row)
	pe:SetPickedSalvageInput(view.recipe.recipeID, row.itemID)
	if row.canPlace then
		pe:FillSalvageSlot(row.itemID, row.perCast)
	end
	pe:RefreshProfessionCraftEconomyPanel(true)
end

local function inputHint(pe, row)
	if not row.canPlace then
		return L["Too few in your bags to use it. Click to see what it gives."]
	elseif pe:CanFillSalvageSlot() then
		return L["Click to put it in the Reagents slot."]
	end
	return L["Click to see what it gives. Pick it in the profession window to use it."]
end

local function footerHint(pe)
	return pe:CanFillSalvageSlot() and L["Click an item to put it in the Reagents slot"] or L["Click an item to see what it gives"]
end

local function showInputTooltip(pe, view, rowFrame, row)
	local text = view.recipe.text
	local facts = {
		{ text.takes, tostring(row.perCast) },
		{ L["Yield"], yieldSource(text, row) or L["Not known yet"] },
	}
	pe:ShowItemTooltip(rowFrame, row.itemID, facts, inputHint(pe, row))
end

-- Bag count: muted for none, orange for fewer than one cast takes.
local function bagCountText(pe, row)
	local count = pe:FormatNumberGrouped(row.inBags)
	if row.canPlace then
		return count
	end
	return pe:Colorize(count, row.inBags > 0 and "warning" or "textMuted")
end

local function profitText(pe, row)
	if not row.profit then
		return "-"
	end
	return row.profit < 0 and pe:Colorize(pe:FormatSignedMoney(row.profit), "danger") or pe:FormatSignedMoney(row.profit)
end

local function hideTooltip()
	GameTooltip:Hide()
end

-- The items the recipe takes. Rows keep the order SalvageRecipeLogic gives them, so no column sorts.
local function createInputsTable(pe, view)
	view.inputsHeading = pe:CreateHeading(view, "")
	view.inputsHeading:SetPoint("TOPLEFT")
	view.inputsHeading:SetPoint("TOPRIGHT")
	view.inputs = pe:CreateReusableTable(view, {
		autoFitToScroll = true, footer = true,
		emptyTitle = L["Nothing to show"], emptyHint = L["The game lists no items for this recipe."],
		isRowSelected = function(row) return row.itemID == view.pickedItemID end,
		onRowClick = function(_, row) pickInput(pe, view, row) end,
		onRowEnter = function(rowFrame, row) showInputTooltip(pe, view, rowFrame, row) end,
		onRowLeave = hideTooltip,
	})
	view.inputs.frame:SetPoint("TOPLEFT", view.inputsHeading, "BOTTOMLEFT", 0, -6)
	view.inputs.frame:SetPoint("BOTTOMRIGHT", view.resultsHeading, "TOPRIGHT", 0, GAP)
	view.inputs:SetColumns({
		pe:ItemColumn({ label = L["Item"], sortable = false, minWidth = 110,
			getName = function(row) return row.canPlace and row.name or pe:Colorize(row.name, "textMuted") end }),
		{ id = "inBags", label = L["Bags"], width = 44, justifyH = "RIGHT", tooltipTitle = L["Bags"],
			tooltipText = L["How many this character carries. Only those can go in the Reagents slot."],
			getText = function(row) return bagCountText(pe, row) end },
		pe:MoneyColumn({ id = "worth", label = L["Gives"], width = 66, sortable = false }),
		{ id = "profit", label = L["Profit"], width = 70, justifyH = "RIGHT", tooltipTitle = L["Profit"],
			tooltipText = L["What one cast gives, minus its items at the AH price."],
			getText = function(row) return profitText(pe, row) end },
	})
end

-- What one cast of the picked item gives, anchored to the bottom with room for a few rows.
local function createResultsTable(pe, view)
	local sizes = pe:GetTheme().size
	view.results = pe:CreateReusableTable(view, {
		autoFitToScroll = true,
		onRowEnter = function(rowFrame, row) pe:ShowItemTooltip(rowFrame, row.itemID) end,
		onRowLeave = hideTooltip,
	})
	view.results.frame:SetPoint("BOTTOMLEFT")
	view.results.frame:SetPoint("BOTTOMRIGHT")
	view.results.frame:SetHeight(sizes.tableHead + RESULT_ROWS_SHOWN * sizes.row + 2)
	view.resultsHeading = pe:CreateHeading(view, "")
	view.resultsHeading:SetPoint("BOTTOMLEFT", view.results.frame, "TOPLEFT", 0, 6)
	view.resultsHeading:SetPoint("BOTTOMRIGHT", view.results.frame, "TOPRIGHT", 0, 6)
	view.results:SetColumns({
		pe:ItemColumn({ label = L["Item"], sortable = false, minWidth = 110 }),
		pe:PercentColumn({ id = "chance", label = L["Chance"], width = 50, sortable = false }),
		pe:NumberColumn({ id = "each", label = L["Each"], width = 40, sortable = false,
			format = function(amount) return string.format("%.3g", amount) end }),
		pe:MoneyColumn({ id = "worth", label = L["Worth"], width = 66, sortable = false }),
	})
end

-- Beside Add to queue: how many of the picked item the typed number of casts uses.
local function renderQueueNote(pe, host, view)
	local row = view.pickedRow
	if not row then
		return view.queueNote:SetText("")
	end
	local needed = math.max(1, tonumber(host.qty:GetText()) or 1) * row.perCast
	local neededText, carriedText = pe:FormatNumberGrouped(needed), pe:FormatNumberGrouped(row.inBags)
	if needed > row.inBags then
		view.queueNote:SetText(pe:Colorize(string.format(L["Needs %s, your bags hold %s"], neededText, carriedText), "warning"))
	else
		view.queueNote:SetText(string.format(L["Uses %s of %s in your bags"], neededText, carriedText))
	end
end

local function createQueueNote(pe, panel, view)
	local host = panel.infoHost
	view.queueNote = pe:CreateText(host.actions, "GameFontHighlightSmall", "textMuted")
	view.queueNote:SetPoint("LEFT", panel.addButton, "RIGHT", 10, 0)
	view.queueNote:SetPoint("RIGHT", host.actions, "RIGHT", -4, 0)
	view.queueNote:SetJustifyH("LEFT")
	host.qty:HookScript("OnTextChanged", function()
		if view:IsShown() then
			renderQueueNote(pe, host, view)
		end
	end)
end

--- Builds the salvage part of the panel's Recipe view, hidden until a salvage recipe is open.
function Tradewright:CreateSalvageRecipeView(panel)
	local host = panel.infoHost
	local view = CreateFrame("Frame", nil, host.body)
	view:SetPoint("TOPLEFT", host.statsRow, "BOTTOMLEFT", 0, -GAP)
	view:SetPoint("BOTTOMRIGHT", host.actions, "TOPRIGHT", 0, GAP)
	view:Hide()
	host.salvage = view
	createResultsTable(self, view)
	createInputsTable(self, view)
	createQueueNote(self, panel, view)
end

local function moneyOrDash(pe, copper)
	return copper and pe:FormatCopperShort(copper) or "-"
end

-- Colour of a profit figure; none while the profit is not known.
local function profitTone(profit)
	if not profit then
		return nil
	end
	return profit < 0 and "danger" or "success"
end

-- Tiles, header line and badge for the picked item, in place of the recipe's own.
local function renderPickedSummary(pe, host, view)
	local text, row = view.recipe.text, view.pickedRow
	if not row then
		row = {}
		host.header.subtitle:SetText("")
	else
		host.header.subtitle:SetText(string.format(text.subtitle, row.name, row.perCast))
	end
	host.stats.saleAfterCut:SetValues(text.worthTile, moneyOrDash(pe, row.worth))
	host.stats.materials:SetValues(text.costTile, moneyOrDash(pe, row.cost))
	host.stats.profit:SetValues(text.profitTile, pe:FormatSignedMoney(row.profit), nil, profitTone(row.profit))
	pe:LayoutEvenRow(host.statsRow, host.stats, 0, 8)
	host.header.badge:SetBadge(yieldSource(text, row))
end

local function renderTables(pe, view, rows)
	local recipe, row = view.recipe, view.pickedRow
	view.inputsHeading:SetText(recipe.text.inputsHeading)
	view.inputs:SetRows(rows)
	view.inputs:Refresh()
	view.inputs:SetFooterText(footerHint(pe), string.format(L["%d items"], #rows))
	view.resultsHeading:SetText(row and string.format(recipe.text.resultsHeading, pe:GetItemDisplayName(row.itemID)) or "")
	view.results:SetEmptyText(L["Nothing counted yet"], recipe.text.noYield)
	view.results:SetRows(resultRows(pe, recipe, row and row.itemID))
	view.results:Refresh()
end

--- Shows the salvage part of the Recipe view when the open recipe (`context` from
--- EvaluateSelectedProfessionRecipe) is a salvage recipe, and the recipe's facts and reagent table
--- when it is not. Call after the Recipe view has been filled, as it replaces the tiles' values.
function Tradewright:RenderSalvageRecipeView(panel, context)
	local host = panel.infoHost
	local view = host.salvage
	local recipe = openSalvageRecipe(self, context)
	view.recipe = recipe
	view:SetShown(recipe ~= nil)
	view.queueNote:SetShown(recipe ~= nil)
	for _, recipePart in ipairs({ host.facts, host.materialsHeading, host.materials.frame }) do
		recipePart:SetShown(recipe == nil)
	end
	if not recipe then
		-- A pick lasts while its recipe stays open.
		return self:SetPickedSalvageInput(nil)
	end
	followGameSlot(self, view, recipe)
	local rows = inputRows(self, recipe)
	view.pickedRow = self.SalvageRecipeLogic.PickedRow(rows, pickedItemID(self, recipe, rows))
	view.pickedItemID = view.pickedRow and view.pickedRow.itemID
	renderPickedSummary(self, host, view)
	renderTables(self, view, rows)
	renderQueueNote(self, host, view)
end
