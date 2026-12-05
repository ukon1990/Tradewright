local _, Tradewright = ...

-- The buy key (key binding, or /tw buy in a macro): each press buys one auction of the item shown
-- in the auction house. It buys at the row the player picked (the first row until they click
-- another), so it does not race other buyers for the cheapest one, and never above a max price per
-- item: a max the player typed, else the price an Opportunities list buys the item up to, else the
-- disenchant value less the salvage buy margin. A row above the max is passed over for the nearest
-- one under it.
-- Two lists can show the item: the modern buy page (AuctionHouseFrame.ItemBuyFrame, which Forever
-- shows, read through C_AuctionHouse) and the classic auction list (GetAuctionItemInfo("list")).
-- A key press is a hardware event, so the client takes the bid as it takes a click on Buyout; the
-- press skips the game's confirm step, the max price stands in for it. One press, one bid. While a
-- cart purchase waits for its confirm (Tradewright_AuctionBuy.lua), the press confirms that instead.

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
local AL = Tradewright.AuctionLogic

-- A bid that the list has not answered yet blocks further presses this long at most, so a quick
-- double press does not bid twice on the same auction.
local BID_SETTLE_SEC = 1

-- The row the player picked (`index`) and its item; `bidAt` is when the last bid went out.
local wanted = { index = 1, itemID = nil, bidAt = nil }

-- ---------- The modern buy page ----------

local function visibleBuyPage()
	local ah = _G.AuctionHouseFrame
	local page = ah and ah.ItemBuyFrame
	return page and page.IsVisible and page:IsVisible() and page or nil
end

-- The buy page while it shows an item's auctions, and that item's key.
local function shownBuyPage()
	local page = visibleBuyPage()
	if not (page and C_AuctionHouse and C_AuctionHouse.PlaceBid) then
		return nil
	end
	local itemKey = page.GetItemKey and page:GetItemKey() or page.itemKey
	if type(itemKey) ~= "table" or not itemKey.itemID then
		return nil
	end
	return page, itemKey
end

-- The auction the player clicked on the buy page, as an index into `rows`, or nil.
local function clickedResultIndex(page, rows)
	local list = page.ItemList
	local entry = list and list.GetSelectedEntry and list:GetSelectedEntry()
	local auctionID = type(entry) == "table" and entry.auctionID or nil
	for index, row in ipairs(rows) do
		if auctionID and row.auctionID == auctionID then
			return index
		end
	end
	return nil
end

-- The buy page's auctions as PickBuyoutRow rows. buyoutAmount covers the whole auction.
local function readBuyPage(page, itemKey)
	local rows = {}
	for index = 1, tonumber(C_AuctionHouse.GetNumItemSearchResults(itemKey)) or 0 do
		local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index) or {}
		rows[index] = { buyout = tonumber(info.buyoutAmount) or 0, count = tonumber(info.quantity) or 1,
			own = info.containsOwnerItem == true, auctionID = info.auctionID }
	end
	return {
		rows = rows,
		itemID = itemKey.itemID,
		clickedIndex = clickedResultIndex(page, rows),
		bid = function(_, row)
			C_AuctionHouse.PlaceBid(row.auctionID, row.buyout)
			Tradewright:GetState().auctionLastBid = { itemID = itemKey.itemID, buyout = row.buyout, count = row.count }
		end,
	}
end

-- ---------- The classic auction list ----------

local function listRowInfo(index)
	local name, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = GetAuctionItemInfo("list", index)
	return name, itemID, { buyout = tonumber(buyout) or 0, count = tonumber(count) or 1, own = owner ~= nil and owner == UnitName("player") }
end

