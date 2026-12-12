local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Holdings: everything each character carries and banks, and its gold, saved per character in the
-- inventory database (TradewrightInventoryDB.holdings). Unlike inventorySnapshot, which only
-- counts items of scanned recipes, this counts every item. The bags module reads it.
--
-- holdings[characterKey] = { name, seenAt, money, bags = { [itemID] = count },
--                            bank = { [itemID] = count }, bankSeenAt,
--                            boundInBank = { [itemID] = count }, fromSync }
-- fromSync: the copy came from another computer (PersonalRestoreLogic) and was not counted here since.
-- boundInBank counts the soulbound copies within `bank`: a bank slot can only be read while the
-- bank is open, and the inventory snapshot needs to know which banked copies cannot be sold.
--
-- The warband bank (retail) belongs to the whole account, so it is saved apart from the characters,
-- in the shape of a character that only has a bank:
-- TradewrightInventoryDB.warbandBank = { name, bank = { [itemID] = count }, bankSeenAt, money }

local BANK_SETTLE_SECONDS = 0.3
local bankOpen = false

--- Every character's holdings, keyed by character key.
function Tradewright:GetItemHoldings()
	if not self.inventoryDb then
		self:InitDB()
	end
	self.inventoryDb.holdings = self.inventoryDb.holdings or {}
	return self.inventoryDb.holdings
end

--- The logged-in character's holdings, created on first use.
function Tradewright:GetOwnItemHoldings()
	local holdings = self:GetItemHoldings()
	local key = self:GetCharacterKey()
	holdings[key] = holdings[key] or { bags = {}, bank = {} }
	holdings[key].name = UnitName("player") or key
	return holdings[key]
end

