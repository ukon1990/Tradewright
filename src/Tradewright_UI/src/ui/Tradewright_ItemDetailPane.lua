local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Item detail pane beside the inventory table: header, key facts, a history graph and the recipes
-- that make or use the item.

local DETAIL_WIDTH = 288
local PAD = 10
local MAX_RECIPE_ROWS = 6
-- Made by takes a line per reagent and one for the cost of each recipe: at most this many lines,
-- so Used in stays inside the pane.
local MAX_MADE_BY_LINES = 12
local METRICS = { { "market", "Price" }, { "crafting", L["Craft cost"] }, { "quantity", L["Owned"] } }

local ItemDetailPaneMixin = {}

--- `opts`: width, onClose (adds a close and a pop-out button), metricSettingKey (setting for the graph metric).
function Tradewright:CreateItemDetailPane(parent, opts)
	local pane = self:CreateInset(parent)
	for name, method in pairs(ItemDetailPaneMixin) do
		pane[name] = method
	end
	pane.pe, pane.opts = self, opts or {}
	pane:SetWidth(pane.opts.width or DETAIL_WIDTH)
	if pane.SetClipsChildren then
		pane:SetClipsChildren(true)
	end
	pane:CreateParts()
	return pane
end

function ItemDetailPaneMixin:CreateParts()
	local pe, opts = self.pe, self.opts
	self.header = pe:CreateDetailHeader(self, opts.onClose, opts.onClose and function() pe:ShowItemDetailsWindow(self.itemID) end)
	self.header:SetPoint("TOPLEFT", PAD, -PAD)
	self.header:SetPoint("TOPRIGHT", -PAD, -PAD)
	self.facts = pe:CreateKeyValueList(self)
	self.facts:SetPoint("TOPLEFT", self.header, "BOTTOMLEFT", 0, -10)
	self.facts:SetPoint("TOPRIGHT", self.header, "BOTTOMRIGHT", 0, -10)
	self.metricButtons = {}
	for index, metric in ipairs(METRICS) do
		local button = pe:CreateButton(self, metric[2], function()
			pe:SetSetting(opts.metricSettingKey, metric[1])
			self:ShowItem(self.itemID, self.context)
		end, { small = true })
		button.metric = metric[1]
		self.metricButtons[index] = button
	end
	self.graph = pe:CreateTimeSeriesGraph(self, { showTitle = false, plotHeight = 92, emptyText = L["No history in this range."] })
	self.madeHeading = pe:CreateHeading(self, L["Made by"])
	self.madeList = pe:CreateKeyValueList(self)
	self.usedHeading = pe:CreateHeading(self, L["Used in"])
	self.usedList = pe:CreateKeyValueList(self)
	self.usedEmpty = pe:CreateText(self, "GameFontHighlightSmall", "textMuted")
	self.madeEmpty = pe:CreateText(self, "GameFontHighlightSmall", "textMuted")
end

-- A heading below `anchor` with its list (or its empty text) below; returns what is shown.
function ItemDetailPaneMixin:PlaceSection(section, anchor, width)
	section.heading:ClearAllPoints()
	section.heading:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	section.heading:SetWidth(width)
	for _, part in ipairs({ section.list, section.empty }) do
		part:ClearAllPoints()
		part:SetPoint("TOPLEFT", section.heading, "BOTTOMLEFT", 0, -6)
		part:SetWidth(width)
	end
	return section.empty:IsShown() and section.empty or section.list
end

