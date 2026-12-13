local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Tradewright block on the game's item tooltips: price and how fresh it is, how it compares
-- with the usual price, how much is listed, what you own and which character holds it where.
-- Shift adds craft profit, your rule, the vendor price, the recipes it is part of, how much of
-- what you posted sold and your average sale.
-- Which lines show is decided in TooltipLogic (pure, tested offline); this file gathers the data
-- and draws the lines. Rows in the addon's own windows skip the block (ShowItemRowTooltip), except
-- reagent rows, which show it in full (ShowItemTooltip).

local HEADER = Tradewright.DISPLAY_NAME
local STALE_FLOOR_SECONDS = 6 * 3600
local RECIPE_USE_TTL_SECONDS = 60
-- Names often arrive a few at a time: the tooltip is drawn again once, after the last of them.
local NAME_REDRAW_DELAY_SECONDS = 0.2
local TONE_COLOURS = { success = "success", danger = "danger", warning = "warning", info = "accent" }

local function positive(value)
	value = tonumber(value)
	return value and value > 0 and value or nil
end

-- The item's market price (GetItemMarketPrice, the one the Crafts and Market tabs show), with how
-- many are listed and how old it is from the same side.
local function fillPrice(pe, out, itemID)
	local price, source, seenAt, quantity = pe:GetItemMarketPrice(itemID)
	if not price then
		return
	end
	out.price, out.listed, out.priceFromServer = price, tonumber(quantity), source == "server"
	if seenAt then
		local freshness = pe.GetAuctionPriceFreshnessWindowSeconds and pe:GetAuctionPriceFreshnessWindowSeconds() or 0
		out.priceAge = pe:Now() - seenAt
		out.priceStale = out.priceAge > math.max(freshness, STALE_FLOOR_SECONDS)
	end
end

-- Craft cost and profit as the Crafts tab works them out: the cost of one from the crafts engine's
-- cheapest recipe on your characters (reagents by GetReagentUnitPrice), sold at the market price
-- after the auction house cut. Without a known recipe, the average craft cost of the last 30 days.
local function fillCraft(pe, out, itemID)
	out.craftCost = pe.GetCraftUnitCost and positive((pe:GetCraftUnitCost(itemID)))
	if not out.craftCost then
		local craft = pe.GetItemHistoryStats and pe:GetItemHistoryStats(itemID, "crafting", "30d") or {}
		out.craftCost = positive(craft.average) or positive(craft.latest)
	end
	local saleNet = pe:ApplyAhCutToSaleCopper(out.price or out.estimate)
	if out.craftCost and saleNet then
		out.profit = saleNet - out.craftCost
		out.margin = out.profit / out.craftCost * 100
	end
end

-- The logged-in character is counted live; the others come from their saved holdings. Only the
-- others carry a `key`, which is how TooltipLogic tells them from the logged-in character.
local function fillOwned(pe, out, itemID)
	local owners, total = {}, 0
	if pe.GetItemHoldings then
		owners, total = pe.TooltipLogic.Owners(pe:GetItemHoldings(), itemID, pe:GetCharacterKey())
	end
	if pe.GetItemCountByLocation then
		local bags, bank, warband, own = pe:GetItemCountByLocation(itemID)
		if positive(own) then
			table.insert(owners, 1, { name = UnitName("player") or "You", bags = bags, bank = bank, warband = warband })
			total = total + own
		end
	end
	out.owners, out.ownedAll = owners, total
	out.listedByYou = pe.GetOwnedActiveAuctionQuantityForItem and pe:GetOwnedActiveAuctionQuantityForItem(itemID) or 0
end

local function fillExtras(pe, out, itemID, summary)
	out.vendor = pe.GetItemVendorSellCopper and pe:GetItemVendorSellCopper(itemID) or nil
	local saleNet = pe:ApplyAhCutToSaleCopper(out.price or out.estimate)
	out.vendorBeatsAh = out.vendor ~= nil and saleNet ~= nil and out.vendor > saleNet
	out.protection = { mail = pe:GetItemProtectionKeep(itemID, "mail"), post = pe:GetItemProtectionKeep(itemID, "post") }
	out.supplies = pe.GetSupplyForItem and pe:GetSupplyForItem(itemID) or nil
	out.avgSale = tonumber(summary.avgSale)
