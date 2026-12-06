local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Item detail data: recipe links, account totals, crafting and economy snapshots, and the analytics columns of inventory rows.

local isCharacterSelected = Tradewright.ItemHistory.isCharacterSelected

-- One row of a character's scanned recipe; `quantityRequired` only for "Used in".
local function recipeRow(base, quantityRequired)
	return {
		characterKey = base.characterKey,
		characterLabel = base.characterLabel,
		professionName = base.professionName,
		recipeID = base.recipeID,
		recipeName = base.recipeName,
		outputItemID = base.outputItemID,
		quantityRequired = quantityRequired,
	}
end

-- The reagent a slot is priced by: its highest quality, as EstimateRecipeMatCostCopper picks it.
local function pricedReagent(slot)
	local best, bestQuality = nil, -1
	for _, reagent in ipairs(slot.reagents or {}) do
		local quality = tonumber(reagent.quality) or 0
		if tonumber(reagent.itemID) and quality >= bestQuality then
			best, bestQuality = tonumber(reagent.itemID), quality
		end
	end
	return best
end

-- `{ itemId, quantity }` per slot of a scanned recipe that every craft takes (not optional).
local function scannedReagents(self, recipeData)
	local reagents = {}
	for _, slot in ipairs(self:RecipeDataSlots(recipeData) or {}) do
		local itemID, quantity = pricedReagent(slot), tonumber(slot.quantityRequired) or 0
		if itemID and quantity > 0 and slot.required ~= false and slot.optional ~= true then
			reagents[#reagents + 1] = { itemId = itemID, quantity = quantity }
		end
	end
	return reagents
end

-- Adds the rows one scanned recipe gives `itemID`: made by it, and used in it per slot that takes it.
local function addScannedRecipe(self, relationships, itemID, base, recipeData)
	if base.outputItemID == itemID then
		local row = recipeRow(base)
		row.reagents = scannedReagents(self, recipeData)
		row.outputQuantity = self.GetRecipeOutputQuantityForCost and self:GetRecipeOutputQuantityForCost(recipeData) or 1
		relationships.producedBy[#relationships.producedBy + 1] = row
	end
	for _, slot in ipairs(self:RecipeDataSlots(recipeData) or {}) do
		for _, reagent in ipairs(slot.reagents or {}) do
			if tonumber(reagent.itemID) == itemID then
				relationships.usedBy[#relationships.usedBy + 1] = recipeRow(base, tonumber(slot.quantityRequired) or 0)
				break
			end
		end
	end
end

local function characterLabelOf(characterKey, meta)
	if meta and meta.name and meta.realm then
		return tostring(meta.name) .. " - " .. tostring(meta.realm)
	end
	return characterKey
end

-- The fields every row of one scanned recipe shares.
local function scannedRecipeBase(self, recipeID, recipeData, professionName)
	local info = self:RecipeDataInfo(recipeData) or {}
	return {
		professionName = professionName or "?",
		recipeID = tonumber(recipeID) or recipeID,
		recipeName = info.name or (L["Recipe #"] .. tostring(recipeID)),
		outputItemID = tonumber(self:RecipeOutputsPrimaryItemId(recipeData.outputs or {})),
	}
end

local function addCharacterRecipes(self, relationships, itemID, characterKey, characterData)
	local characterLabel = characterLabelOf(characterKey, characterData.meta)
	for _, professionData in pairs(characterData.professions or {}) do
		for recipeID, recipeData in pairs(self:GetProfessionRecipes(professionData)) do
			local base = scannedRecipeBase(self, recipeID, recipeData, professionData.professionName)
			base.characterKey, base.characterLabel = characterKey, characterLabel
			addScannedRecipe(self, relationships, itemID, base, recipeData)
		end
	end
end

local function byProfessionThenRecipe(left, right)
	if left.professionName == right.professionName then
		return tostring(left.recipeName) < tostring(right.recipeName)
	end
	return tostring(left.professionName) < tostring(right.professionName)
end

--- The scanned recipes of the selected characters that make (`producedBy`) or use (`usedBy`) an
--- item, one row per character and recipe, sorted by profession and recipe. Tooltips read this.
function Tradewright:GetItemRecipeRelationships(itemID, selectedCharacters)
	self:InitDB()
	itemID = tonumber(itemID)
	local relationships = { producedBy = {}, usedBy = {} }
	if not itemID then
		return relationships
	end
	for characterKey, characterData in pairs(self.db.characters or {}) do
		if isCharacterSelected(selectedCharacters, characterKey) then
			addCharacterRecipes(self, relationships, itemID, characterKey, characterData)
		end
	end
	table.sort(relationships.producedBy, byProfessionThenRecipe)
	table.sort(relationships.usedBy, byProfessionThenRecipe)
	return relationships
end

-- Adds one character's snapshot entry for an item to the totals over the selected characters.
local function addSnapshotEntry(totals, characterKey, itemEntry)
	for _, field in ipairs({ "bags", "bank", "warband", "total", "unsellable" }) do
		totals[field] = totals[field] + (tonumber(itemEntry[field]) or 0)
	end
	-- Bags + bank only: the warband bank is shared, so it belongs to no one character.
	local own = (tonumber(itemEntry.bags) or 0) + (tonumber(itemEntry.bank) or 0)
	if own > 0 then
		totals.holders[#totals.holders + 1] = { key = characterKey, count = own }
	end
end

function Tradewright:BuildInventoryItemTotals(itemID, selectedCharacters)
	self:InitDB()
	local totals = {
		bags = 0,
		bank = 0,
		warband = 0,
		total = 0,
		unsellable = 0, -- soulbound or worn copies of an item that could otherwise be sold
		holders = {}, -- { { key = characterKey, count = n }, ... }, most first
	}
	for characterKey, characterData in pairs(self.db.characters or {}) do
		if isCharacterSelected(selectedCharacters, characterKey) then
			local itemEntry = characterData.inventorySnapshot
				and characterData.inventorySnapshot.items
				and characterData.inventorySnapshot.items[tostring(itemID)]
				or nil
			if itemEntry then
				addSnapshotEntry(totals, characterKey, itemEntry)
			end
		end
	end
	table.sort(totals.holders, function(a, b)
		if a.count ~= b.count then
			return a.count > b.count
		end
		return a.key < b.key
	end)
	return totals
end

-- The game's name of a profession (base skill line), or nil when it has none to give.
local function gameProfessionName(professionID)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID) then
		return nil
	end
	local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, professionID)
	local name = ok and type(info) == "table" and info.professionName or nil
	return name ~= "" and name or nil
end

-- Profession and recipe name of a catalogue recipe in the player's language where the game has them;
-- the catalogue's names are English. Profession 0 is a recipe of no profession: no name.
local function describeCatalogueRecipe(self, catalogue, recipe)
	local professionID = recipe.professionId ~= 0 and recipe.professionId or nil
	local professionName = professionID and (gameProfessionName(professionID) or catalogue.professions[professionID])
	local recipeName = recipe.outputItemId and self:GameItemName(recipe.outputItemId) or recipe.name
	return professionName, recipeName
end

-- Recipes of the scanned professions, plus the website's catalogue (the desktop app's data addon) for
-- recipes none of the characters has learned. Tooltips read GetItemRecipeRelationships only.
function Tradewright:GetItemRecipesWithCatalogue(itemID, selectedCharacters)
	local relationships = self:GetItemRecipeRelationships(itemID, selectedCharacters)
	local catalogue = self.GetServerRecipes and self:GetServerRecipes()
	if catalogue then
		self.ServerDataLogic.AddCatalogueRecipes(relationships, catalogue, itemID, function(recipe)
			return describeCatalogueRecipe(self, catalogue, recipe)
		end)
	end
	return relationships, catalogue ~= nil
end

function Tradewright:BuildItemCraftingSnapshot(itemID, selectedCharacters, rangeKey)
	local stats = self:GetItemHistoryStats(itemID, "crafting", rangeKey)
	local relationships, hasCatalogue = self:GetItemRecipesWithCatalogue(itemID, selectedCharacters)
	return {
		lastCraftCost = stats.latest,
		avgCraftCost = stats.average,
		count = stats.count,
		change = stats.change,
		producedBy = relationships.producedBy,
		usedBy = relationships.usedBy,
		hasCatalogue = hasCatalogue,
		series = self:GetItemHistorySeries(itemID, "crafting", rangeKey),
	}
end

function Tradewright:BuildItemEconomySnapshot(itemID, selectedCharacters, rangeKey)
	local marketStats = self:GetItemHistoryStats(itemID, "market", rangeKey)
	return {
		currentMarket = marketStats.latest,
		currentMarketAt = marketStats.latestAt,
		lastObservedPrice = marketStats.latest,
		avgObservedPrice = marketStats.average,
		count = marketStats.count,
		change = marketStats.change,
		series = self:GetItemHistorySeries(itemID, "market", rangeKey),
		inventoryTotals = self:BuildInventoryItemTotals(itemID, selectedCharacters),
	}
end

function Tradewright:BuildItemDetailSnapshot(itemID, context)
	context = context or {}
	local selectedCharacters = context.selectedCharacters
	local rangeKey = context.rangeKey or self:GetInventoryMetricRange()
	local desc = self:ResolveItemDescriptor(itemID) or {}
	local economy = self:BuildItemEconomySnapshot(itemID, selectedCharacters, rangeKey)
	local crafting = self:BuildItemCraftingSnapshot(itemID, selectedCharacters, rangeKey)
	local rid = tonumber(itemID)
	return {
		itemID = rid,
		name = desc.name or self:GetItemDisplayName(itemID),
		icon = desc.icon,
		rankIndex = self:GetItemDisplayProfessionQualityRank(itemID, selectedCharacters, context.rankIndex),
		itemType = desc.itemType,
		itemSubType = desc.itemSubType,
		classID = desc.classID,
		subclassID = desc.subclassID,
		economy = economy,
		crafting = crafting,
		rangeKey = rangeKey,
	}
end

-- Copies the current, observed and craft-cost prices onto an inventory row.
local function applyPriceStats(row, marketStats, craftStats)
	row.currentAhCopper = row.marketCopper
	row.currentAhAt = marketStats.latestAt
	row.currentAhSource = row.marketSource
	row.lastObservedPrice = marketStats.latest
	row.avgObservedPrice = marketStats.average
	row.lastCraftCost = craftStats.latest or row.matCopperPerUnit
	row.avgCraftCost = craftStats.average or row.matCopperPerUnit
	row.historyPoints = marketStats.count
	row.craftingPoints = craftStats.count
end

-- Profit per unit and for the copies that can be sold, from the current AH price and the average craft cost.
local function applyProfit(row)
	local perUnit = row.currentAhCopper and row.avgCraftCost and (row.currentAhCopper - row.avgCraftCost) or nil
	row.profitCopperPerUnit = perUnit
	row.profitCopperStack = perUnit and row.sellable and (perUnit * row.sellable) or nil
end

--- Adds economy, price history and profit fields to an inventory row.
--- `opts`: characterData, roleMap, selectedCharacters, rangeKey, rankIndex, historyStatsMemo, perCharacterRoleMaps.
function Tradewright:EnrichInventoryRowAnalytics(row, opts)
	if row.aggregatedInventory then
		self:ApplyEconomyToAggregatedInventoryRow(row, opts.selectedCharacters, opts.roleMap, opts.perCharacterRoleMaps)
	else
		self:ApplyEconomyToInventoryRow(row, opts.characterData, opts.roleMap)
	end
	local rangeKey = opts.rangeKey or self:GetInventoryMetricRange()
	if row.matCopperPerUnit then
		self:RecordItemHistoryObservation(row.itemID, "crafting", row.matCopperPerUnit, "Crafting", time())
	end

	local memo = opts.historyStatsMemo
	local marketStats = self:GetItemHistoryStatsMemo(row.itemID, "market", rangeKey, memo)
	local craftStats = self:GetItemHistoryStatsMemo(row.itemID, "crafting", rangeKey, memo)
	applyPriceStats(row, marketStats, craftStats)
	applyProfit(row)
	row.selectedCharacters = opts.selectedCharacters
	row.rankIndex = self:GetItemDisplayProfessionQualityRank(row.itemID, opts.selectedCharacters, opts.rankIndex)
end

function Tradewright:OpenItemDetails(itemID, context)
	local ui = self.ui or {}
	ui.invSelectedItemID = tonumber(itemID)
	ui.invDetailsContext = context or ui.invDetailsContext or {}
	local tab = ui.activeMainTab
	if tab == "inventory" and ui.inventoryPanel then
		self:SetSetting("inventory.detailsOpen", true)
		self:LayoutInventoryPanel(ui.inventoryPanel)
		self:RenderInventoryDetails(ui.invSelectedItemID)
	elseif tab == "crafts" and ui.craftsPanel then
		self:SetSetting("crafts.detailsOpen", true)
		local row = self:SelectCraftOpportunityByOutputItemID(ui.invSelectedItemID)
		ui.craftsItemDetailOnlyItemID = nil
		if row then
			ui.craftsSelectedRowKey = row.rowKey
			ui.craftsSelectedRowData = row
			self:SetSetting("crafts.selectedRowKey", row.rowKey)
		else
			ui.craftsSelectedRowKey = nil
			ui.craftsSelectedRowData = nil
			self:SetSetting("crafts.selectedRowKey", nil)
			if ui.invSelectedItemID then
				ui.craftsItemDetailOnlyItemID = ui.invSelectedItemID
			end
		end
		self:RenderCraftsDetails(row)
		self:LayoutCraftsPanel(ui.craftsPanel)
	end
end
