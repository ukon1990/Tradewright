local _, Tradewright = ...

local MAX_EVENTS = 2500

--- Normalized transaction ledger (purchases, sales, crafts). Best-effort capture; many sources are not exposed by the WoW API.
--- Must not call InitDB (InitDB invokes InitLedger at the end — would recurse).
function Tradewright:InitLedger()
	local db = self.db or self:BuildMergedRuntimeDB(self.baseDb or {}, self.professionsDb or {}, self.inventoryDb or {}, self.auctionStorageDb or {})
	if type(db) ~= "table" then
		return nil
	end
	self.db = self.db or db
	db.ledger = db.ledger or {}
	local L = db.ledger
	L.version = L.version or 1
	L.events = L.events or {}
	return L
end

-- Worked out from the events and kept until they change (forgetLedgerTotals): each is asked for once
-- per priced row or item. `itemSummary` also notes the events it was built from, since a restore
-- adds events without going through LedgerAppendEvent.
local measuredAuctionCut, itemTallies, itemSummary

local function forgetLedgerTotals()
	measuredAuctionCut, itemTallies, itemSummary = nil, nil, nil
	Tradewright:GetState().flipResults = nil
end

--- The auction cut measured from the player's own sale mails: `{ cut, sales }`, `cut` nil until
--- enough sales are collected (see IncomeLogic.MeasureAuctionCut).
function Tradewright:LedgerMeasuredAuctionCut()
	if not measuredAuctionCut then
		local ledger = self:InitLedger()
		measuredAuctionCut = self.IncomeLogic.MeasureAuctionCut(ledger and ledger.events)
	end
	return measuredAuctionCut
end

--- What the ledger knows about one item per event kind (see IncomeLogic.TallyByItem), or nil.
function Tradewright:GetLedgerItemTally(itemID)
	if not itemTallies then
		local ledger = self:InitLedger()
		itemTallies = self.IncomeLogic.TallyByItem(ledger and self:GetLedgerEvents(), ledger and ledger.rolledOff)
	end
	return itemTallies[itemID]
end

-- Keeps the ledger at its size limit; what leaves is kept as per-item totals.
local function dropOldestEvents(ledger)
	while #ledger.events > MAX_EVENTS do
		ledger.rolledOff = ledger.rolledOff or {}
		Tradewright.IncomeLogic.AddRolledOff(ledger.rolledOff, table.remove(ledger.events, 1))
	end
end

-- A purchase noted as a flip when it was bought (`NoteFlipPurchase`) is saved with `flip = true`.
local function markFlip(ledger, entry)
	if entry.kind == "buy" and Tradewright.FlipResultLogic.TakeBought(ledger.flipBought, entry.itemID, entry.quantity, time()) then
		entry.flip = true
	end
end

--- @param entry table { kind, ts, characterKey, itemID, itemName?, quantity, unitCopper, totalCopper, source, recipeID?, meta? }
--- An entry needs an itemID, or at least an itemName when the id could not be resolved.
function Tradewright:LedgerAppendEvent(entry)
	if type(entry) ~= "table" then
		return
	end
	local L = self:InitLedger()
	if not L then
		self:InitDB()
		L = self:InitLedger()
	end
	if not L then
		return
	end
	entry.ts = tonumber(entry.ts) or time()
	entry.kind = tostring(entry.kind or "unknown")
	entry.characterKey = entry.characterKey and tostring(entry.characterKey) or self:GetCharacterKey()
	entry.itemID = tonumber(entry.itemID)
	entry.quantity = math.max(0, tonumber(entry.quantity) or 0)
	entry.unitCopper = tonumber(entry.unitCopper)
	entry.totalCopper = tonumber(entry.totalCopper)
	entry.source = tostring(entry.source or "")
	if ((entry.itemID and entry.itemID > 0) or entry.itemName) and entry.quantity > 0 then
		markFlip(L, entry)
		table.insert(L.events, entry)
		forgetLedgerTotals()
	end
	dropOldestEvents(L)
end

-- Auction mails are read on every inbox update: sale invoices that still hold their gold, and won,
-- expired and cancelled auctions that still hold their item. Each is written to the ledger when the
-- player takes that gold or item, so it is counted once, however often the mailbox is opened.
local AUCTION_MAIL_DAYS = 30
local pendingMail = {}
local returnSubjects

