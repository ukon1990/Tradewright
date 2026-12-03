local _, Tradewright = ...

--- What the player's flips really made (offline-testable, no WoW API), from the ledger's auction events.
--- A flip is a purchase the ledger marked with `flip = true`: the item was on an Opportunities list when
--- it was bought. Sales of that item are matched to those purchases oldest first.
local FlipResultLogic = {}
Tradewright.FlipResultLogic = FlipResultLogic

local SECONDS_PER_DAY = 86400

-- Mail times are rough (a mail's age comes from the days it has left), so order is compared by day.
local function dayOf(event)
	return math.floor((tonumber(event.ts) or 0) / SECONDS_PER_DAY)
end

-- A won auction's mail is deleted by the game after 30 days; a note still waiting then is dropped, or
-- it would mark some later purchase of the item as a flip.
local NOTE_KEPT_SECONDS = 30 * SECONDS_PER_DAY

local function isFresh(note, now)
	return now - (tonumber(note.at) or 0) <= NOTE_KEPT_SECONDS
end

--- Remembers `quantity` units of an item bought as a flip for `copper` (nil when the game does not tell
--- the price), until the ledger sees the purchase in the mail: `flipBought[itemID] = { units, copper, at }`.
function FlipResultLogic.NoteBought(flipBought, itemID, quantity, copper, now)
	local note = flipBought[itemID]
	if not (note and isFresh(note, now)) then
		note = { units = 0, copper = 0 }
		flipBought[itemID] = note
	end
	note.units, note.copper, note.at = note.units + quantity, note.copper + (tonumber(copper) or 0), now
end

--- True when a collected purchase of `quantity` units was bought as a flip; those units and their
--- share of the gold then stop waiting in `flipBought`. A mail holds one won auction, so it is a flip
--- only when at least that many units are waiting.
function FlipResultLogic.TakeBought(flipBought, itemID, quantity, now)
	local note = flipBought and flipBought[itemID]
	if not note or not isFresh(note, now) or note.units < quantity then
		return false
	end
	local left = note.units - quantity
	note.copper = math.floor(note.copper * left / note.units + 0.5)
	note.units = left
	if left == 0 then
		flipBought[itemID] = nil
	end
	return true
end

--- Copper paid for flips whose mail is not collected yet.
function FlipResultLogic.WaitingCost(flipBought, now)
	local copper = 0
	for _, note in pairs(flipBought or {}) do
		if isFresh(note, now) then
			copper = copper + note.copper
		end
	end
	return copper
end

local function byTime(a, b)
	return (tonumber(a.ts) or 0) < (tonumber(b.ts) or 0)
end

-- One empty entry per item with at least one flip purchase: `{ [itemID] = { buys, sales, returned } }`.
local function flippedItems(events)
	local byItem = {}
	for _, event in ipairs(events) do
		if event.kind == "buy" and event.flip and event.itemID then
			byItem[event.itemID] = byItem[event.itemID] or { buys = {}, sales = {}, returned = {} }
		end
	end
	return byItem
end

-- Which list of an item's entry an event belongs in, or nil for events that say nothing about flips.
local LIST_OF_KIND = { sell = "sales", expired = "returned", cancelled = "returned" }

local function listFor(item, event)
	if event.kind == "buy" then
		return event.flip and item.buys or nil
	end
	return item[LIST_OF_KIND[event.kind]]
end

-- The events about flipped items, purchases and sales oldest first.
local function eventsOfFlippedItems(events)
	local byItem = flippedItems(events)
	for _, event in ipairs(events) do
		local item = byItem[event.itemID]
		local list = item and listFor(item, event)
		if list then
			list[#list + 1] = event
		end
	end
	for _, item in pairs(byItem) do
		table.sort(item.buys, byTime)
		table.sort(item.sales, byTime)
	end
	return byItem
end

-- One lot per flip purchase: the units still to sell and what each cost. Units the player wrote off
-- (`flipWrittenOff`, see CloseUnsold) are bought and paid for, but no sale is matched to them.
local function lotsOf(buys, row)
	local lots = {}
	for _, buy in ipairs(buys) do
		local quantity, total = tonumber(buy.quantity) or 0, tonumber(buy.totalCopper) or 0
		if quantity > 0 then
			local left = math.max(0, quantity - (tonumber(buy.flipWrittenOff) or 0))
			lots[#lots + 1] = { buy = buy, day = dayOf(buy), left = left, unitCost = total / quantity }
			row.boughtUnits, row.spent = row.boughtUnits + quantity, row.spent + total
			row.lastAt = math.max(row.lastAt, tonumber(buy.ts) or 0)
		end
	end
	return lots
end

-- Matches one sale against the lots bought on or before its day, oldest first. Units sold beyond the
-- flip purchases came from elsewhere (farmed, crafted) and are not counted.
local function matchSale(sale, lots, row)
	local units = tonumber(sale.quantity) or 1
	local netEach = (tonumber(sale.netCopper) or tonumber(sale.totalCopper) or 0) / units
	local saleDay = dayOf(sale)
	for _, lot in ipairs(lots) do
		if units <= 0 or lot.day > saleDay then
			break
		end
		local take = math.min(units, lot.left)
		lot.left, units = lot.left - take, units - take
		row.soldUnits = row.soldUnits + take
		row.earned = row.earned + take * netEach
		row.costOfSold = row.costOfSold + take * lot.unitCost
	end
end

local function countReturned(returned, firstLotDay)
	local count = 0
	for _, event in ipairs(returned) do
		if dayOf(event) >= firstLotDay then
			count = count + 1
		end
	end
	return count
end

local function round(copper)
	return math.floor(copper + 0.5)
end

local function newRow(itemID)
	return { itemID = itemID, boughtUnits = 0, spent = 0, soldUnits = 0, earned = 0, costOfSold = 0, lastAt = 0 }
end

-- The item's lots after its sales are matched to them; `row` collects the sums.
local function lotsAfterSales(item, row)
	local lots = lotsOf(item.buys, row)
	for _, sale in ipairs(item.sales) do
		matchSale(sale, lots, row)
	end
	return lots
end

local function itemRow(itemID, item)
	local row = newRow(itemID)
	local lots = lotsAfterSales(item, row)
	local heldUnits, heldCost = 0, 0
	for _, lot in ipairs(lots) do
		heldUnits, heldCost = heldUnits + lot.left, heldCost + lot.left * lot.unitCost
	end
	row.heldUnits, row.heldCost = heldUnits, round(heldCost)
	row.earned, row.costOfSold = round(row.earned), round(row.costOfSold)
	row.profit = row.earned - row.costOfSold
	row.cameBack = lots[1] and countReturned(item.returned, lots[1].day) or 0
	return row
end

--- The result of every flipped item, most profit first, and the totals over them.
--- A row: `{ itemID, boughtUnits, spent, soldUnits, earned, costOfSold, profit, heldUnits, heldCost,
--- cameBack, lastAt }`. `earned` is after the auction cut, `profit` is on the units sold, `heldCost` is
--- what the units still to sell cost, `cameBack` counts auctions of the item that returned unsold.
--- Totals: `{ profit, unsoldCost, heldUnits, boughtUnits, soldUnits }`. Copper is rounded to whole numbers.
--- Only the events given are read: once a flip purchase has left the ledger, a later sale of its units
--- is matched to a newer purchase of the item, if there is one.
function FlipResultLogic.Summarize(events)
	local rows, totals = {}, { profit = 0, unsoldCost = 0, heldUnits = 0, boughtUnits = 0, soldUnits = 0 }
	for itemID, item in pairs(eventsOfFlippedItems(events or {})) do
		local row = itemRow(itemID, item)
		rows[#rows + 1] = row
		totals.profit = totals.profit + row.profit
		totals.unsoldCost = totals.unsoldCost + row.heldCost
		totals.heldUnits = totals.heldUnits + row.heldUnits
		totals.boughtUnits = totals.boughtUnits + row.boughtUnits
		totals.soldUnits = totals.soldUnits + row.soldUnits
	end
	table.sort(rows, function(a, b)
		if a.profit ~= b.profit then
			return a.profit > b.profit
		end
		return a.itemID < b.itemID
	end)
	return rows, totals
end

--- Writes off what is left of an item's flips: the units still to sell are saved on their purchases
--- as `flipWrittenOff` and no longer count as still to sell. For flips the player used, gave away or
--- sold another way. Returns how many units were written off.
function FlipResultLogic.CloseUnsold(events, itemID)
	local item = eventsOfFlippedItems(events or {})[itemID]
	local units = 0
	for _, lot in ipairs(item and lotsAfterSales(item, newRow(itemID)) or {}) do
		if lot.left > 0 then
			lot.buy.flipWrittenOff = (tonumber(lot.buy.flipWrittenOff) or 0) + lot.left
			units = units + lot.left
		end
	end
	return units
end

return FlipResultLogic