-- The shown list as PickBuyoutRow rows, marking rows of other items than `itemID` (the picked one,
-- else the first row's).
local function readClassicList()
	local rows, itemID, itemName = {}, wanted.itemID, nil
	for index = 1, GetNumAuctionItems("list") or 0 do
		local name, rowItemID, row = listRowInfo(index)
		itemID = itemID or rowItemID
		row.otherItem = rowItemID ~= itemID
		itemName = itemName or (not row.otherItem and name) or nil
		rows[index] = row
	end
	return rows, itemID, itemName
end

local function bidOnClassicRow(index, row)
	wanted.picking = true
	pcall(SetSelectedAuctionItem, "list", index)
	wanted.picking = false
	PlaceAuctionBid("list", index, row.buyout)
	if StaticPopup_Hide then
		StaticPopup_Hide("BUYOUT_AUCTION")
	end
end

-- The auctions the buy key can buy from: the buy page when shown, else the classic list.
-- `{ rows, itemID, itemName, clickedIndex, bid(index, row) }`, or nil when neither is there.
local function readShownAuctions()
	local page, itemKey = shownBuyPage()
	if page then
		return readBuyPage(page, itemKey)
	end
	if not (GetNumAuctionItems and GetAuctionItemInfo and PlaceAuctionBid) then
		return nil
	end
	local rows, itemID, itemName = readClassicList()
	return { rows = rows, itemID = itemID, itemName = itemName, bid = bidOnClassicRow }
end

-- What `itemID` is worth disenchanted, less the salvage buy margin; nil when that is not known.
local function disenchantMaxEach(pe, itemID)
	local input = pe.GetSalvageValue and pe.GetSalvageBuyMargin and pe:GetSalvageInput("disenchant", itemID)
	local worth = input and pe:GetSalvageValue("disenchant", input)
	return worth and math.floor(worth.value * (1 - pe:GetSalvageBuyMargin())) or nil
end

-- What an open cart line of `itemID` lets the buy key pay per item: its max price, else what its
-- group's budget has left; 0 once the budget is spent. nil when no line limits it.
local function cartMaxEach(pe, itemID)
	local limit = itemID and pe.GetCartBuyLimit and pe:GetCartBuyLimit(itemID)
	if not limit then
		return nil
	end
	return limit.spent and 0 or limit.maxEach or limit.room
end

--- The highest price per item the buy key pays for `itemID`, and where it comes from:
--- `copper, "typed" | "cart" | "opportunity" | "disenchant"`, or nil when there is none.
function Tradewright:GetAuctionBuyMaxEach(itemID)
	local typed = (self:GetState().auctionBuyMaxEach or {})[itemID]
	if typed then
		return typed, "typed"
	end
	local cart = cartMaxEach(self, itemID)
	if cart then
		return cart, "cart"
	end
	local opportunity = itemID and self.GetOpportunityBuyMaxEach and self:GetOpportunityBuyMaxEach(itemID)
	if opportunity then
		return opportunity, "opportunity"
	end
	local disenchant = itemID and disenchantMaxEach(self, itemID)
	if disenchant then
		return disenchant, "disenchant"
	end
	return nil
end

--- Sets (copper) or clears (nil) the max price per item typed for `itemID`, for this session.
function Tradewright:SetAuctionBuyMaxEach(itemID, copper)
	local state = self:GetState()
	state.auctionBuyMaxEach = state.auctionBuyMaxEach or {}
	state.auctionBuyMaxEach[itemID] = copper
end

local function bidPending()
	return wanted.bidAt ~= nil and GetTime() - wanted.bidAt < BID_SETTLE_SEC
end

local function shownItemName(pe, shown)
	return shown and (shown.itemName or (pe.GetItemDisplayName and shown.itemID and pe:GetItemDisplayName(shown.itemID)))
end

-- One chat line when nothing can be bought from `shown`, naming the max when that is why.
local function sayNothingToBuy(pe, reason, shown, maxEach)
	local itemName = shownItemName(pe, shown)
	if reason == "over_max" and maxEach == 0 then
		pe:PrintMessage(string.format(L["The cart's budget for %s is spent."], itemName or "?"))
	elseif reason == "over_max" and maxEach then
		pe:PrintMessage(string.format(L["No %s left at or under %s each."], itemName or "?", AL.MoneyText(maxEach)))
	else
		pe:PrintMessage(L["Open an item's auctions to use the buy key."])
	end
end

-- The row to start from: the one the player clicked, else the last one bought from (the first
-- row once another item shows).
local function startIndex(shown)
	if shown.itemID ~= wanted.itemID then
		wanted.index, wanted.itemID = 1, shown.itemID
	end
	return shown.clickedIndex or wanted.index
end

--- The buy key: buys one auction of the item in the auction list, see the top of this file.
function Tradewright:PressAuctionBuyKey()
	if not self:IsAuctionHouseFrameOpen() or bidPending() then
		return
	elseif self:GetState().auctionCartConfirm then
		return self:ConfirmAuctionCartBuy()
	end
	local shown = readShownAuctions()
	if not shown then
		return sayNothingToBuy(self)
	end
	local maxEach, source = self:GetAuctionBuyMaxEach(shown.itemID)
	-- A cart line's group budget also caps what one auction may cost in all.
	local cartLimit = source == "cart" and self:GetCartBuyLimit(shown.itemID)
	local index, reason = AL.PickBuyoutRow(shown.rows, startIndex(shown), maxEach, cartLimit and cartLimit.room)
	if not index then
		return sayNothingToBuy(self, reason, shown, maxEach)
	end
	wanted.index, wanted.bidAt = index, GetTime()
	shown.bid(index, shown.rows[index])
end

-- The player clicked a classic list row: the key buys from there on.
local function onRowSelected(listType, index)
	if listType ~= "list" or wanted.picking then
		return
	end
	local _, itemID = listRowInfo(index)
	wanted.index, wanted.itemID = index, itemID
end

-- A list changed: a bid was answered, or another item is shown (startIndex starts it again at
-- its first row).
local function onListUpdate()
	wanted.bidAt = nil
end

-- The classic list changed: once the picked item is gone from it, its first row's item is wanted.
local function onClassicListUpdate()
	onListUpdate()
	for index = 1, wanted.itemID and GetNumAuctionItems and GetNumAuctionItems("list") or 0 do
		local _, itemID = listRowInfo(index)
		if itemID == wanted.itemID then
			return
		end
	end
	wanted.itemID = nil
end

function Tradewright:ResetAuctionBuyKey()
	wanted.index, wanted.itemID, wanted.bidAt = 1, nil, nil
end

if hooksecurefunc and SetSelectedAuctionItem and GetAuctionItemInfo then
	hooksecurefunc("SetSelectedAuctionItem", onRowSelected)
end

local LIST_EVENTS = {
	AUCTION_ITEM_LIST_UPDATE = onClassicListUpdate,
	ITEM_SEARCH_RESULTS_UPDATED = onListUpdate,
	ITEM_SEARCH_RESULTS_ADDED = onListUpdate,
}

if hooksecurefunc then -- the game always has it; test stubs without it skip the event frame
	local frame = CreateFrame("Frame")
	frame:SetScript("OnEvent", function(_, event)
		if LIST_EVENTS[event] then
			LIST_EVENTS[event]()
			Tradewright:RefreshAuctionBuyMaxBox()
		elseif event == "AUCTION_HOUSE_SHOW" then
			Tradewright:ShowAuctionBuyMaxBox()
		else
			Tradewright:ResetAuctionBuyKey()
		end
	end)
	-- pcall: an event name the client does not know raises an error.
	for _, event in ipairs({ "AUCTION_ITEM_LIST_UPDATE", "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
		"AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
		pcall(frame.RegisterEvent, frame, event)
	end
end

-- ---------- The max price box, under the auction house window ----------

local box -- created the first time the auction house opens

local function currentItemID()
	local shown = readShownAuctions()
	return shown and shown.itemID
end

local function createBox(pe, parent)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(360, 24)
	holder:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", -4, -2)
	holder.input = CreateFrame("EditBox", nil, holder, "InputBoxTemplate")
	holder.input:SetSize(80, 20)
	holder.input:SetAutoFocus(false)
	-- A skinned edit box draws its surface 6px outside itself on each side.
	holder.input:SetPoint("RIGHT", holder, "RIGHT", -6, 0)
	pe:SkinEditBox(holder.input)
	holder.label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	holder.label:SetPoint("RIGHT", holder.input, "LEFT", -14, 0)
	holder.input:SetScript("OnEnterPressed", function(self)
		local itemID = currentItemID()
		if itemID then
			pe:SetAuctionBuyMaxEach(itemID, AL.ParseMoneyText(self:GetText()))
		end
		self:ClearFocus()
		pe:RefreshAuctionBuyMaxBox()
	end)
	holder.input:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		pe:RefreshAuctionBuyMaxBox()
	end)
	return holder
end

local SOURCE_LABELS = {
	typed = L["Buy key max each (yours, empty for the default):"],
	cart = L["Buy key max each (from your cart):"],
	opportunity = L["Buy key max each (from the Opportunities list):"],
	disenchant = L["Buy key max each (disenchant value less your margin):"],
}

function Tradewright:ShowAuctionBuyMaxBox()
	local parent = self:GetAuctionHouseAnchorFrame()
	if not box and parent then
		box = createBox(self, parent)
	end
	self:RefreshAuctionBuyMaxBox()
end

function Tradewright:RefreshAuctionBuyMaxBox()
	if not box or box.input:HasFocus() then
		return
	end
	local itemID = currentItemID()
	local maxEach, source = self:GetAuctionBuyMaxEach(itemID)
	box:SetShown(itemID ~= nil)
	box.label:SetText(SOURCE_LABELS[source] or L["Buy key max each (none, type one):"])
	box.input:SetText(maxEach and AL.MoneyText(maxEach) or "")
end
