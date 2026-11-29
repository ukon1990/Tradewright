local _, Tradewright = ...

-- The disenchant list behind the Disenchant window (Tradewright_SalvageWindow.lua): the items the
-- player chose to destroy, in the order chosen, matched against the bag slots that hold them. The
-- window's button destroys the next one per press; the game allows no more than that.
-- No WoW API here: the window passes the bag slots in.
--
-- A queue is a list of item IDs, each once. A bag slot is `{ bag, slot, itemID, count, locked }`;
-- a slot is locked while the game works on its item (the one being disenchanted).

local SalvageQueueLogic = {}

local function indexOf(queue, itemID)
	for index, queued in ipairs(queue) do
		if queued == itemID then
			return index
		end
	end
	return nil
end

--- Adds `itemID` at the end; false when it was already on the list.
function SalvageQueueLogic.Add(queue, itemID)
	if indexOf(queue, itemID) then
		return false
	end
	queue[#queue + 1] = itemID
	return true
end

function SalvageQueueLogic.Remove(queue, itemID)
	local index = indexOf(queue, itemID)
	if index then
		table.remove(queue, index)
	end
end

function SalvageQueueLogic.Has(queue, itemID)
	return indexOf(queue, itemID) ~= nil
end

-- Copies per item and the first slot of each that the game is not working on.
local function slotsByItem(slots)
	local byItem = {}
	for _, slot in ipairs(slots) do
		local held = byItem[slot.itemID] or { count = 0 }
		held.count = held.count + (slot.count or 1)
		if not slot.locked and not held.bag then
			held.bag, held.slot = slot.bag, slot.slot
		end
		byItem[slot.itemID] = held
	end
	return byItem
end

--- One row per listed item still in the bags, in list order: `{ itemID, count, bag, slot, skipped }`.
--- `bag` and `slot` are nil while every copy is locked; `skipped` is the reason `skipReason(itemID)`
--- gives, or nil. Items with no copy left (destroyed, moved or sold) leave the list.
function SalvageQueueLogic.Rows(queue, slots, skipReason)
	local byItem, rows = slotsByItem(slots), {}
	for index = #queue, 1, -1 do
		if not byItem[queue[index]] then
			table.remove(queue, index)
		end
	end
	for _, itemID in ipairs(queue) do
		local held = byItem[itemID]
		rows[#rows + 1] = { itemID = itemID, count = held.count, bag = held.bag, slot = held.slot, skipped = skipReason(itemID) }
	end
	return rows
end

--- The first row the button can destroy now, or nil.
function SalvageQueueLogic.Next(rows)
	for _, row in ipairs(rows) do
		if not row.skipped and row.bag then
			return row
		end
	end
	return nil
end

--- The button's macro: cast the spell, then pick the item in `bag` `slot` as its target. The spell
--- name is the game's own (localized), as /cast takes names.
function SalvageQueueLogic.MacroText(spellName, bag, slot)
	return string.format("/cast %s\n/use %d %d", spellName, bag, slot)
end

Tradewright.SalvageQueueLogic = SalvageQueueLogic
