local _, Tradewright = ...

-- Supplies in the mail: a mailbox row per character that needs supplies these bags hold, the sent
-- counts once a parcel goes, and the supplies waiting in this mailbox, which the Take row takes
-- out so they can be sent on. (On Forever, an item bought at the auction house arrives by mail.)
local SL = Tradewright.SupplyListLogic

-- The game's limit of attachments read from one received mail.
local ATTACHMENTS_PER_MAIL = ATTACHMENTS_MAX_RECEIVE or 16

-- Supplies in the open mailbox, read at each inbox update:
-- { items = { { itemID, quantity, mailIndex, attachmentIndex } }, counts = { [itemID] = quantity } }.
-- `taking` is set from a Take until the next update: the indexes are stale until then.
local mailbox = { items = {}, counts = {} }

local function supplyItemIDs(pe)
	local ids = {}
	for _, row in ipairs(pe:GetSupplyRows()) do
		ids[row.itemID] = true
	end
	return ids
end

-- Attachments of one mail that are on the list. Mail that asks for money on delivery is left alone.
local function addMailItems(items, onList, mailIndex)
	local codAmount = select(6, GetInboxHeaderInfo(mailIndex))
	if (tonumber(codAmount) or 0) > 0 then
		return
	end
	for attachmentIndex = 1, ATTACHMENTS_PER_MAIL do
		local _, itemID, _, quantity = GetInboxItem(mailIndex, attachmentIndex)
		if itemID and onList[itemID] then
			items[#items + 1] = { itemID = itemID, quantity = tonumber(quantity) or 1, mailIndex = mailIndex,
				attachmentIndex = attachmentIndex }
		end
	end
end

--- Reads the open mailbox for supplies; `closed` forgets them when the mailbox closes.
function Tradewright:NoteSupplyMailbox(closed)
	mailbox = { items = {}, counts = {} }
	if closed or not (GetInboxNumItems and GetInboxItem) then
		return
	end
	local onList = supplyItemIDs(self)
	for mailIndex = 1, GetInboxNumItems() do
		addMailItems(mailbox.items, onList, mailIndex)
	end
	for _, item in ipairs(mailbox.items) do
		mailbox.counts[item.itemID] = (mailbox.counts[item.itemID] or 0) + item.quantity
	end
end

--- Supplies in the open mailbox (empty while it is closed).
function Tradewright:GetSupplyMailboxItems()
	return mailbox.items
end

function Tradewright:GetSupplyMailboxCounts()
	return mailbox.counts
end

--- Takes the first supply attachment out of the mailbox. One per press: the next one is read again
--- once the inbox has updated, as taking an item moves the others.
function Tradewright:TakeSupplyMailItem()
	local item = mailbox.items[1]
	if item and TakeInboxItem and not mailbox.taking then
		mailbox.taking = true
		TakeInboxItem(item.mailIndex, item.attachmentIndex)
	end
end

-- The mailbox row for supplies waiting here, or nil when there are none.
local function takeDestination(pe)
	if #mailbox.items == 0 then
		return nil
	end
	local byItem, items, total = {}, {}, 0
	for _, item in ipairs(mailbox.items) do
		local line = byItem[item.itemID]
		if not line then
			line = { itemID = item.itemID, quantity = 0, name = pe:GetItemDisplayName(item.itemID) }
			byItem[item.itemID] = line
			items[#items + 1] = line
		end
		line.quantity = line.quantity + item.quantity
		total = total + item.quantity
	end
	return { kind = "take", characterKey = pe:GetCharacterKey(), items = items, totalQuantity = total, complete = true }
end

-- Items these bags cannot give (not here, or protected) are only worth showing when protected.
local function keepProtectedMissing(dest)
	local missing = {}
	for _, item in ipairs(dest.missing or {}) do
		if item.protected then
			missing[#missing + 1] = item
		end
	end
	dest.kind, dest.missing, dest.complete = "supplies", missing, #missing == 0
end

--- Puts the Take row and one "supplies" row per character with supplies in these bags at the
--- front of `plan`, from what the rows already in it (`taken[itemID]`) leave. Keep amounts and this
--- character's own crafts never hold a supply back; protection does.
function Tradewright:AddSupplyDestinations(plan, bags, taken)
	local names, stock = {}, {}
	for itemID, bag in pairs(bags) do
		names[itemID] = bag.name
		local spare = bag.sellable and self:GetItemProtectionSpare(itemID, "mail", bag.quantity) or 0
		stock[itemID] = math.max(0, spare - (taken[itemID] or 0))
	end
	local lines = SL.MailLines(self:GetSupplyRows(), self:GetCharacterKey(), names)
	local destinations = self:MarkMailProtected(self:SetMailRecipients(self.MailLogic.BuildMailPlan(lines, stock)))
	local front = { takeDestination(self) }
	for _, dest in ipairs(destinations) do
		keepProtectedMissing(dest)
		front[#front + 1] = dest
	end
	for index, dest in ipairs(front) do
		table.insert(plan, index, dest)
	end
end

--- A "supplies" parcel went: its items count as sent on the rows of its character. What no saved row
--- takes was for a restock row, so it counts as a restock on its way.
function Tradewright:NoteSupplyMailSent(parcel)
	local PL, list = self.ProtectionLogic, self:GetSupplyList()
	local store, record = self:GetItemProtectionStore(), self:GetItemHoldings()[parcel.characterKey]
	for _, item in ipairs(parcel.items) do
		local left = SL.NoteSent(list, parcel.characterKey, item.itemID, item.quantity)
		if left > 0 then
			PL.NoteRestockSent(store, parcel.characterKey,
				{ itemID = item.itemID, quantity = left, before = PL.HeldBy(record, item.itemID) }, time())
		end
	end
	self:OnSupplyListChanged()
end
