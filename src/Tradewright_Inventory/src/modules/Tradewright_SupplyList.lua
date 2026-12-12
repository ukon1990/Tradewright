local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The supply list in game: the saved rows (settings.supplyList, see SupplyListLogic), the restock
-- rows worked out from the protection rules, and the items seen coming into the bags of the character that needs them.
-- Buying them is in the cart and the vendor window; mailing them in Tradewright_SupplyMail.lua.
local SL = Tradewright.SupplyListLogic

-- Bag changes come in bursts (looting, a mail taken): look at the bags once they settle.
local STOCK_CHECK_DELAY_SEC = 1

function Tradewright:GetSupplyList()
	local list = self:GetSetting("supplyList")
	if type(list) ~= "table" then
		list = { rows = {} }
		self:SetSetting("supplyList", list)
	end
	SL.Rows(list)
	return list
end

--- What `characterKey` holds of an item, bags and bank, as its holdings saved it (the logged-in
--- character's bags are saved at every bag change).
function Tradewright:GetSupplyHeldBy(characterKey, itemID)
	return self.ProtectionLogic.HeldBy(self:GetItemHoldings()[characterKey], itemID)
end

--- Something on the list changed: every view showing it is drawn again.
function Tradewright:OnSupplyListChanged()
	for _, refresh in ipairs({ "RefreshSuppliesTab", "RefreshAuctionHousePanel", "RefreshVendorBuyWindow" }) do
		if self[refresh] then
			self[refresh](self)
		end
	end
	if self.RefreshMailPanel and _G.MailFrame and MailFrame:IsShown() then
		self:RefreshMailPanel()
	end
end

--- Asks for `forCharacter` (the logged-in character when nil) to hold `quantity` of an item in all.
--- What it already holds counts at once, so only the rest is still needed. Returns the row.
function Tradewright:AddSupplyItem(itemID, quantity, forCharacter)
	forCharacter = forCharacter or self:GetCharacterKey()
	local list = self:GetSupplyList()
	local row = SL.Add(list, {
		itemID = itemID, quantity = quantity, forCharacter = forCharacter, addedBy = self:GetCharacterKey(), now = time(),
	})
	if row then
		SL.NoteHeld(list, forCharacter, function(heldItemID) return self:GetSupplyHeldBy(forCharacter, heldItemID) end, time())
		self:OnSupplyListChanged()
	end
	return row
end

--- Removes the saved row a row of GetSupplyRows shows.
function Tradewright:RemoveSupplyRow(row)
	SL.Remove(self:GetSupplyList(), row.saved)
	self:OnSupplyListChanged()
end

function Tradewright:MarkSupplyRowDone(row)
	SL.MarkDone(row.saved, time())
	self:OnSupplyListChanged()
end

--- Sets how the player wants to get a saved row's item (SupplyListLogic.SOURCES); nil takes the cheapest.
function Tradewright:SetSupplyRowSource(row, kind)
	if row.saved then
		SL.SetSource(row.saved, kind)
		self:OnSupplyListChanged()
	end
end

--- What is known about getting an item, for SupplyListLogic.SourceOptions and BestPlace: who else
--- holds it, a vendor and its price, the auction price, and the cheapest craft on your characters.
function Tradewright:GetSupplyPlaceFacts(itemID)
	local auctionPrice = self.GetItemMarketPrice and (self:GetItemMarketPrice(itemID)) or nil
	local facts = { holders = self:GetItemHoldersOnOtherCharacters(itemID), auctionPrice = auctionPrice }
	local advice = self.GetCartVendorAdvice and self:GetCartVendorAdvice({ itemID = itemID, estimatedUnitPrice = auctionPrice })
	facts.soldByVendor, facts.vendorPrice = advice ~= nil, advice and advice.price
	local craft = self.GetCraftSource and self:GetCraftSource(itemID)
	if craft then
		facts.craftCost, facts.crafter, facts.craftMissingPrice, facts.craft = craft.cost, craft.crafter, craft.missingPrice, craft
	end
	return facts
end

--- Where to get the rest of a row (SupplyListLogic.BestPlace), and the facts it came from.
function Tradewright:GetSupplyPlace(row)
	local facts = self:GetSupplyPlaceFacts(row.itemID)
	return SL.BestPlace(row, facts), facts
end

-- What the bank character can give for restocks: what it holds over its own keep amounts.
local function bankSpare(pe, bankKey)
	return function(itemID)
		local held = pe:GetSupplyHeldBy(bankKey, itemID)
		return pe.ProtectionLogic.Spare(pe:GetItemProtectionStore(), bankKey, itemID, "mail", held)
	end
end

--- Rows for restock rules the bank character cannot fill (never saved).
function Tradewright:GetSupplyRestockRows()
	local PL, store, holdings = self.ProtectionLogic, self:GetItemProtectionStore(), self:GetItemHoldings()
	local bankKey = self.GetSellerCharacterKey and self:GetSellerCharacterKey()
	local rows = SL.RestockRows({
		byCharacter = store.byCharacter, bankKey = bankKey,
		heldWithRestocks = function(characterKey, itemID) return PL.HeldWithRestocks(store, holdings, characterKey, itemID) end,
		bankSpare = bankKey and bankSpare(self, bankKey) or function() return 0 end,
	})
	-- On the bank character its own restock mail fills the others; these rows are what is left to buy.
	local onBank = bankKey == self:GetCharacterKey()
	for _, row in ipairs(rows) do
		row.mailedByRestock = onBank or nil
	end
	return rows
end

-- Mailable units in the bags per item: not bound, and above what protection keeps.
local function mailableBagCount(pe)
	local bags = pe:GetBagItems()
	return function(itemID)
		local bag = bags[itemID]
		return bag and bag.sellable and pe:GetItemProtectionSpare(itemID, "mail", bag.quantity) or 0
	end
end

-- A copy of a saved row for the views to mark up (`here`, names, places), so nothing they set is
-- saved; `saved` is the row itself.
local function viewRow(row)
	local copy = { saved = row }
	for field, value in pairs(row) do
		copy[field] = value
	end
	return copy
end

--- Every row not stocked up yet plus the restock rows, then the stocked-up ones when `withStocked`; each
--- a copy with `here` (ready to mail from this character's bags) set.
function Tradewright:GetSupplyRows(withStocked)
	local rows, stocked = {}, {}
	for _, row in ipairs(self:GetSupplyList().rows) do
		local target = SL.IsStocked(row) and stocked or rows
		target[#target + 1] = viewRow(row)
	end
	for _, row in ipairs(self:GetSupplyRestockRows()) do
		rows[#rows + 1] = row
	end
	SL.ShareBags(rows, self:GetCharacterKey(), mailableBagCount(self))
	if withStocked then
		for _, row in ipairs(stocked) do
			row.here = 0
			rows[#rows + 1] = row
		end
	end
	return rows
end

--- Who still waits for `itemID` on the saved list, for item tooltips: { { characterKey, quantity } }.
--- Restock rows are left out: they take a look at every character, too slow for each hover.
function Tradewright:GetSupplyForItem(itemID)
	local waiting = {}
	for _, row in ipairs(self:GetSupplyList().rows) do
		local still = SL.Outstanding(row)
		if row.itemID == itemID and still > 0 then
			waiting[#waiting + 1] = { characterKey = row.forCharacter, quantity = still }
		end
	end
	return waiting
end

--- Per item, what the cart and the vendor window should buy for the supply list (SupplyListLogic.CartNeeds).
function Tradewright:GetSupplyCartNeeds()
	-- The cart counts what the character holds with GetCharacterItemTotal, so the need is built on it too.
	-- Rows crafted, or sent by a character the player picked, are not bought.
	local key = self:GetCharacterKey()
	return SL.CartNeeds(self:GetSupplyRows(), key, function(itemID) return self:GetCharacterItemTotal(key, itemID) end,
		function(row) return SL.IsBought(row, self:GetSupplyPlace(row)) end)
end

--- Counts for the minimap tooltip: open rows, rows with items ready here, items in this mailbox.
function Tradewright:GetSupplySummary()
	local summary = { open = 0, readyHere = 0, inMailbox = 0 }
	for _, row in ipairs(self:GetSupplyRows()) do
		summary.open = summary.open + 1
		summary.readyHere = summary.readyHere + ((row.here or 0) > 0 and 1 or 0)
	end
	for _, item in ipairs(self:GetSupplyMailboxItems()) do
		summary.inMailbox = summary.inMailbox + item.quantity
	end
	return summary
end

local function stockedLine(pe, rows)
	local parts = {}
	for _, row in ipairs(rows) do
		parts[#parts + 1] = string.format("%s × %s", pe:GetItemDisplayName(row.itemID), pe:FormatNumberGrouped(row.quantity))
	end
	return string.format(L["Supplies stocked up: %s."], table.concat(parts, ", "))
end

--- Looks at what the logged-in character holds now (and what waits in its open mailbox) and marks
--- its rows that are stocked up now. Prints one chat line when `announce` and one is.
function Tradewright:CheckSuppliesStocked(announce)
	local key = self:GetCharacterKey()
	local inMailbox = self:GetSupplyMailboxCounts()
	local stockedNow = SL.NoteHeld(self:GetSupplyList(), key, function(itemID)
		return self:GetSupplyHeldBy(key, itemID) + (inMailbox[itemID] or 0)
	end, time())
	if #stockedNow == 0 then
		return
	end
	if announce and self:GetSetting("mail.announceSuppliesStocked", true) ~= false then
		self:PrintMessage(stockedLine(self, stockedNow))
	end
	self:OnSupplyListChanged()
end

local checkPending = false
local function scheduleStockCheck(pe)
	if checkPending then
		return
	end
	checkPending = true
	C_Timer.After(STOCK_CHECK_DELAY_SEC, function()
		checkPending = false
		pe:CheckSuppliesStocked(true)
	end)
end

local handlers = {}

function handlers.PLAYER_LOGIN(pe)
	SL.PruneStocked(pe:GetSupplyList(), time())
	scheduleStockCheck(pe)
end

function handlers.BAG_UPDATE_DELAYED(pe)
	scheduleStockCheck(pe)
	if pe.RefreshSuppliesTab then
		pe:RefreshSuppliesTab()
	end
end

function handlers.MAIL_INBOX_UPDATE(pe)
	pe:NoteSupplyMailbox()
	scheduleStockCheck(pe)
	-- The Take row follows what is left in the mailbox.
	if pe.RefreshMailPanel and _G.MailFrame and MailFrame:IsShown() then
		pe:RefreshMailPanel()
	end
end

function handlers.MAIL_CLOSED(pe)
	pe:NoteSupplyMailbox(true)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	if Tradewright.db then
		handlers[event](Tradewright)
	end
end)
for event in pairs(handlers) do
	events:RegisterEvent(event)
end
