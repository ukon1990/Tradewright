local _, Tradewright = ...

-- The buy key (key binding, or /tw buy in a macro): each press buys one auction of the item shown
-- in the game's auction list. It buys at the row the player picked (the first row until they click
-- another), so it does not race other buyers for the cheapest one, and never above a max price per
-- item: a max the player typed, else the disenchant value less the salvage buy margin. A row above
-- the max is passed over for the nearest one under it.
-- A key press is a hardware event, so the client takes the bid as it takes a click on Buyout; the
-- press skips the game's confirm popup, the max price stands in for it. One press, one bid.

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
local AL = Tradewright.AuctionLogic

-- A bid that the list has not answered yet blocks further presses this long at most, so a quick
-- double press does not bid twice on the same auction.
local BID_SETTLE_SEC = 1

-- The row the player picked (`index`) and its item; `bidAt` is when the last bid went out.
local wanted = { index = 1, itemID = nil, bidAt = nil }

local function listRowInfo(index)
	local name, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = GetAuctionItemInfo("list", index)
	return name, itemID, { buyout = tonumber(buyout) or 0, count = tonumber(count) or 1, own = owner ~= nil and owner == UnitName("player") }
end

-- The shown list as PickBuyoutRow rows, marking rows of other items than `itemID` (the picked one,
-- else the first row's).
local function readList()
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

--- The highest price per item the buy key pays for `itemID`, and where it comes from:
--- `copper, "typed" | "disenchant"`, or nil when there is none.
function Tradewright:GetAuctionBuyMaxEach(itemID)
	local typed = (self:GetState().auctionBuyMaxEach or {})[itemID]
	if typed then
		return typed, "typed"
	end
	local input = itemID and self.GetSalvageValue and self.GetSalvageBuyMargin and self:GetSalvageInput("disenchant", itemID)
	local worth = input and self:GetSalvageValue("disenchant", input)
	if worth then
		return math.floor(worth.value * (1 - self:GetSalvageBuyMargin())), "disenchant"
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

-- One chat line when nothing can be bought, naming the max when that is why.
local function sayNothingToBuy(pe, reason, itemName, maxEach)
	if reason == "over_max" and maxEach then
		pe:PrintMessage(string.format(L["No %s left at or under %s each."], itemName or "?", AL.MoneyText(maxEach)))
	else
		pe:PrintMessage(L["Open an item's auctions to use the buy key."])
	end
end

--- The buy key: buys one auction of the item in the auction list, see the top of this file.
function Tradewright:PressAuctionBuyKey()
	if not (self:IsAuctionHouseFrameOpen() and GetNumAuctionItems and PlaceAuctionBid) or bidPending() then
		return
	end
	local rows, itemID, itemName = readList()
	local maxEach = itemID and self:GetAuctionBuyMaxEach(itemID)
	local index, reason = AL.PickBuyoutRow(rows, wanted.index, maxEach)
	if not index then
		return sayNothingToBuy(self, reason, itemName, maxEach)
	end
	wanted.picking = true
	pcall(SetSelectedAuctionItem, "list", index)
	wanted.picking = false
	wanted.index, wanted.itemID, wanted.bidAt = index, itemID, GetTime()
	PlaceAuctionBid("list", index, rows[index].buyout)
	if StaticPopup_Hide then
		StaticPopup_Hide("BUYOUT_AUCTION")
	end
end

-- The player clicked a row: the key buys from there on.
local function onRowSelected(listType, index)
	if listType ~= "list" or wanted.picking then
		return
	end
	local _, itemID = listRowInfo(index)
	wanted.index, wanted.itemID = index, itemID
end

-- The list changed: a bid was answered, or another item is shown (start again at its first row).
local function onListUpdate()
	wanted.bidAt = nil
	if not wanted.itemID then
		return
	end
	for index = 1, GetNumAuctionItems("list") or 0 do
		local _, itemID = listRowInfo(index)
		if itemID == wanted.itemID then
			return
		end
	end
	wanted.index, wanted.itemID = 1, nil
end

function Tradewright:ResetAuctionBuyKey()
	wanted.index, wanted.itemID, wanted.bidAt = 1, nil, nil
end

if hooksecurefunc and SetSelectedAuctionItem and GetAuctionItemInfo then
	hooksecurefunc("SetSelectedAuctionItem", onRowSelected)
	local frame = CreateFrame("Frame")
	frame:SetScript("OnEvent", function(_, event)
		if event == "AUCTION_ITEM_LIST_UPDATE" then
			onListUpdate()
			Tradewright:RefreshAuctionBuyMaxBox()
		elseif event == "AUCTION_HOUSE_SHOW" then
			Tradewright:ShowAuctionBuyMaxBox()
		else
			Tradewright:ResetAuctionBuyKey()
		end
	end)
	-- pcall: an event name the client does not know raises an error.
	for _, event in ipairs({ "AUCTION_ITEM_LIST_UPDATE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
		pcall(frame.RegisterEvent, frame, event)
	end
end

-- ---------- The max price box, under the auction house window ----------

local box -- created the first time the auction house opens

local function currentItemID()
	local _, itemID = readList()
	return itemID
end

local function createBox(pe, parent)
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(360, 24)
	holder:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", -4, -2)
	holder.input = CreateFrame("EditBox", nil, holder, "InputBoxTemplate")
	holder.input:SetSize(80, 20)
	holder.input:SetAutoFocus(false)
	holder.input:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
	holder.label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	holder.label:SetPoint("RIGHT", holder.input, "LEFT", -10, 0)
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