end

-- The actions and the profession (skill line) each one takes: Enchanting, Jewelcrafting, Inscription.
local SALVAGE_ACTIONS = { { action = "disenchant", skillLineID = 333 }, { action = "prospect", skillLineID = 755 }, { action = "mill", skillLineID = 773 } }

--- Whether the logged-in character or any saved character has the profession. A saved character
--- counts once its profession has been scanned.
function Tradewright:SomeCharacterHasProfession(skillLineID)
	for _, profession in ipairs(self:GetPlayerProfessions()) do
		if profession.skillLineID == skillLineID then
			return true
		end
	end
	for _, character in pairs(self.db.characters or {}) do
		if character.professions and character.professions[tostring(skillLineID)] then
			return true
		end
	end
	return false
end

-- A prospect or mill destroys several items at once and is valued for that many; gear is
-- disenchanted one piece at a time.
local function salvageLine(action, worth)
	local perCast = action ~= "disenchant" and worth.inputsPerCast and math.floor(worth.inputsPerCast + 0.5) or 1
	return { action = action, value = worth.value * perCast, perCast = perCast, basis = worth.basis, casts = worth.casts }
end

-- What destroying the item is worth, for each action one of the player's characters can do and that
-- has a known yield for it: `{ { action, value, perCast, basis, casts } }`, or nil.
local function fillSalvage(pe, out, itemID)
	if not (pe.GetSalvageInput and pe.GetSalvageValue) then
		return
	end
	for _, salvage in ipairs(SALVAGE_ACTIONS) do
		local input = pe:SomeCharacterHasProfession(salvage.skillLineID) and pe:GetSalvageInput(salvage.action, itemID)
		local worth = input and pe:GetSalvageValue(salvage.action, input)
		if worth then
			out.salvage = out.salvage or {}
			out.salvage[#out.salvage + 1] = salvageLine(salvage.action, worth)
		end
	end
end

-- Items a tooltip showed as "#id" because the client had not loaded them yet (see watchItemNames).
local awaitingNames = {}

-- An item's name for a tooltip line. The lookup lives in the UI module: it asks the client for an
-- item it has not loaded and gives "#id" meanwhile, which is noted so the tooltip is drawn again.
local function itemName(pe, itemID)
	if not pe.GetItemDisplayName then
		return "#" .. itemID
	end
	local name = pe:GetItemDisplayName(itemID)
	if name == pe:ItemNamePlaceholder(itemID) then
		awaitingNames[itemID] = true
	end
	return name
end

-- The ore or herbs the item has come from when prospected or milled, the cheapest way to get one
-- first: `{ { action, name, perCast, quantity, costEach } }`. `quantity` is what one cast gives on
-- average; `costEach` what one of the item then costs at the input's AH price, nil without a price.
local function fillSalvageSources(pe, out, itemID)
	local sources = pe.GetSalvageSources and pe:GetSalvageSources(itemID) or {}
	if #sources == 0 then
		return
	end
	out.salvageSources = {}
	for index, source in ipairs(sources) do
		local price = pe.GetMarketEstimateCopper and (pe:GetMarketEstimateCopper(source.inputItemID))
		local perCast = math.floor(source.inputsPerCast + 0.5)
		out.salvageSources[index] = {
			action = source.action, perCast = perCast, name = itemName(pe, source.inputItemID),
			quantity = source.perInput * perCast, costEach = price and price / source.perInput or nil,
		}
	end
	table.sort(out.salvageSources, function(a, b)
		if (a.costEach ~= nil) ~= (b.costEach ~= nil) then
			return a.costEach ~= nil
		end
		return (a.costEach or -a.quantity) < (b.costEach or -b.quantity)
	end)
end

-- Finding the recipes of an item walks every saved recipe, and the Shift detail prices each of them
-- (hundreds for a common reagent) and walks the sales ledger. The game redraws a tooltip several
-- times a second, so both answers are kept for a minute.
local recipeUseCache, detailCache, recipeUseAt = {}, {}, 0

-- What the recipes no character has learned are priced with: the crafted item at its market price,
-- each reagent as the Crafts tab prices it.
local UNLEARNED_PRICES = {
	sale = function(itemID) return (Tradewright:GetMarketEstimateCopper(itemID)) end,
	reagent = function(itemID) return (Tradewright:GetReagentUnitPrice(itemID)) end,
}
local function recipeUse(pe, itemID)
	if not pe.GetItemRecipeRelationships then
		return nil
	end
	local now = time()
	if now - recipeUseAt > RECIPE_USE_TTL_SECONDS then
		recipeUseCache, detailCache, recipeUseAt = {}, {}, now
	end
	if not recipeUseCache[itemID] then
		-- With the website's catalogue (the desktop app's data addon), also recipes no character knows.
		local relationships = pe.GetItemRecipesWithCatalogue and pe:GetItemRecipesWithCatalogue(itemID)
			or pe:GetItemRecipeRelationships(itemID)
		recipeUseCache[itemID] = pe.TooltipLogic.RecipeUse(relationships)
	end
	return recipeUseCache[itemID]