--- The other characters that hold `itemID` in their bags or bank, as saved when each was last
--- played: { { characterKey, quantity }, … } (unsorted).
function Tradewright:GetItemHoldersOnOtherCharacters(itemID)
	itemID = tonumber(itemID)
	local own = self:GetCharacterKey()
	local holders = {}
	for characterKey, held in pairs(self:GetItemHoldings()) do
		local quantity = (held.bags and held.bags[itemID] or 0) + (held.bank and held.bank[itemID] or 0)
		if characterKey ~= own and quantity > 0 then
			holders[#holders + 1] = { characterKey = characterKey, quantity = quantity }
		end
	end
	return holders
end

-- Item counts in `bagIDs` (default: the carried bags), by item ID; with `onlyBound`, soulbound copies only.
local function countItems(pe, bagIDs, onlyBound)
	local counts = {}
	pe:ForEachBagSlot(bagIDs, function(_, _, info)
		local itemID = info and tonumber(info.itemID)
		if itemID and (info.isBound or not onlyBound) then
			counts[itemID] = (counts[itemID] or 0) + (tonumber(info.stackCount) or 1)
		end
	end)
	return counts
end

-- The bank's containers: the classic bank and its bags, or the bank tabs, whichever the client has.
local function bankBagIDs(pe)
	local index = Enum and Enum.BagIndex or {}
	local ids = {}
	if index.Bank then
		ids[#ids + 1] = index.Bank
	end
	for tab = 1, 9 do
		local id = index["CharacterBankTab_" .. tab]
		if id then
			ids[#ids + 1] = id
		end
	end
	if not index.CharacterBankTab_1 then
		local first = pe:GetLastBagIndex() + 1
		for bag = first, first + (tonumber(NUM_BANKBAGSLOTS) or 7) - 1 do
			ids[#ids + 1] = bag
		end
	end
	return ids
end

local function countOf(counts, itemID)
	return counts and counts[itemID] or 0
end

-- The warband bank's items as seen by one character: it is shared, so only the logged-in one counts them.
local function warbandItemsOf(pe, characterKey)
	local warband = characterKey == pe:GetCharacterKey() and pe:GetWarbandHoldings()
	return warband and warband.bank or {}
end

-- One item of a character's holdings in the shape of an inventorySnapshot entry.
local function holdingEntry(pe, characterKey, held, itemID)
	local bags, bank = countOf(held.bags, itemID), countOf(held.bank, itemID)
	local warband = warbandItemsOf(pe, characterKey)[itemID] or 0
	local bound = countOf(held.boundInBank, itemID)
	return { bags = bags, bank = bank, warband = warband, total = bags + bank + warband, unsellable = math.min(bound, bank) }
end

-- The character's holdings when they stand in for its inventory snapshot, else nil: the snapshot only
-- counts items of recipes scanned on this computer, so it is empty or old after a sync from another one.
local function holdingsInsteadOfSnapshot(pe, characterKey, characterData)
	local held = pe:GetItemHoldings()[characterKey]
	local snapshot = characterData.inventorySnapshot
	local scannedHere = snapshot and type(snapshot.items) == "table" and next(snapshot.items) ~= nil
	if held and (held.fromSync or not scannedHere) then
		return held
	end
	return nil
end

--- What a character has of one item, { bags, bank, warband, total, unsellable }, or nil.
function Tradewright:GetInventoryEntry(characterKey, characterData, itemID)
	local held = holdingsInsteadOfSnapshot(self, characterKey, characterData)
	if held then
		local entry = holdingEntry(self, characterKey, held, tonumber(itemID))
		return entry.total > 0 and entry or nil
	end
	local items = characterData.inventorySnapshot and characterData.inventorySnapshot.items
	return items and items[tostring(itemID)]
end

--- A character's inventory in the shape of inventorySnapshot, or nil when nothing is known of it.
function Tradewright:GetInventorySnapshot(characterKey, characterData)
	local held = holdingsInsteadOfSnapshot(self, characterKey, characterData)
	if not held then
		return characterData.inventorySnapshot
	end
	local snapshot = { capturedAt = held.seenAt, items = {}, itemTypesTracked = 0, itemTypesWithStock = 0, totalQuantity = 0 }
	for _, counts in ipairs({ held.bags or {}, held.bank or {}, warbandItemsOf(self, characterKey) }) do
		for itemID, count in pairs(counts) do
			if not snapshot.items[tostring(itemID)] then
				snapshot.items[tostring(itemID)] = holdingEntry(self, characterKey, held, itemID)
				snapshot.itemTypesTracked = snapshot.itemTypesTracked + 1
			end
			snapshot.totalQuantity = snapshot.totalQuantity + count
		end
	end
	snapshot.itemTypesWithStock = snapshot.itemTypesTracked
	return snapshot
end

-- What any character or the warband bank holds, as a set: asked for every item name the addon
-- resolves, so it is built once and dropped whenever the holdings are saved or restored.
local ownedItems

--- True when any character (or the warband bank) holds `itemID`.
function Tradewright:IsItemOwned(itemID)
	if not ownedItems then
		ownedItems = self.InventoryFormatLogic.OwnedItems(self:GetItemHoldings(), self:GetWarbandHoldings())
	end
	return ownedItems[tonumber(itemID)] == true
end

--- Item IDs any stored character has in bags, bank or warband bank, from the inventory snapshots
--- (the Market's "Owned" filter).
function Tradewright:GetOwnedItemSet()
	local owned = {}
	for _, row in ipairs(self:BuildHeldItemRows()) do
		if (tonumber(row.total) or 0) > 0 and row.itemID then
			owned[tonumber(row.itemID)] = true
		end
	end
	return owned
end

--- After the holdings changed: the next IsItemOwned works out the set again.
function Tradewright:ForgetOwnedItems()
	ownedItems = nil
end

--- Save what the logged-in character carries, and its gold.
function Tradewright:SaveBagHoldings()
	local own = self:GetOwnItemHoldings()
	ownedItems = nil
	own.bags = countItems(self)
	own.money = GetMoney()
	own.seenAt = time()
	own.fromSync = nil
end

--- Save the bank's contents. Does nothing unless the bank is open.
function Tradewright:SaveBankHoldings()
	if not bankOpen then
		return
	end
	local own = self:GetOwnItemHoldings()
	ownedItems = nil
	own.bank = countItems(self, bankBagIDs(self))
	own.boundInBank = countItems(self, bankBagIDs(self), true)
	own.bankSeenAt = time()
end

--- The saved warband bank, or nil when it was never seen (always nil on Forever).
function Tradewright:GetWarbandHoldings()
	if not self.inventoryDb then
		self:InitDB()
	end
	return self.inventoryDb.warbandBank
end

-- The warband bank tabs this account has bought; none on a client without a warband bank.
local function warbandBagIDs()
	local index, ids = Enum and Enum.BagIndex or {}, {}
	for tab = 1, 8 do
		local id = index["AccountBankTab_" .. tab]
		if id and (C_Container.GetContainerNumSlots(id) or 0) > 0 then
			ids[#ids + 1] = id
		end
	end
	return ids
end

function Tradewright:IsBankOpen()
	return bankOpen
end

--- The containers of the logged-in character's bank, and of the warband bank (none on Forever).
function Tradewright:GetBankBagIDs()
	return bankBagIDs(self)
end

function Tradewright:GetWarbandBagIDs()
	return warbandBagIDs()
end

local function warbandMoney()
	local account = Enum and Enum.BankType and Enum.BankType.Account
	return account and C_Bank and C_Bank.FetchDepositedMoney and tonumber(C_Bank.FetchDepositedMoney(account)) or nil
end

--- Save the warband bank's contents and gold. Does nothing unless the bank is open and has tabs.
function Tradewright:SaveWarbandHoldings()
	local bagIDs = bankOpen and warbandBagIDs() or {}
	if #bagIDs == 0 then
		return
	end
	self:GetItemHoldings() -- makes sure the database is loaded
	ownedItems = nil
	self.inventoryDb.warbandBank = {
		name = L["Warband bank"], bank = countItems(self, bagIDs), bankSeenAt = time(), money = warbandMoney(),
	}
end

local handlers = {}

function handlers.PLAYER_LOGIN(pe)
	pe:SaveBagHoldings()
end

function handlers.BAG_UPDATE_DELAYED(pe)
	pe:SaveBagHoldings()
	pe:SaveBankHoldings()
	pe:SaveWarbandHoldings()
end

function handlers.PLAYER_MONEY(pe)
	pe:GetOwnItemHoldings().money = GetMoney()
end

function handlers.BANKFRAME_OPENED(pe)
	bankOpen = true
	-- The bank's slots fill in just after the frame opens.
	C_Timer.After(BANK_SETTLE_SECONDS, function()
		pe:SaveBankHoldings()
		pe:SaveWarbandHoldings()
		if pe.RequestBagWindowRefresh then
			pe:RequestBagWindowRefresh()
		end
	end)
end

function handlers.BANKFRAME_CLOSED()
	bankOpen = false
end

function handlers.PLAYERBANKSLOTS_CHANGED(pe)
	pe:SaveBankHoldings()
end

function handlers.PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED(pe)
	pe:SaveWarbandHoldings()
end

function handlers.ACCOUNT_MONEY(pe)
	pe:SaveWarbandHoldings()
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	handlers[event](Tradewright)
end)
for event in pairs(handlers) do
	-- Not every client has every event.
	pcall(events.RegisterEvent, events, event)
end
