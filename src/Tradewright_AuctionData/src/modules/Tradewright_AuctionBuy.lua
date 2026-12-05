-- Finding an item in the open auction house for the player to buy: browse search, result pick and buy quantity.
local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
local shared = Tradewright.AuctionShared
local normalizeItemID = shared.normalizeItemID

-- The buy frame fills in over a few frames, so the quantity is set again at each of these delays.
local PREFILL_QUANTITY_DELAYS_SEC = { 0, 0.1, 0.25 }
local SEARCH_AGAIN_AFTER_BUY_SEC = 0.6 -- the result list shows what is left
local QUOTE_WAIT_SEC = 3 -- a later price quote belongs to another purchase
local QUOTE_VALID_SEC = 55 -- the game holds a commodity quote for about 60 seconds

function Tradewright:PauseAuctionScanForManualBuy(reason)
	local state = self:GetState()
	if state.auctionRefreshRunning == true and state.auctionRefreshPaused ~= true then
		state.auctionRefreshPaused = true
		self:DebugLog("AH", "scan paused for manual buy", {
			string.format(L["reason=%s mode=%s itemID=%s"], tostring(reason or "manual_buy"), tostring(state.auctionScanMode), tostring(state.auctionActiveItemID)),
		})
		if self.RefreshAuctionHousePanel then
			self:RefreshAuctionHousePanel()
		end
		return true
	end
	return false
end

function Tradewright:TryPrefillAuctionBuyQuantity(quantity)
	quantity = math.max(1, math.floor(tonumber(quantity) or 0))
	if quantity <= 0 then
		return false
	end
	local ah = _G.AuctionHouseFrame
	if not ah then
		return false
	end
	local candidates = {
		ah.CommoditiesBuyFrame and ah.CommoditiesBuyFrame.BuyDisplay and ah.CommoditiesBuyFrame.BuyDisplay.QuantityInput
			and ah.CommoditiesBuyFrame.BuyDisplay.QuantityInput.InputBox,
		ah.ItemBuyFrame and ah.ItemBuyFrame.QuantityInput and ah.ItemBuyFrame.QuantityInput.InputBox,
	}
	for _, input in ipairs(candidates) do
		if input and input.IsShown and input:IsShown() and input.SetText then
			input:SetText(tostring(quantity))
			if input.OnTextChanged then
				pcall(input.OnTextChanged, input, true)
			elseif input.GetScript and input:GetScript("OnTextChanged") then
				pcall(input:GetScript("OnTextChanged"), input, true)
			end
			if input.ClearFocus then
				input:ClearFocus()
			end
			return true
		end
	end
	return false
end

function Tradewright:OpenAuctionBrowseSearchForItem(itemID, itemName, quantity)
	itemID = normalizeItemID(itemID)
	if not itemID then
		return false
	end
	local ah = _G.AuctionHouseFrame
	if not ah or not ah.IsShown or not ah:IsShown() then
		return false
	end
	if ah.SetDisplayMode then
		local buyMode = Enum and Enum.AuctionHouseFrameDisplayMode and Enum.AuctionHouseFrameDisplayMode.Buy
			or _G.AuctionHouseFrameDisplayMode and _G.AuctionHouseFrameDisplayMode.Buy
		if buyMode then
			pcall(ah.SetDisplayMode, ah, buyMode)
		end
	end
	itemName = tostring(itemName or self:GetItemDisplayName(itemID) or "")
	if itemName == "" or itemName == "?" then
		return false
	end
	local state = self:GetState()
	state.auctionPendingBrowseSearch = {
		itemID = itemID,
		itemName = itemName,
		quantity = math.max(1, math.floor(tonumber(quantity) or 1)),
		startedAt = GetTime and GetTime() or 0,
	}
	if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
		local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
			searchString = itemName,
			sorts = {},
			filters = {},
			itemClassFilters = {},
		})
		return ok == true
	end
	if ah.SendBrowseQuery then
		local ok = pcall(ah.SendBrowseQuery, ah, itemName, 0, 0, { 4, 5, 6, 7, 8, 10, 9 })
		return ok == true
	end
	return false
end

local function prefillBuyQuantitySoon(quantity)
	for _, delay in ipairs(PREFILL_QUANTITY_DELAYS_SEC) do
		C_Timer.After(delay, function()
			Tradewright:TryPrefillAuctionBuyQuantity(quantity)
		end)
	end
end

