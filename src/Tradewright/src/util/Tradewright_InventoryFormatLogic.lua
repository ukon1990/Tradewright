local _, Tradewright = ...

--- The steps that bring a saved inventory file (`TradewrightInventoryDB`) up to the newest format,
--- and the rules for what it keeps. No WoW API.
local InventoryFormatLogic = {}
Tradewright.InventoryFormatLogic = InventoryFormatLogic

-- Quantity fields of a character's row, short and as early versions named them.
local COUNT_FIELDS = { "b", "k", "w", "t", "bags", "bank", "warband", "total" }

local function hasEntries(t)
	return type(t) == "table" and next(t) ~= nil
end

local function anyCount(latestByChar)
	for _, row in pairs(latestByChar or {}) do
		for _, field in ipairs(COUNT_FIELDS) do
			if type(row) == "table" and (tonumber(row[field]) or 0) ~= 0 then
				return true
			end
		end
	end
	return false
end

local function latestValue(store)
	return tonumber(type(store) == "table" and type(store.latest) == "table" and store.latest.value) or 0
end

--- True when an item's history (`itemHistory[itemID]`) has nothing to show: no crafting or quantity
--- buckets, no crafting price, and every character's count at zero. Such an entry is left behind
--- by an item the player no longer has; it comes back the next time the item is owned.
function InventoryFormatLogic.IsEmptyItemHistory(row)
	for key in pairs(row) do
		if key ~= "crafting" and key ~= "quantity" then
			return false
		end
	end
	local crafting, quantity = row.crafting or {}, row.quantity or {}
	if hasEntries(crafting.buckets) or latestValue(crafting) ~= 0 then
		return false
	end
	return not (hasEntries(quantity.buckets) or anyCount(quantity.latestByChar) or latestValue(quantity) ~= 0)
end

local function addHeld(owned, place)
	for itemID, count in pairs(type(place) == "table" and place or {}) do
		if (tonumber(count) or 0) > 0 and tonumber(itemID) then
			owned[tonumber(itemID)] = true
		end
	end
end

--- The items any character (or the warband bank) holds, as `TradewrightInventoryDB.holdings` saved
--- them: `{ [itemID] = true }`.
function InventoryFormatLogic.OwnedItems(holdings, warbandBank)
	local owned = {}
	for _, held in pairs(holdings or {}) do
		addHeld(owned, held.bags)
		addHeld(owned, held.bank)
	end
	addHeld(owned, type(warbandBank) == "table" and warbandBank.bank)
	return owned
end

-- Item history entries with nothing in them go: they grew with every item the player ever owned.
-- Remembered item names all stay: one may belong to an item still listed or to sale mail not
-- opened yet, and the mail names the item without its id. New names are only learned for owned
-- items (LearnItemName), so the list no longer grows with every item the addon shows.
local function trimInventory(saved)
	for itemKey, row in pairs(saved.itemHistory or {}) do
		if type(row) ~= "table" or InventoryFormatLogic.IsEmptyItemHistory(row) then
			saved.itemHistory[itemKey] = nil
		end
	end
end

InventoryFormatLogic.STEPS = { trimInventory }
Tradewright.SavedFormatLogic.STEPS.TradewrightInventoryDB = InventoryFormatLogic.STEPS

local function compareItemHistory(before, after, problems)
	local kept = after.itemHistory or {}
	for itemKey, row in pairs(before.itemHistory or {}) do
		if type(row) == "table" and not InventoryFormatLogic.IsEmptyItemHistory(row) and not kept[itemKey] then
			problems[#problems + 1] = "item history of " .. tostring(itemKey) .. " was dropped"
		end
	end
end

local function compareItemNames(before, after, problems)
	local oldNames = type(before.ledger) == "table" and before.ledger.itemIDsByName or {}
	local newNames = type(after.ledger) == "table" and after.ledger.itemIDsByName or {}
	for name, itemID in pairs(oldNames) do
		if newNames[name] ~= itemID then
			problems[#problems + 1] = "the item name " .. name .. " was dropped"
		end
	end
end

--- For the storage report's migration check: what the inventory views read and the step dropped,
--- added to `problems` (an item history with content, a remembered item name).
function InventoryFormatLogic.CompareForReaders(before, after, problems)
	compareItemHistory(before, after, problems)
	compareItemNames(before, after, problems)
end

return InventoryFormatLogic
