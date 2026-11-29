local _, Tradewright = ...

--- Pure helpers for the salvage log: every disenchant, prospect and mill the player made, with the
--- prices of the full scan nearest to it, for the History view of the Destroying tab. No WoW API.
---
--- An entry, kept short as there can be thousands in the saved file:
---   { t = time, a = action, id = destroyed itemID, n = how many were destroyed, c = casts,
---     who = characterKey, r = { [itemID] = quantity received },
---     w = what one destroyed item would have sold for, p = { [itemID] = what one received item is worth },
---     pt = when the full scan behind `w` and `p` ended (nil: no full scan yet) }
--- Prices are whole copper: every different number is a constant in the saved file (see AGENTS.md).
local SalvageLogLogic = {}
Tradewright.SalvageLogLogic = SalvageLogLogic

local DAY = 86400
SalvageLogLogic.KEEP_DAYS = 180
SalvageLogLogic.MAX_ENTRIES = 2000

local function wholeCopper(copper)
	return copper and copper > 0 and math.floor(copper + 0.5) or nil
end

--- Sets the entry's prices from `priceOf(itemID)` (copper or nil) and notes the scan they belong to.
function SalvageLogLogic.Price(entry, priceOf, scanAt)
	entry.w = wholeCopper(priceOf(entry.id))
	entry.p = {}
	for itemID in pairs(entry.r) do
		entry.p[itemID] = wholeCopper(priceOf(itemID))
	end
	entry.pt = scanAt
end

--- Whether a full scan ended at `scanAt` is nearer to the entry than the scan its prices come from,
--- counting scans before and after it alike.
function SalvageLogLogic.IsNearer(entry, scanAt)
	return scanAt ~= nil and (entry.pt == nil or math.abs(scanAt - entry.t) < math.abs(entry.pt - entry.t))
end

--- Gives every entry nearer to the scan that ended at `scanAt` that scan's prices. Returns how many changed.
function SalvageLogLogic.Reprice(log, scanAt, priceOf)
	local changed = 0
	for _, entry in ipairs(log) do
		if SalvageLogLogic.IsNearer(entry, scanAt) then
			SalvageLogLogic.Price(entry, priceOf, scanAt)
			changed = changed + 1
		end
	end
	return changed
end

--- Drops entries older than KEEP_DAYS, then the oldest beyond MAX_ENTRIES. The log is oldest first.
function SalvageLogLogic.Prune(log, now)
	local cutoff = now - SalvageLogLogic.KEEP_DAYS * DAY
	local drop = 0
	while log[drop + 1] and (log[drop + 1].t < cutoff or #log - drop > SalvageLogLogic.MAX_ENTRIES) do
		drop = drop + 1
	end
	if drop > 0 then
		for index = 1, #log do
			log[index] = log[index + drop]
		end
	end
end

--- Adds an entry at the end and prunes the log.
function SalvageLogLogic.Add(log, entry, now)
	log[#log + 1] = entry
	SalvageLogLogic.Prune(log, now)
end

--- What an entry made: `{ itemWorth, gotWorth, profit, unpriced }` in copper, `unpriced` counting the
--- received items with no price (they count as nothing).
function SalvageLogLogic.Worth(entry)
	local gotWorth, unpriced = 0, 0
	for itemID, quantity in pairs(entry.r) do
		local each = entry.p and entry.p[itemID]
		if each then
			gotWorth = gotWorth + each * quantity
		else
			unpriced = unpriced + 1
		end
	end
	local itemWorth = (entry.w or 0) * entry.n
	return { itemWorth = itemWorth, gotWorth = gotWorth, profit = gotWorth - itemWorth, unpriced = unpriced }
end

--- The entries of `action` (nil: all) made at `since` or later, newest first.
function SalvageLogLogic.Filter(log, action, since)
	local entries = {}
	for index = #log, 1, -1 do
		local entry = log[index]
		if (not action or entry.a == action) and entry.t >= (since or 0) then
			entries[#entries + 1] = entry
		end
	end
	return entries
end

--- Totals over `entries`: `{ casts, castsByAction = { [action] = casts }, itemWorth, gotWorth, profit,
--- losses, differentItems }`, `losses` counting the entries that made less than the items were worth.
function SalvageLogLogic.Summarize(entries)
	local summary = { casts = 0, castsByAction = {}, itemWorth = 0, gotWorth = 0, profit = 0, losses = 0, differentItems = 0 }
	local seen = {}
	for _, entry in ipairs(entries) do
		local worth = SalvageLogLogic.Worth(entry)
		summary.casts = summary.casts + entry.c
		summary.castsByAction[entry.a] = (summary.castsByAction[entry.a] or 0) + entry.c
		summary.itemWorth = summary.itemWorth + worth.itemWorth
		summary.gotWorth = summary.gotWorth + worth.gotWorth
		summary.profit = summary.profit + worth.profit
		summary.losses = summary.losses + (worth.profit < 0 and 1 or 0)
		if not seen[entry.id] then
			seen[entry.id], summary.differentItems = true, summary.differentItems + 1
		end
	end
	return summary
end

local function newItemRow(entry)
	return { itemID = entry.id, action = entry.a, casts = 0, items = 0, profit = 0, lastAt = entry.t,
		received = {}, castsWith = {}, entries = {} }
end

-- Adds one entry to its item's row. `castsWith` counts the entries each received item came in.
local function addToItemRow(row, entry, profit)
	row.casts = row.casts + entry.c
	row.items = row.items + entry.n
	row.profit = row.profit + profit
	row.lastAt = math.max(row.lastAt, entry.t)
	row.best = math.max(row.best or profit, profit)
	row.worst = math.min(row.worst or profit, profit)
	for itemID, quantity in pairs(entry.r) do
		row.received[itemID] = (row.received[itemID] or 0) + quantity
		row.castsWith[itemID] = (row.castsWith[itemID] or 0) + 1
	end
	table.insert(row.entries, 1, { t = entry.t, profit = profit })
end

--- One row per destroyed item and action over `entries` (newest first): `{ itemID, action, casts,
--- items, profit, profitEach (per cast), lastAt, best, worst, received = { [itemID] = quantity },
--- castsWith = { [itemID] = entries it came in }, entries = { { t, profit } } oldest first }`.
function SalvageLogLogic.ByItem(entries)
	local rows, byKey = {}, {}
	for _, entry in ipairs(entries) do
		local key = entry.a .. ":" .. tostring(entry.id)
		local row = byKey[key]
		if not row then
			row = newItemRow(entry)
			byKey[key], rows[#rows + 1] = row, row
		end
		addToItemRow(row, entry, SalvageLogLogic.Worth(entry).profit)
	end
	for _, row in ipairs(rows) do
		row.profitEach = row.casts > 0 and row.profit / row.casts or 0
	end
	return rows
end