function Tradewright:TrySelectPendingAuctionBrowseResult()
	local state = self:GetState()
	local pending = state and state.auctionPendingBrowseSearch or nil
	if not pending then
		return false
	end
	local ah = _G.AuctionHouseFrame
	if not ah or not ah.SelectBrowseResult or not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then
		return false
	end
	local results = C_AuctionHouse.GetBrowseResults() or {}
	local match = nil
	for _, result in ipairs(results) do
		local resultItemID = normalizeItemID(result and result.itemKey and result.itemKey.itemID)
		if tonumber(resultItemID) == tonumber(pending.itemID) then
			match = result
			break
		end
	end
	if not match then
		return false
	end
	local ok = pcall(ah.SelectBrowseResult, ah, match)
	if ok == true then
		state.auctionLastSellSelectionItemID = pending.itemID
		state.auctionCartSelectedItemID = pending.itemID
		local qty = tonumber(pending.quantity) or 1
		prefillBuyQuantitySoon(qty)
		state.auctionPendingBrowseSearch = nil
		return true
	end
	return false
end

-- Classic AuctionFrame: Browse tab, item name in the search box, run the browse search.
local function searchClassicAuctionFrame(itemName)
	local frame, nameBox = _G.AuctionFrame, _G.BrowseName
	if not (frame and frame:IsShown() and nameBox and type(AuctionFrameBrowse_Search) == "function") then
		return false
	end
	if _G.AuctionFrameTab1 and type(AuctionFrameTab_OnClick) == "function" then
		pcall(AuctionFrameTab_OnClick, _G.AuctionFrameTab1, 1)
	end
	nameBox:SetText(itemName)
	if type(CanSendAuctionQuery) == "function" and not CanSendAuctionQuery() then
		return false
	end
	return pcall(AuctionFrameBrowse_Search) == true
end

--- Show an item's buy page in the open auction house. Searches only; buying stays a player click.
function Tradewright:OpenItemInAuctionHouse(itemID)
	itemID = normalizeItemID(itemID)
	if not itemID or not self:IsAuctionHouseFrameOpen() then
		return false
	end
	local desc = self:ResolveItemDescriptor(itemID)
	local itemName = desc and desc.name
	if not itemName or itemName == "" then
		self:GetItemDisplayName(itemID) -- asks the client to load the item for the next click
		self:PrintMessage(L["Item info is still loading. Click again in a moment."])
		return false
	end
	self:PauseAuctionScanForManualBuy("dashboard_buy")
	local ok = self:OpenAuctionBrowseSearchForItem(itemID, itemName, 1) or searchClassicAuctionFrame(itemName)
	if not ok then
		self:PrintMessage(string.format(L["Could not search the auction house for %s right now. Try again in a moment."], itemName))
	end
	return ok
end

function Tradewright:SearchAuctionCartRow(row)
	row = type(row) == "table" and row or nil
	self:PauseAuctionScanForManualBuy("cart_search")
	local itemID = normalizeItemID(row and row.itemID or self:GetState().auctionCartSelectedItemID)
	if not itemID then
		return false
	end
	self:GetState().auctionCartSelectedItemID = itemID
	self:GetState().auctionLastSellSelectionItemID = itemID
	local itemName = row and (row.itemName or row.name) or self:GetItemDisplayName(itemID)
	local quantity = math.max(1, math.floor(tonumber(row and (row.quantityToBuy or row.quantity)) or 1))
	if self:OpenAuctionBrowseSearchForItem(itemID, itemName, quantity) then
		return true
	end
	return self:SendAuctionPanelSearchQuery(itemID, nil)
end