end

-- A reagent's unit price as the Crafts tab takes it (GetReagentUnitPrice).
local function reagentPrice(pe, itemID)
	return (pe:GetReagentUnitPrice(itemID))
end

-- The recipe that makes the item with each reagent's name and what that many cost at the AH, and
-- the most profitable recipes that use it, from the Crafts tab's last evaluation (none before it ran).
local function fillRecipeDetail(pe, out, use)
	local recipe = use.madeBy
	if recipe then
		local reagents = {}
		for index, reagent in ipairs(recipe.reagents or {}) do
			local price = reagentPrice(pe, reagent.itemId)
			reagents[index] = {
				quantity = reagent.quantity, itemID = reagent.itemId,
				cost = price and math.floor(price * reagent.quantity + 0.5) or nil,
			}
		end
		-- A copy: `use` is cached and keeps the item IDs. The names are added on every draw (nameReagents).
		out.madeBy = { recipeName = recipe.recipeName, professionName = recipe.professionName, outputQuantity = recipe.outputQuantity, reagents = reagents }
	end
	local state = pe:GetState()
	out.topRecipes = pe.TooltipLogic.TopRecipes(state.craftOpportunityRows or state.craftOpportunityRowsStale, use.usedRecipes,
		use.unlearnedUses, UNLEARNED_PRICES)
end

-- The reagent names, on every draw rather than kept with the recipe: a name the client was still
-- loading would otherwise stay "#id" for the minute.
local function nameReagents(pe, madeBy)
	for _, reagent in ipairs(madeBy and madeBy.reagents or {}) do
		reagent.name = itemName(pe, reagent.itemID)
	end
end

-- What only Shift shows: the recipes, their prices and the sale rate, kept a minute (see recipeUse).
local function fillDetail(pe, out, itemID)
	out.recipeUse = recipeUse(pe, itemID)
	local cached = detailCache[itemID]
	if not cached then
		cached = {}
		if out.recipeUse then
			fillRecipeDetail(pe, cached, out.recipeUse)
		end
		-- Optional dependency: the sale rate lives in AuctionData and walks the whole ledger.
		-- How the reagents of the recipe that makes the item moved in price lately.
		local recipe = out.recipeUse and out.recipeUse.madeBy
		cached.costTrend = recipe and pe.GetReagentCostTrend and pe:GetReagentCostTrend(recipe.reagents) or nil
		cached.saleRate = pe.GetAuctionPanelPersonalSaleRate and pe:GetAuctionPanelPersonalSaleRate(itemID) or nil
		detailCache[itemID] = cached
	end
	nameReagents(pe, cached.madeBy)
	out.madeBy, out.topRecipes, out.saleRate, out.costTrend = cached.madeBy, cached.topRecipes, cached.saleRate, cached.costTrend
end