function ItemDetailPaneMixin:Layout()
	local inner = self:GetWidth() - PAD * 2
	local shown = {}
	for _, button in ipairs(self.metricButtons) do
		if button:IsShown() then
			shown[#shown + 1] = button
		end
	end
	local buttonWidth = math.floor((inner + #shown - 1) / #shown)
	for index, button in ipairs(shown) do
		button:ClearAllPoints()
		button:SetWidth(buttonWidth)
		button:SetPoint("TOPLEFT", self.facts, "BOTTOMLEFT", (index - 1) * (buttonWidth - 1), -10)
	end
	self.graph:ClearAllPoints()
	self.graph:SetPoint("TOPLEFT", self.metricButtons[1], "BOTTOMLEFT", 0, -6)
	self.graph:SetWidth(inner)
	local last = self:PlaceSection({ heading = self.madeHeading, list = self.madeList, empty = self.madeEmpty }, self.graph, inner)
	self:PlaceSection({ heading = self.usedHeading, list = self.usedList, empty = self.usedEmpty }, last, inner)
end

local function itemKindText(pe, itemID)
	local desc = pe:ResolveItemDescriptor(itemID) or {}
	if not desc.itemType then
		return string.format(L["Item %s"], tostring(itemID))
	end
	return desc.itemSubType and (desc.itemType .. " · " .. desc.itemSubType) or desc.itemType
end

local function ownedText(pe, totals)
	local owned = string.format(L["%s bags · %s bank"], pe:FormatNumberGrouped(totals.bags or 0), pe:FormatNumberGrouped(totals.bank or 0))
	if pe.IS_RETAIL and (totals.warband or 0) > 0 then
		owned = owned .. " · " .. pe:FormatNumberGrouped(totals.warband)
	end
	return owned
end

function ItemDetailPaneMixin:ShowFacts(itemID, detail)
	local pe = self.pe
	local economy, crafting = detail.economy or {}, detail.crafting or {}
	self.header:SetItem(itemID, pe:GetItemDisplayName(itemID), itemKindText(pe, itemID), detail.icon)
	self.facts:SetRows({
		{ L["Auction price"], pe:FormatCopperFull(economy.currentMarket) },
		{ L["Average auction price"], pe:FormatCopperFull(economy.avgObservedPrice) },
		{ L["Average craft cost"], pe:FormatCopperFull(crafting.avgCraftCost) },
		{ "Owned", ownedText(pe, economy.inventoryTotals or {}) },
		{ L["Price seen"], pe:FormatScanTimestamp(economy.currentMarketAt) },
	})
end

-- The made-by recipe the graph prices: the cheapest one whose reagents all have a price, else the first
-- with reagents (entries come the player's recipes first).
local function graphRecipe(producedBy)
	local chosen
	for _, entry in ipairs(producedBy) do
		if entry.perItemCost and (not (chosen and chosen.perItemCost) or entry.perItemCost < chosen.perItemCost) then
			chosen = entry
		end
		chosen = chosen or (#(entry.reagents or {}) > 0 and entry or nil)
	end
	return chosen
end

-- The recipe the graph prices and the current craft cost per item: the characters' own estimate when
-- one of them learned a recipe for the item, else that recipe's cost from its reagents.
function ItemDetailPaneMixin:CraftCost(itemID, producedBy)
	local canCraft = false
	for _, entry in ipairs(producedBy) do
		canCraft = canCraft or entry.learned ~= false
	end
	local recipe = graphRecipe(producedBy)
	local own = canCraft and self.pe:EstimateBestMatCostPerUnitAmongSelection(self.pe.db, itemID, self.context.selectedCharacters, nil)
	return recipe, own or (recipe and recipe.perItemCost) or nil
end

-- The graph for the chosen metric, with the craft cost overlaid when a recipe makes the item: the
-- characters' own craft cost history, else the made-by recipe's cost from its reagents' prices.
-- An item no recipe makes and nobody crafted has no craft cost: no tab for it. The saved choice
-- stays, so the next crafted item opens on its craft cost again. Returns the chart to show.
function ItemDetailPaneMixin:ShowMetricButtons(crafting)
	local pe = self.pe
	local crafted = #(crafting.producedBy or {}) > 0 or #(crafting.series or {}) > 0
	local metric = pe:GetSetting(self.opts.metricSettingKey, "market")
	if metric == "crafting" and not crafted then
		metric = "market"
	end
	for _, button in ipairs(self.metricButtons) do
		button:SetShown(button.metric ~= "crafting" or crafted)
		pe:StyleShellButton(button, button.metric == metric)
	end
	return metric
end

function ItemDetailPaneMixin:ShowGraph(itemID, detail)
	local pe, settingKey = self.pe, self.opts.metricSettingKey
	local metric = self:ShowMetricButtons(detail.crafting or {})
	local recipe, materialCost = self:CraftCost(itemID, (detail.crafting or {}).producedBy or {})
	pe:ApplyItemDetailTimeSeriesGraph(itemID, self.graph, {
		metricSettingKey = settingKey, metric = metric,
		rangeKey = detail.rangeKey or pe:GetInventoryMetricRange(),
		quantityCharacterFilter = self.context.selectedCharacters,
		secondaryCraftingOverlay = materialCost ~= nil or recipe ~= nil,
		currentCraftCostCopper = materialCost,
		craftReagents = recipe and recipe.reagents,
		craftOutputQuantity = recipe and recipe.outputQuantity,
		quantityOverlay = pe:GetSetting("inventory.detailsGraphShowQuantity", true) ~= false,
	})
end

-- "<character> · <profession>", or "Not learned · <profession>" for a catalogue recipe; a recipe
-- of no profession leaves the profession out.
local function crafterText(entry)
	local crafter = tostring(entry.characterLabel or L["Not learned"])
	return entry.professionName and (crafter .. " · " .. tostring(entry.professionName)) or crafter
end

-- A reagent's unit price as the crafts tab finds it (auction, ledger), else the market estimate.
-- A reagent's unit price and where it comes from, as the Crafts tab prices it (GetReagentUnitPrice).
local function reagentUnitPrice(pe, itemID)
	if pe.GetReagentUnitPrice then
		return pe:GetReagentUnitPrice(itemID)
	end
	return nil
end

-- Prices every made-by recipe from its reagents (MaterialLogic.RecipeCost): `costLines`, `perItemCost`,
-- and `sources`, where each reagent's price comes from by item ID.
local function priceRecipes(pe, producedBy)
	for _, entry in ipairs(producedBy) do
		local sources = {}
		local unitPrice = function(itemID)
			local price, source = reagentUnitPrice(pe, itemID)
			sources[itemID] = source
			return price
		end
		entry.costLines, entry.perItemCost = pe.MaterialLogic.RecipeCost(entry.reagents, unitPrice, entry.outputQuantity)
		entry.sources = sources
	end
end

-- " (vendor)" or " (craft)" after a reagent bought from a vendor or made yourself; "" for the auction house.
local SOURCE_SUFFIX = { Vendor = L[" (vendor)"], Craft = L[" (craft)"] }

-- "   6 × Rune Thread (vendor)", or "#14341" for an item the client has not loaded yet.
local function reagentLabel(pe, entry, line)
	local name = pe:GameItemName(line.itemId) or ("#" .. tostring(line.itemId))
	return string.format("   %d × %s%s", line.quantity, name, SOURCE_SUFFIX[(entry.sources or {})[line.itemId]] or "")
end

-- The recipe and who knows it, a line per reagent with its cost ("#<id>" for an item the client has
-- not loaded yet) and the craft cost per item; costs read "-" where an item has no price.
local function madeByRows(pe, entry)
	local rows = { { tostring(entry.recipeName), crafterText(entry), entry.learned == false and "textMuted" or nil } }
	for _, line in ipairs(entry.costLines or {}) do
		rows[#rows + 1] = { reagentLabel(pe, entry, line), pe:FormatCopperFull(line.cost) }
	end
	if #rows > 1 then
		local quantity = tonumber(entry.outputQuantity) or 1
		local label = quantity > 1 and string.format(L["Cost per item (makes %d)"], quantity) or L["Craft cost"]
		rows[#rows + 1] = { "   " .. label, pe:FormatCopperFull(entry.perItemCost) }
	end
	return rows
end

local function usedInRows(_, entry)
	return { {
		string.format("%s × %d", tostring(entry.recipeName), tonumber(entry.quantityRequired) or 0),
		entry.learned == false and crafterText(entry) or tostring(entry.characterLabel),
		entry.learned == false and "textMuted" or nil,
	} }
end

-- At most `maxRecipes` recipes and `maxLines` lines (a recipe that would pass it is left out with
-- the rest; the first always shows), entries the player's recipes first, then a line with how many
-- more there are (FilterLogic.CappedRows). Recipes no character has learned read muted.
local function recipeRows(pe, entries, toRows, maxRecipes, maxLines)
	local shown, more = pe.FilterLogic.CappedRows(#entries, maxRecipes)
	local rows = {}
	for index = 1, shown do
		local entryRows = toRows(pe, entries[index])
		if index > 1 and maxLines and #rows + #entryRows > maxLines then
			more = more + shown - index + 1
			break
		end
		for _, row in ipairs(entryRows) do
			rows[#rows + 1] = row
		end
	end
	if more > 0 then
		rows[#rows + 1] = { string.format(L["+ %d more recipes"], more), "" }
	end
	return rows
end

local function showRecipeRows(list, empty, rows, emptyText)
	list:SetRows(rows)
	list:SetShown(#rows > 0)
	empty:SetShown(#rows == 0)
	empty:SetText(emptyText)
end

function ItemDetailPaneMixin:ShowRecipes(crafting)
	local madeRows = recipeRows(self.pe, crafting.producedBy or {}, madeByRows, MAX_RECIPE_ROWS, MAX_MADE_BY_LINES)
	local usedRows = recipeRows(self.pe, crafting.usedBy or {}, usedInRows, MAX_RECIPE_ROWS)
	if crafting.hasCatalogue then
		showRecipeRows(self.madeList, self.madeEmpty, madeRows, L["No recipe makes this item."])
		showRecipeRows(self.usedList, self.usedEmpty, usedRows, L["No recipe uses this item."])
	else
		showRecipeRows(self.madeList, self.madeEmpty, madeRows, L["No scanned recipe makes this item."])
		showRecipeRows(self.usedList, self.usedEmpty, usedRows, L["No scanned recipe uses this item."])
	end
end

function ItemDetailPaneMixin:ShowItem(itemID, context)
	self.itemID, self.context = itemID, context or {}
	if not itemID then
		return
	end
	local detail = self.pe:BuildItemDetailSnapshot(itemID, self.context)
	priceRecipes(self.pe, (detail.crafting or {}).producedBy or {})
	self:ShowFacts(itemID, detail)
	self:ShowGraph(itemID, detail)
	self:ShowRecipes(detail.crafting or {})
	self:Layout()
end