function Tradewright:SearchAuctionCartRows(rows)
	local ids = {}
	for _, row in ipairs(rows or {}) do
		local itemID = normalizeItemID(row and row.itemID)
		if itemID and (tonumber(row and row.quantityToBuy) or 0) > 0 then
			ids[#ids + 1] = itemID
		end
	end
	if #ids == 0 or not self:CanStartFullAuctionSideActions(true) then
		return false
	end
	self:QueueVisibleAuctionRefresh(ids)
	return true
end

-- ---------- Buying a commodity from the cart: two clicks ----------
-- The first click (Buy cheapest) starts the purchase; the game quotes its price
-- (COMMODITY_PRICE_UPDATED), which turns the button into "Confirm: …"; the second click, or the buy
-- key, confirms it. Every purchase call stays inside a click or key press.

-- Shown while a quote waits for the player's confirm: Escape hides it (UISpecialFrames), which cancels.
local escapeCatcher
if UISpecialFrames and UIParent then
	escapeCatcher = CreateFrame("Frame", "TradewrightCartConfirmEscape", UIParent)
	escapeCatcher:Hide()
	escapeCatcher:SetScript("OnHide", function() Tradewright:CancelAuctionCartBuy() end)
	tinsert(UISpecialFrames, "TradewrightCartConfirmEscape")
end

local function refreshPanel(pe)
	if pe.RefreshAuctionHousePanel then
		pe:RefreshAuctionHousePanel()
	end
end

-- Cancels the cart purchase that waits for its quote or confirm, saying `message` in chat when given.
local function cancelCartBuy(pe, message)
	local state = pe:GetState()
	state.auctionCartBuy, state.auctionCartConfirm = nil, nil
	pcall(C_AuctionHouse.CancelCommoditiesPurchase)
	if escapeCatcher then
		escapeCatcher:Hide()
	end
	if message then
		pe:PrintMessage(message)
	end
	refreshPanel(pe)
	return false
end

--- Escape or the auction house closing: cancels a cart purchase that waits for its quote or confirm.
function Tradewright:CancelAuctionCartBuy()
	local state = self:GetState()
	if state.auctionCartBuy or state.auctionCartConfirm then
		cancelCartBuy(self)
	end
end

-- The search results of a commodity the cart can buy now, or nil after saying in chat why not. An
-- item not searched yet is searched: the player clicks again once its prices show.
local function commoditySearch(pe, itemID)
	local searchAggregate = pe:GetLiveAuctionSearchAggregate(itemID, nil)
	if not searchAggregate then
		pe:SearchAuctionCartRow({ itemID = itemID })
		pe:PrintMessage(L["The search for that reagent has no results yet. Try again in a moment."])
	elseif searchAggregate.kind ~= "commodity" then
		pe:PrintMessage(L["Only stackable reagents can be bought from here. The search is open in the auction house."])
	elseif not (C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase and C_AuctionHouse.ConfirmCommoditiesPurchase) then
		pe:PrintMessage(L["Buying from the cart is not available here."])
	else
		return searchAggregate
	end
	return nil
end

-- The first click: starts buying `quantity` of a commodity the search shows. A row with cart lines
-- buys the craft queue's units first, then only the line units within the lines' max price and
-- budget (FitCartPurchase); `expectedTotal` is what the search says all of it costs.
local function startCommodityBuy(pe, itemID, quantity, row)
	local searchAggregate = commoditySearch(pe, itemID)
	if not searchAggregate then
		return false
	end
	local tiers, lineUnits, lineCost = searchAggregate.tiers or {}, 0, 0
	if (tonumber(row and row.cartLineUnits) or 0) > 0 and pe.FitCartPurchase then
		quantity, lineUnits, lineCost = pe:FitCartPurchase(itemID, quantity, tiers, row.cartLineUnits)
		if quantity <= 0 then
			return false
		end
	end
	if not pcall(C_AuctionHouse.StartCommoditiesPurchase, itemID, quantity) then
		pe:PrintMessage(L["Could not start the purchase. Try again."])
		return false
	end
	local _, otherCost = Tradewright.CartLogic.AffordableUnits(tiers, quantity - lineUnits)
	pe:GetState().auctionCartBuy = { itemID = itemID, quantity = quantity, lineUnits = lineUnits, lineCost = lineCost,
		expectedTotal = otherCost + lineCost, at = GetTime() }
	return true
end

-- The most a quote for `buy` may cost: the shown quote while the confirm waits, else what the
-- search said when the purchase holds cart line units (nothing to compare without them).
local function quoteLimit(buy, confirming)
	if confirming then
		return buy.totalPrice
	end
	return buy.lineUnits > 0 and buy.expectedTotal or math.huge
end

--- COMMODITY_PRICE_UPDATED: the game's price quote for the commodity purchase started last, kept as
--- what it costs. A quote for a cart purchase arms the confirm click, unless it came late or costs
--- more than the search said the cart lines' units would (prices rose): then it is cancelled. A new
--- quote while the confirm waits replaces the shown one, unless it costs more than that one.
function Tradewright:OnCommodityPriceUpdated(unitPrice, totalPrice)
	local state = self:GetState()
	state.commodityPriceQuote = tonumber(totalPrice)
	local confirm = state.auctionCartConfirm
	local buy = state.auctionCartBuy or confirm
	if not buy then
		return
	end
	state.auctionCartBuy = nil
	totalPrice = tonumber(totalPrice) or 0
	if buy ~= confirm and GetTime() - buy.at > QUOTE_WAIT_SEC then
		return cancelCartBuy(self, L["The price did not arrive in time. Press Buy again."])
	elseif totalPrice > quoteLimit(buy, buy == confirm) then
		return cancelCartBuy(self, string.format(L["%s costs more now than the search showed. The purchase was cancelled."],
			self:GetItemDisplayName(buy.itemID)))
	end
	buy.unitPrice, buy.totalPrice, buy.at = tonumber(unitPrice), totalPrice, GetTime()
	state.auctionCartConfirm = buy
	if escapeCatcher then
		escapeCatcher:Show()
	end
	refreshPanel(self)
end

--- COMMODITY_PRICE_UNAVAILABLE: the game has no price for the purchase the cart started.
function Tradewright:OnCommodityPriceUnavailable()
	if self:GetState().auctionCartBuy then
		cancelCartBuy(self, L["The price is not available right now (perhaps too few left). Press Buy again."])
	end
end

--- The Buy cheapest button's text while a quote of `itemID` waits for the confirm click, else nil.
function Tradewright:GetAuctionCartConfirmText(itemID)
	local confirm = self:GetState().auctionCartConfirm
	return confirm and confirm.itemID == itemID and string.format(L["Confirm: %s × %d for %s"], self:GetItemDisplayName(confirm.itemID), confirm.quantity,
		self.AuctionLogic.MoneyText(confirm.totalPrice))
end

--- The second click (or the buy key): confirms the quoted cart purchase while the game still holds
--- the quote. The cart lines get only the units fitted for them, at their price (CreditCartPurchase).
function Tradewright:ConfirmAuctionCartBuy()
	local state = self:GetState()
	local confirm = state.auctionCartConfirm
	if not confirm then
		return false
	elseif GetTime() - confirm.at > QUOTE_VALID_SEC then
		return cancelCartBuy(self, L["The price is too old. Press Buy again."])
	end
	state.auctionCartConfirm = nil
	if escapeCatcher then
		escapeCatcher:Hide()
	end
	if not pcall(C_AuctionHouse.ConfirmCommoditiesPurchase, confirm.itemID, confirm.quantity) then
		self:PrintMessage(L["The purchase was not confirmed. Try again."])
		return false
	end
	local pending = state.auctionCartPendingConfirm -- made by the ConfirmCommoditiesPurchase hook (AuctionCart)
	if pending then
		pending.lineUnits, pending.lineCost = confirm.lineUnits, confirm.lineCost
	end
	self:PrintMessage(string.format(L["Buying %s × %s."], self:GetItemDisplayName(confirm.itemID), self:FormatNumberGrouped(confirm.quantity)))
	self:ScheduleAuctionCartPurchaseRefresh()
	C_Timer.After(SEARCH_AGAIN_AFTER_BUY_SEC, function()
		Tradewright:SearchAuctionCartRow({ itemID = confirm.itemID })
		Tradewright:RefreshAuctionHousePanel()
	end)
	return true
end

-- Confirms the quoted purchase of `itemID`, or refuses a new one while a quote is awaited (it must
-- not be overwritten). nil when neither: the row's purchase can start.
local function confirmOrWait(pe, itemID)
	local state = pe:GetState()
	if state.auctionCartConfirm and state.auctionCartConfirm.itemID == itemID then
		return pe:ConfirmAuctionCartBuy()
	elseif state.auctionCartBuy and GetTime() - state.auctionCartBuy.at <= QUOTE_WAIT_SEC then
		pe:PrintMessage(L["A purchase is waiting for its price. Try again in a moment."])
		return false
	end
	return nil
end

--- Buy cheapest: confirms a quoted purchase of the row's item, else starts buying the row.
function Tradewright:TryBuyAuctionCartRow(row)
	if not self.IS_RETAIL then -- Forever may expose the commodity purchase API, but buying is retail-only.
		return false
	end
	local state = self:GetState()
	local itemID = normalizeItemID(row and row.itemID or state.auctionCartSelectedItemID)
	local handled = confirmOrWait(self, itemID)
	if handled ~= nil then
		return handled
	end
	self:CancelAuctionCartBuy() -- a new start replaces a quote not confirmed
	self:PauseAuctionScanForManualBuy("cart_buy")
	local quantity = math.max(1, math.floor(tonumber(row and row.quantityToBuy) or 0))
	if not itemID or quantity <= 0 then
		self:PrintMessage(L["Select a cart row with something left to buy."])
		return false
	end
	state.auctionCartSelectedItemID = itemID
	return startCommodityBuy(self, itemID, quantity, row)
end