-- Whether Ctrl-click opens the item's farming routes (Tradewright_FarmRoutes.lua, which may be
-- switched off). On gear Ctrl-click tries the item on instead.
local function hasRoutes(pe, itemID)
	return pe.OpenFarmRoutes ~= nil and pe.WasLooted ~= nil and not pe:IsGearItem(itemID) and pe:WasLooted(itemID)
end

--- What a gold maker needs about an item, from every source the addon has. All fields may be nil.
--- `detail` also looks up the recipes the item is part of.
function Tradewright:BuildItemGoldSummary(itemID, detail)
	itemID = tonumber(itemID)
	if not itemID then
		return nil
	end
	local summary = self.GetItemEconomySummary and self:GetItemEconomySummary(itemID, {}) or {}
	local out = {}
	fillPrice(self, out, itemID)
	if self.FillPriceBaseline then
		self:FillPriceBaseline(out, itemID)
	end
	fillCraft(self, out, itemID)
	fillOwned(self, out, itemID)
	fillExtras(self, out, itemID, summary)
	fillSalvage(self, out, itemID)
	fillSalvageSources(self, out, itemID)
	out.routeHint = hasRoutes(self, itemID)
	out.marketTrend = self.GetItemTrend and self:GetItemTrend(itemID) or nil
	if detail then
		fillDetail(self, out, itemID)
	end
	return out
end

local function hasBlock(tooltip)
	local name = tooltip.GetName and tooltip:GetName()
	if not name or name == "" then
		return false
	end
	for i = 1, tooltip:NumLines() or 0 do
		local left = _G[name .. "TextLeft" .. i]
		if left and left:GetText() == HEADER then
			return true
		end
	end
	return false
end

-- No block when it is switched off, already there, or the tooltip belongs to one of the addon's
-- own rows, which show their own lines instead.
local function blockSkipped(pe, tooltip)
	if pe:GetSetting("auction.tooltipEnabled", true) == false then
		return true
	end
	if tooltip == GameTooltip and pe._rowTooltipOwner and tooltip:GetOwner() == pe._rowTooltipOwner then
		return true
	end
	return hasBlock(tooltip)
end

-- The tooltip groups the player switched off in the settings (`tooltip.<group key>`).
local function hiddenGroups(pe)
	local hidden = {}
	for _, key in ipairs(pe.TooltipLogic.GROUP_KEYS) do
		hidden[key] = pe:GetSetting("tooltip." .. key, true) == false
	end
	return hidden
end

local addBlock -- defined below AppendPricingToItemTooltip

local function toneColour(theme, tone, plain)
	local c = tone and theme[TONE_COLOURS[tone]] or plain
	return c.r, c.g, c.b
end

function Tradewright:AppendPricingToItemTooltip(tooltip, itemID)
	itemID = tonumber(itemID)
	if not tooltip or not itemID or itemID <= 0 or blockSkipped(self, tooltip) then
		return false
	end
	-- The chat link popup stays open and is not redrawn when Shift changes, so it always has it all.
	local detail = tooltip == ItemRefTooltip or (IsShiftKeyDown and IsShiftKeyDown()) or false
	local block = self.TooltipLogic.BuildLines(self:BuildItemGoldSummary(itemID, detail), {
		detail = detail, hidden = hiddenGroups(self),
		money = function(copper) return self:FormatCopperFull(copper) end,
		moneyShort = function(copper) return self:FormatCopperShort(copper) end,
		number = function(value) return self:FormatNumberGrouped(value) end,
	})
	if not block then
		return false
	end
	addBlock(self:GetTooltipTheme(), tooltip, block)
	return true
end

-- Draws a block from TooltipLogic.BuildLines on `tooltip`.
function addBlock(theme, tooltip, block)
	local gold, muted = theme.gold, theme.textMuted
	tooltip:AddLine(" ")
	tooltip:AddDoubleLine(HEADER, block.header.right or "", gold.r, gold.g, gold.b, toneColour(theme, block.header.tone, muted))
	for _, line in ipairs(block.lines) do
		if line.tone == "heading" then
			tooltip:AddLine(line.label, gold.r, gold.g, gold.b)
		else
			tooltip:AddDoubleLine(line.label, line.value, muted.r, muted.g, muted.b, toneColour(theme, line.tone, theme.textPrimary))
		end
	end
	if block.hint then
		tooltip:AddLine(block.hint, muted.r, muted.g, muted.b)
	end