-- The game's subject lines for auctions that came back unsold, as patterns.
local function auctionReturnSubjects()
	if not returnSubjects then
		returnSubjects = {}
		for kind, subject in pairs({ expired = AUCTION_EXPIRED_MAIL_SUBJECT, cancelled = AUCTION_REMOVED_MAIL_SUBJECT }) do
			returnSubjects[#returnSubjects + 1] = { Tradewright.IncomeLogic.FormatToPattern(subject), kind }
		end
	end
	return returnSubjects
end

local function readMail(index)
	local _, _, _, subject, money, _, daysLeft, itemCount = GetInboxHeaderInfo(index)
	local invoiceType, itemName, buyer, bid, _, deposit, consignment, _, _, _, count = GetInboxInvoiceInfo(index)
	local mail = {
		invoiceType = invoiceType, itemName = itemName, buyer = buyer, bid = bid, deposit = deposit,
		consignment = consignment, count = count, money = money, subject = subject,
		-- The mail was sent when the auction ended; its age comes from how long it has left.
		ageSeconds = math.min(AUCTION_MAIL_DAYS, AUCTION_MAIL_DAYS - (tonumber(daysLeft) or AUCTION_MAIL_DAYS)) * 86400,
	}
	if (tonumber(itemCount) or 0) > 0 and GetInboxItem then
		local name, itemID, _, stack = GetInboxItem(index, 1)
		mail.attachment = name and { name = name, itemID = itemID, count = stack } or nil
	end
	return mail
end

function Tradewright:OnMailInboxUpdate()
	wipe(pendingMail)
	for index = 1, GetInboxNumItems() do
		local event, settledBy = self.IncomeLogic.AuctionMailEvent(readMail(index), auctionReturnSubjects(), time())
		if event then
			event.itemID = event.itemID or self:ResolveItemIDByName(event.itemName)
			pendingMail[index] = { event = event, settledBy = settledBy }
		end
	end
end

-- `taken` is "money", "item", or nil when the whole mail is looted at once.
local function recordSettledMail(index, taken)
	local pending = pendingMail[index]
	if pending and (not taken or pending.settledBy == taken) then
		pendingMail[index] = nil
		Tradewright:LedgerAppendEvent(pending.event)
	end
end

if hooksecurefunc and TakeInboxMoney and AutoLootMailItem then
	hooksecurefunc("TakeInboxMoney", function(index) recordSettledMail(index, "money") end)
	hooksecurefunc("AutoLootMailItem", function(index) recordSettledMail(index) end)
	if TakeInboxItem then
		hooksecurefunc("TakeInboxItem", function(index) recordSettledMail(index, "item") end)
	end
end

local function itemIDsByName()
	local L = Tradewright:InitLedger()
	if L then
		L.itemIDsByName = L.itemIDsByName or {}
		return L.itemIDsByName
	end
end

local function lookupItemID(name)
	local getInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	return getInstant and tonumber((getInstant(name)))
end

--- Remembers the name of an item the addon has shown, so a sale of it (whose mail names the item
--- but carries no id) still finds its icon after the item has left the client's cache. Only items a
--- character owns can be sold, so only their names are kept; the addon shows far more items.
function Tradewright:LearnItemName(itemID, name)
	local map = itemIDsByName()
	itemID = tonumber(itemID)
	if map and itemID and type(name) == "string" and name ~= "" and map[name] ~= itemID
		and self:IsItemOwned(itemID) then
		map[name] = itemID
	end
end

function Tradewright:ResolveItemIDByName(name)
	local map = itemIDsByName()
	return map and map[name] or lookupItemID(name)
end

-- Sale mails name the item but carry no id. Sales that have both teach the name map; the rest
-- take their id from it, or from the client when it still has the item cached.
-- Returns whether it filled in any.
local function fillMissingItemIDs(events, map)
	for _, event in ipairs(events) do
		if event.itemID and event.itemName then
			map[event.itemName] = map[event.itemName] or event.itemID
		end
	end
	local filled = false
	for _, event in ipairs(events) do
		if not event.itemID and event.itemName then
			event.itemID = map[event.itemName] or lookupItemID(event.itemName)
			filled = filled or event.itemID ~= nil
		end
	end
	return filled
end

--- The ledger's events, with the item ids of sales recorded by name filled in where known.
function Tradewright:GetLedgerEvents()
	local L = self:InitLedger()
	if not L then
		return {}
	end
	if fillMissingItemIDs(L.events, itemIDsByName()) then
		forgetLedgerTotals()
	end
	return L.events
end

--- Sales statistics for the last `days` days (nil for all time); see IncomeLogic.SummarizeSales.
function Tradewright:GetSalesSummary(days)
	return self.IncomeLogic.SummarizeSales(self:GetLedgerEvents(), time(), days)
end

local function newSide()
	return { quantity = 0, total = 0, count = 0 }
end

-- Adds one purchase or sale to its side: priced units go into the average, the last priced one is
-- the last price.
local function addToSide(side, event)
	local unit = tonumber(event.unitCopper)
	if not (unit and unit > 0) then
		return
	end
	local quantity = tonumber(event.quantity) or 0
	if quantity > 0 then
		side.quantity = side.quantity + quantity
		side.total = side.total + quantity * unit
		side.count = side.count + 1
	end
	side.lastUnit = unit
	side.lastAt = tonumber(event.ts) or side.lastAt
end

-- `{ [itemID] = { buy = side, sell = side } }` from one walk over the events.
local function summarizeItems(events)
	local byItem = {}
	for _, event in ipairs(events) do
		local itemID = tonumber(event.itemID)
		if itemID and (event.kind == "buy" or event.kind == "sell") then
			local item = byItem[itemID] or {}
			byItem[itemID] = item
			item[event.kind] = item[event.kind] or newSide()
			addToSide(item[event.kind], event)
		end
	end
	return byItem
end

-- One character's purchases or sales of one item, from a walk of their own.
local function characterSide(events, itemID, kind, characterKey)
	local side = newSide()
	for _, event in ipairs(events) do
		if event.kind == kind and tonumber(event.itemID) == itemID and event.characterKey == characterKey then
			addToSide(side, event)
		end
	end
	return side
end

-- One item's purchases or sales (`kind` "buy" or "sell"), of every character or of `characterKey`;
-- nil without any.
local function itemSide(pe, itemID, kind, characterKey)
	local L = pe:InitLedger()
	itemID = tonumber(itemID)
	if not (itemID and L and type(L.events) == "table") then
		return nil
	end
	if characterKey then
		return characterSide(L.events, itemID, kind, characterKey)
	end
	if not (itemSummary and itemSummary.events == L.events and itemSummary.count == #L.events) then
		itemSummary = { events = L.events, count = #L.events, byItem = summarizeItems(L.events) }
	end
	local item = itemSummary.byItem[itemID]
	return item and item[kind]
end

-- Weighted average unit copper of a side, and how many priced events it rests on.
local function averageUnit(side)
	if side and side.quantity > 0 then
		return side.total / side.quantity, side.count
	end
	return nil, side and side.count or 0
end

local function priceStats(side)
	local average, count = averageUnit(side)
	return {
		averageUnit = average,
		observationCount = count,
		lastUnit = side and side.lastUnit,
		lastAt = side and side.lastAt,
	}
end

--- Weighted average unit copper for purchases of itemID (optional characterKey filter), and how many
--- purchases it rests on.
function Tradewright:LedgerAverageUnitBuyCopper(itemID, characterKey)
	return averageUnit(itemSide(self, itemID, "buy", characterKey))
end

function Tradewright:LedgerAverageUnitSellCopper(itemID, characterKey)
	return averageUnit(itemSide(self, itemID, "sell", characterKey))
end

--- `{ averageUnit, observationCount, lastUnit, lastAt }` of an item's purchases (optional characterKey filter).
function Tradewright:LedgerPurchaseStats(itemID, characterKey)
	return priceStats(itemSide(self, itemID, "buy", characterKey))
end

function Tradewright:LedgerSaleStats(itemID, characterKey)
	return priceStats(itemSide(self, itemID, "sell", characterKey))
end