end

local function itemIDFromLink(link)
	local getItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	return link and getItemInfoInstant and (getItemInfoInstant(link)) or nil
end

local function itemIDFromData(data)
	if type(data) ~= "table" then
		return nil
	end
	return positive(data.id or data.itemID) or itemIDFromLink(data.hyperlink)
end

--- The item a tooltip shows, from its tooltip data (TooltipDataProcessor) or else the tooltip
--- itself. A chat link's data can lack the ID and carry only the link.
function Tradewright:GetTooltipItemID(tooltip, data)
	local itemID = itemIDFromData(data)
	if not itemID and tooltip.GetItem then
		local _, itemLink = tooltip:GetItem()
		itemID = itemIDFromLink(itemLink)
	end
	return itemID
end

-- The very last line: what the tooltip's owner can do with the item (`tooltipHint`, a bag slot's
-- Ctrl and Alt clicks), shown also when the Tradewright block is not.
local function addOwnerHint(pe, tooltip)
	local owner = tooltip.GetOwner and tooltip:GetOwner()
	local hint = type(owner) == "table" and owner.tooltipHint
	if hint then
		local muted = pe:GetTooltipTheme().textMuted
		tooltip:AddLine(hint, muted.r, muted.g, muted.b, true)
	end
end

function Tradewright:AppendPricingToTooltipFromData(tooltip, data)
	if tooltip then
		self:AppendPricingToItemTooltip(tooltip, self:GetTooltipItemID(tooltip, data))
		addOwnerHint(self, tooltip)
	end
end

-- The general block, which carries the sale rate, is left out on rows, so rows add it themselves.
local function withSaleRate(pe, pairs, itemID)
	local rate = itemID and pe.GetAuctionPanelPersonalSaleRate and pe:GetAuctionPanelPersonalSaleRate(itemID)
	if not rate then
		return pairs
	end
	local out = {}
	for i, pair in ipairs(pairs or {}) do
		out[i] = pair
	end
	out[#out + 1] = { L["You sold"], pe.TooltipLogic.SaleRateText(rate) }
	return out
end

-- Starts the game's item tooltip at the row's right edge. A row tooltip (`isRow`) is remembered,
-- so the general block is left out of it (blockSkipped); every one is, so it is not drawn again
-- without its row's lines (redrawItemTooltips).
local function startItemTooltip(pe, owner, itemID, isRow)
	pe._rowTooltipOwner = isRow and owner or nil
	pe._ownTooltipOwner = owner
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if itemID and GameTooltip.SetItemByID then
		GameTooltip:SetItemByID(itemID)
	end
end

-- The row's label/value pairs, under the addon name unless the block already put it there, then
-- the muted hint.
local function finishItemTooltip(pe, pairs, hint)
	local theme = pe:GetTooltipTheme()
	local gold, muted, plain = theme.gold, theme.textMuted, theme.textPrimary
	if pairs and #pairs > 0 then
		if not hasBlock(GameTooltip) then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(HEADER, gold.r, gold.g, gold.b)
		end
		for _, pair in ipairs(pairs) do
			GameTooltip:AddDoubleLine(pair[1], pair[2] or "-", muted.r, muted.g, muted.b, plain.r, plain.g, plain.b)
		end
	end
	if hint then
		GameTooltip:AddLine(hint, muted.r, muted.g, muted.b, true)
	end
	GameTooltip:Show()
end

--- Item tooltip for a row in one of the addon's windows: anchored to the row's right edge, the
--- game's item tooltip, then the row's own label/value pairs under the addon name and a muted
--- hint. The general block is left out (blockSkipped), so no fact shows twice.
--- `pairs`: { { label, value }, ... }.
function Tradewright:ShowItemRowTooltip(owner, itemID, pairs, hint)
	if not owner then
		return
	end
	startItemTooltip(self, owner, itemID, true)
	finishItemTooltip(self, withSaleRate(self, pairs, itemID), hint)
end

--- Item tooltip for a reagent row: the same tooltip the item has everywhere else in the game, with
--- the whole Tradewright block (price, what you own and where), then the row's own pairs and hint.
--- Pairs should not repeat what the block says.
function Tradewright:ShowItemTooltip(owner, itemID, pairs, hint)
	if not owner then
		return
	end
	startItemTooltip(self, owner, itemID, false)
	finishItemTooltip(self, pairs, hint)
end

-- Calls the owner's OnEnter again. Never for a protected frame (action buttons): running its
-- secure code from here taints it and the game blocks the call.
local function reenterOwner(owner)
	if owner.IsProtected and owner:IsProtected() then
		return
	end
	local onEnter = owner.IsMouseOver and owner:IsMouseOver() and owner.GetScript and owner:GetScript("OnEnter")
	if onEnter then
		onEnter(owner, true)
	end
end

-- Shift pressed or released over an item: show the tooltip again so the detail lines come and go.
-- RefreshData rebuilds it without running the owner's code; older clients re-enter the owner.
local function refreshHoveredItem(pe)
	local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
	if not owner or owner == pe._rowTooltipOwner or not GameTooltip.GetItem or not select(2, GameTooltip:GetItem()) then
		return
	end
	if GameTooltip.RefreshData then
		GameTooltip:RefreshData()
	else
		reenterOwner(owner)
	end
end

local function watchShift(pe)
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("MODIFIER_STATE_CHANGED")
	frame:SetScript("OnEvent", function(_, _, key)
		if (key == "LSHIFT" or key == "RSHIFT") and pe:GetSetting("auction.tooltipEnabled", true) ~= false then
			refreshHoveredItem(pe)
		end
	end)
end

-- Draws the open item tooltips again: the chat link popup, and the hover tooltip unless one of
-- the addon's own rows drew it (redrawing it would drop the row's own lines).
local function redrawItemTooltips(pe)
	if ItemRefTooltip and ItemRefTooltip:IsShown() and ItemRefTooltip.RefreshData then
		ItemRefTooltip:RefreshData()
	end
	if GameTooltip:GetOwner() ~= pe._ownTooltipOwner then
		refreshHoveredItem(pe)
	end
end

-- An item name a tooltip showed as "#id" has arrived: draw the open tooltips again to show it.
local function watchItemNames(pe)
	local redrawPending = false
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	frame:SetScript("OnEvent", function(_, _, itemID)
		itemID = tonumber(itemID)
		if not (itemID and awaitingNames[itemID]) then
			return
		end
		awaitingNames[itemID] = nil
		if not redrawPending then
			redrawPending = true
			C_Timer.After(NAME_REDRAW_DELAY_SECONDS, function()
				redrawPending = false
				redrawItemTooltips(pe)
			end)
		end
	end)
end

local function hookTooltip(tooltip)
	if tooltip and tooltip.HookScript and not tooltip._tradewrightPricingHooked then
		tooltip:HookScript("OnTooltipSetItem", function(tip)
			Tradewright:AppendPricingToTooltipFromData(tip, nil)
		end)
		tooltip._tradewrightPricingHooked = true
	end
end

function Tradewright:InitItemTooltipPricingHooks()
	if self._itemTooltipPricingHooksInit then
		return
	end
	self._itemTooltipPricingHooksInit = true
	watchShift(self)
	watchItemNames(self)

	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			Tradewright:AppendPricingToTooltipFromData(tooltip, data)
		end)
		return
	end

	hookTooltip(GameTooltip)
	hookTooltip(ItemRefTooltip)
	hookTooltip(ShoppingTooltip1)
	hookTooltip(ShoppingTooltip2)
	hookTooltip(ItemRefShoppingTooltip1)
	hookTooltip(ItemRefShoppingTooltip2)
	hookTooltip(EmbeddedItemTooltip)
end
