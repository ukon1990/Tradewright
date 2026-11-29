local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The History view of the Destroying tab (Tradewright_SalvageTab.lua): what the characters
-- disenchanted, prospected and milled, from the salvage log (Tradewright_SalvageLog.lua), either one
-- row per destroy or one row per item. Profit is what the received items were worth less what the
-- destroyed items would have sold for, both at the full scan nearest the destroy.

local SalvageLogLogic = Tradewright.SalvageLogLogic

local HOUR, DAY = 3600, 86400
-- Prices from a scan this far from the destroy are shown in orange.
local FAR_PRICES_SEC = 6 * HOUR
local DAY_CHOICES = { 7, 30, 0 }
local DAY_LABELS = { [7] = L["Last 7 days"], [30] = L["Last 30 days"], [0] = L["All saved"] }
local DONE_BY = { disenchant = L["Disenchanted by %s · %s"], prospect = L["Prospected by %s · %s"], mill = L["Milled by %s · %s"] }

local function money(pe, copper)
	return copper and pe:FormatCopperShort(copper) or "-"
end

local function layout(pe)
	return pe:GetSetting("salvage.historyLayout", "each")
end

-- "18 min", "5 h", "3 days".
local function spanText(seconds)
	if seconds < HOUR then
		return string.format(L["%d min"], math.floor(seconds / 60))
	elseif seconds < 2 * DAY then
		return string.format(L["%d h"], math.floor(seconds / HOUR))
	end
	return string.format(L["%d days"], math.floor(seconds / DAY))
end

-- "4 Strange Dust, 1 Lesser Astral Essence", the most first.
local function receivedText(pe, received)
	local items = {}
	for itemID, quantity in pairs(received) do
		items[#items + 1] = { itemID = itemID, quantity = quantity }
	end
	table.sort(items, function(a, b) return a.quantity > b.quantity end)
	for index, item in ipairs(items) do
		items[index] = item.quantity .. " " .. pe:GetItemDisplayName(item.itemID)
	end
	return table.concat(items, ", ")
end

local function characterName(characterKey)
	return (tostring(characterKey or "?"):match("^[^-]+")) or "?"
end

local history = {
	id = "history", label = L["History"], hideRowsWhenNone = false,
	emptyTitle = L["Nothing destroyed yet"],
	emptyHint = L["What you disenchant, prospect or mill shows here with what it made. Destroys from before this version were not saved."],
	selectHint = L["Click a row to see what it gave and the prices behind it."],
}

-- One row per destroy, the entry and its worth side by side.
local function destroyRows(entries)
	local rows = {}
	for index, entry in ipairs(entries) do
		local worth = SalvageLogLogic.Worth(entry)
		rows[index] = { itemID = entry.id, entry = entry, itemWorth = worth.itemWorth, gotWorth = worth.gotWorth, profit = worth.profit,
			priceAge = entry.pt and math.abs(entry.pt - entry.t) or nil }
	end
	return rows
end

function history.getRows(pe)
	if not pe.GetSalvageLogEntries then
		return {}, SalvageLogLogic.Summarize({})
	end
	local action = pe:GetSetting("salvage.historyAction", "all")
	local days = tonumber(pe:GetSetting("salvage.historyDays", 30)) or 30
	local entries = pe:GetSalvageLogEntries(action ~= "all" and action or nil, days > 0 and (pe:Now() - days * DAY) or nil)
	local summary = SalvageLogLogic.Summarize(entries)
	if layout(pe) == "item" then
		return SalvageLogLogic.ByItem(entries), summary
	end
	return destroyRows(entries), summary
end

local function actionColumn(pe, getAction)
	return {
		id = "action", label = L["Action"], width = 80, sortable = true, defaultSort = "asc",
		sortValue = function(row) return getAction(row) end,
		getText = function(row) return pe.SalvageActionLabel[getAction(row)] or "" end,
	}
end

local function priceAgeColumn(pe)
	return {
		id = "priceAge", label = L["Price age"], justifyH = "RIGHT", width = 66, sortable = true, defaultSort = "desc",
		sortValue = function(row) return row.priceAge or math.huge end,
		getText = function(row)
			if not row.priceAge then
				return pe:Colorize(L["no scan"], "textMuted")
			end
			return pe:Colorize(spanText(row.priceAge), row.priceAge > FAR_PRICES_SEC and "warning" or "textPrimary")
		end,
	}
end

local function destroyColumns(pe)
	return {
		{
			id = "when", label = L["When"], width = 96, sortable = true, defaultSort = "desc",
			sortValue = function(row) return row.entry.t end,
			getText = function(row) return pe:FormatScanTimestamp(row.entry.t) end,
		},
		pe:ItemColumn({ width = 200, minWidth = 140, flex = 1, getDetail = function(row) return "→ " .. receivedText(pe, row.entry.r) end }),
		actionColumn(pe, function(row) return row.entry.a end),
		pe:MoneyColumn({ id = "itemWorth", label = L["Item worth"], width = 76 }),
		pe:MoneyColumn({ id = "gotWorth", label = L["Materials worth"], width = 76 }),
		pe:MoneyColumn({ id = "profit", label = L["Profit"], width = 76 }),
		priceAgeColumn(pe),
	}, "when"
end

local function itemColumns(pe)
	return {
		pe:ItemColumn({ width = 200, minWidth = 140, flex = 1, getDetail = function(row) return receivedText(pe, row.received) end }),
		actionColumn(pe, function(row) return row.action end),
		pe:NumberColumn({ id = "casts", label = L["Times"], width = 44, format = tostring }),
		pe:NumberColumn({ id = "items", label = L["Items"], width = 44, format = tostring }),
		pe:MoneyColumn({ id = "profitEach", label = L["Profit each"], width = 76 }),
		pe:MoneyColumn({ id = "profit", label = L["Total profit"], width = 80 }),
		{
			id = "lastAt", label = L["Last"], width = 96, sortable = true, defaultSort = "desc",
			sortValue = function(row) return row.lastAt end,
			getText = function(row) return pe:FormatScanTimestamp(row.lastAt) end,
		},
	}, "profit"
end

--- The columns of the chosen layout and the column they sort by at first.
function history.columns(pe)
	if layout(pe) == "item" then
		return itemColumns(pe)
	end
	return destroyColumns(pe)
end

function history.columnsKey(pe)
	return layout(pe)
end

function history.sameRow(a, b)
	if a.entry or b.entry then
		return a.entry == b.entry
	end
	return a.itemID == b.itemID and a.action == b.action
end

function history.subtitle(pe, row)
	if row.entry then
		return string.format(DONE_BY[row.entry.a] or "%s · %s", characterName(row.entry.who), pe:FormatScanTimestamp(row.entry.t))
	end
	return string.format(L["%s %d times · %d items"], pe.SalvageActionLabel[row.action] or "", row.casts, row.items)
end

local function scanRows(pe, entry)
	if not entry.pt then
		return { { L["Prices from the full scan"], L["No full scan yet"], "warning" } }
	end
	return {
		{ L["Prices from the full scan"], pe:FormatScanTimestamp(entry.pt) },
		{ entry.pt < entry.t and L["Before the destroy"] or L["After the destroy"], spanText(math.abs(entry.pt - entry.t)),
			math.abs(entry.pt - entry.t) > FAR_PRICES_SEC and "warning" or "textPrimary" },
	}
end

-- Prospecting and milling take several of a stack per cast; disenchanting takes one item.
local ITEMS_PER_CAST = { mill = L["Herbs per mill"], prospect = L["Ore per prospect"] }
local PER_ITEM = { mill = L["%s a herb"], prospect = L["%s an ore"] }

local function destroyDetail(pe, row)
	local entry = row.entry
	local rows = {}
	if ITEMS_PER_CAST[entry.a] then
		rows[1] = { ITEMS_PER_CAST[entry.a], string.format("%.1f", entry.n / entry.c) }
	end
	local itemLabel = entry.n > 1 and string.format(L["Item worth, %d items"], entry.n) or L["Item worth"]
	rows[#rows + 1] = { L["Materials worth"], money(pe, row.gotWorth) }
	rows[#rows + 1] = { itemLabel, money(pe, row.itemWorth) }
	rows[#rows + 1] = { L["Profit"], money(pe, row.profit), row.profit < 0 and "danger" or "success" }
	for _, scanRow in ipairs(scanRows(pe, entry)) do
		rows[#rows + 1] = scanRow
	end
	return rows
end

local function itemDetail(pe, row)
	local rows = {}
	if ITEMS_PER_CAST[row.action] and row.casts > 0 then
		rows[1] = { ITEMS_PER_CAST[row.action], string.format("%.1f", row.items / row.casts) }
	end
	rows[#rows + 1] = { L["Total profit"], money(pe, row.profit), row.profit < 0 and "danger" or "success" }
	rows[#rows + 1] = { L["Profit each"], money(pe, row.profitEach) }
	rows[#rows + 1] = { L["Best"], money(pe, row.best) }
	rows[#rows + 1] = { L["Worst"], money(pe, row.worst) }
	return rows
end

function history.detailRows(pe, row)
	return row.entry and destroyDetail(pe, row) or itemDetail(pe, row)
end

-- ---------- what the destroys gave, under the bars ----------

local GAVE_HEADING = { disenchant = L["This disenchant gave"], prospect = L["This prospect gave"], mill = L["This mill gave"] }
local AVERAGE_HEADING = { disenchant = L["One disenchant gave, on average"], prospect = L["One prospect gave, on average"],
	mill = L["One mill gave, on average"] }

local function byQuantity(rows)
	table.sort(rows, function(a, b) return a[4] > b[4] end)
	return rows
end

-- One destroy: "13 × Argentleaf Pigment · 1.30 a herb" and what they were worth at its prices.
local function destroyGave(pe, entry)
	local rows = {}
	for itemID, quantity in pairs(entry.r) do
		local label = quantity .. " × " .. pe:GetItemDisplayName(itemID)
		if PER_ITEM[entry.a] and entry.n > 1 then
			label = label .. " · " .. string.format(PER_ITEM[entry.a], string.format("%.2f", quantity / entry.n))
		end
		local each = entry.p and entry.p[itemID]
		rows[#rows + 1] = { label, each and money(pe, each * quantity) or L["no price"], nil, quantity }
	end
	return byQuantity(rows)
end

-- Per item: "Argentleaf Pigment · 98%" and "13.8 · 1.30 a herb": what one cast gave on average,
-- the share of destroys that gave it, and per herb or ore where a cast takes several.
local function averageGave(pe, row)
	local rows = {}
	for itemID, quantity in pairs(row.received) do
		local each = string.format("%.1f", quantity / row.casts)
		if PER_ITEM[row.action] then
			each = each .. " · " .. string.format(PER_ITEM[row.action], string.format("%.2f", quantity / row.items))
		end
		local share = pe:FormatPercent(row.castsWith[itemID] / #row.entries)
		rows[#rows + 1] = { pe:GetItemDisplayName(itemID) .. " · " .. share, each, nil, quantity }
	end
	return byQuantity(rows)
end

local function gaveList(pe, row)
	if row.entry then
		return GAVE_HEADING[row.entry.a], destroyGave(pe, row.entry),
			L["A full scan nearer to the destroy takes over these prices, also one made after it."]
	end
	return AVERAGE_HEADING[row.action], averageGave(pe, row),
		L["The share is how many of your destroys gave the material. Profit each is per cast, at the full scan nearest each destroy."]
end

function history.tooltipPairs(pe, row)
	if row.entry then
		return { { L["Item worth"], money(pe, row.itemWorth) }, { L["Materials worth"], money(pe, row.gotWorth) }, { L["Profit"], money(pe, row.profit) } }
	end
	return { { L["Times"], tostring(row.casts) }, { L["Total profit"], money(pe, row.profit) } }
end

function history.footer(pe, rows)
	if layout(pe) == "item" then
		return L["Profit each: the average per cast"], string.format(L["%d different items"], #rows)
	end
	return L["Price age: time between the destroy and the full scan its prices come from"], string.format(L["%d destroys"], #rows)
end

-- The four tiles, as SalvageTiles.ShowSpecs takes them: label, value, note, colour, tooltip lines.
function history.tileSpecs(pe, summary)
	local byAction = {}
	for action, casts in pairs(summary.castsByAction) do
		byAction[#byAction + 1] = { pe.SalvageActionLabel[action] or action, tostring(casts) }
	end
	local share = summary.itemWorth > 0 and summary.profit / summary.itemWorth or nil
	local profitNote = string.format(L["%s · %d at a loss"], pe:FormatSignedPercent(share), summary.losses)
	return {
		{ L["Destroys"], tostring(summary.casts), string.format(L["Of %d different items"], summary.differentItems), "textPrimary", byAction },
		{ L["Items were worth"], money(pe, summary.itemWorth), L["What selling them would have got"], "textPrimary" },
		{ L["Materials worth"], money(pe, summary.gotWorth), L["At the full scan nearest each destroy"], "textPrimary" },
		{ L["Profit"], money(pe, summary.profit), profitNote, summary.profit < 0 and "danger" or "success" },
	}
end

-- The per-item side pane draws one bar per destroy, oldest at the left, up for profit and down for
-- a loss, from a zero line placed by the largest profit and loss. Only the latest ones fit.
local MAX_BARS = 40
local BARS_HEIGHT = 56
local BAR_GAP = 1
local LIST_LINE_HEIGHT = 16

local function showBarTooltip(bar)
	GameTooltip:SetOwner(bar, "ANCHOR_TOP")
	GameTooltip:AddDoubleLine(bar.pe:FormatScanTimestamp(bar.at), money(bar.pe, bar.profit), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:Show()
end

-- A bar is a column the height of the strip, so its whole column shows the tooltip.
local function takeBar(pe, strip, index)
	local bar = strip.bars[index]
	if not bar then
		bar = CreateFrame("Frame", nil, strip)
		bar.pe = pe
		bar.fill = bar:CreateTexture(nil, "ARTWORK")
		bar:EnableMouse(true)
		bar:SetScript("OnEnter", showBarTooltip)
		bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
		strip.bars[index] = bar
	end
	return bar
end

-- The index of the first entry drawn, and the largest profit and loss from there on (0 at least).
local function barRange(entries)
	local first, high, low = math.max(1, #entries - MAX_BARS + 1), 0, 0
	for index = first, #entries do
		high, low = math.max(high, entries[index].profit), math.min(low, entries[index].profit)
	end
	return first, high, low
end

-- `scale` = { barWidth, perCopper, zeroY }.
local function placeBar(pe, bar, index, entry, scale)
	local color = pe:GetTheme()[entry.profit < 0 and "danger" or "success"]
	bar.at, bar.profit = entry.t, entry.profit
	bar:SetPoint("TOPLEFT", (index - 1) * (scale.barWidth + BAR_GAP), 0)
	bar:SetSize(scale.barWidth, BARS_HEIGHT)
	bar.fill:SetColorTexture(color.r, color.g, color.b, 0.85)
	bar.fill:ClearAllPoints()
	bar.fill:SetPoint(entry.profit < 0 and "TOPLEFT" or "BOTTOMLEFT", bar, "BOTTOMLEFT", 0, scale.zeroY)
	bar.fill:SetSize(scale.barWidth, math.max(1, math.abs(entry.profit) * scale.perCopper))
	bar:Show()
end

local function paintBars(strip)
	local entries = strip.entries or {}
	local first, high, low = barRange(entries)
	local count = #entries - first + 1
	local width = strip:GetWidth()
	local perCopper = BARS_HEIGHT / math.max(1, high - low)
	local scale = { barWidth = count > 0 and math.max(1, (width - BAR_GAP * (count - 1)) / count) or 0,
		perCopper = perCopper, zeroY = -low * perCopper }
	strip.zero:SetPoint("BOTTOMLEFT", 0, scale.zeroY)
	strip.zero:SetPoint("BOTTOMRIGHT", 0, scale.zeroY)
	for index, bar in ipairs(strip.bars) do
		bar:SetShown(index <= count)
	end
	for index = 1, count do
		placeBar(strip.pe, takeBar(strip.pe, strip, index), index, entries[first + index - 1], scale)
	end
end

-- The pane may not have its size yet the first time it shows: then draw on the next frame.
local function paintBarsWhenSized(strip)
	if strip:GetWidth() < 1 then
		C_Timer.After(0, function() paintBars(strip) end)
	else
		paintBars(strip)
	end
end

local function buildBars(pe, extra)
	local bars = CreateFrame("Frame", nil, extra)
	bars:SetPoint("TOPLEFT")
	bars:SetPoint("TOPRIGHT")
	bars:SetHeight(BARS_HEIGHT + 24)
	bars.heading = pe:CreateHeading(bars, L["Profit per destroy"])
	bars.heading:SetPoint("TOPLEFT")
	bars.heading:SetPoint("TOPRIGHT")
	local strip = CreateFrame("Frame", nil, bars)
	strip:SetPoint("BOTTOMLEFT")
	strip:SetPoint("BOTTOMRIGHT")
	strip:SetHeight(BARS_HEIGHT)
	strip.pe, strip.bars = pe, {}
	strip.zero = strip:CreateTexture(nil, "BORDER")
	strip.zero:SetHeight(1)
	local muted = pe:GetTheme().textMuted
	strip.zero:SetColorTexture(muted.r, muted.g, muted.b, 0.6)
	strip:SetScript("OnSizeChanged", paintBars)
	bars.strip = strip
	return bars
end

--- The block under the note of the side pane: the profit bars (per item), then what the destroys
--- gave, then a note. Built once under `anchor`.
function history.buildDetailExtra(pe, body, anchor)
	local extra = CreateFrame("Frame", nil, body)
	extra:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	extra:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -10)
	extra:SetHeight(1)
	extra.bars = buildBars(pe, extra)
	extra.gaveHeading = pe:CreateHeading(extra, "")
	extra.gaveHeading:SetPoint("RIGHT", extra, "RIGHT", 0, 0)
	extra.gave = pe:CreateKeyValueList(extra)
	extra.gave:SetPoint("TOPLEFT", extra.gaveHeading, "BOTTOMLEFT", 0, -6)
	extra.gave:SetPoint("TOPRIGHT", extra.gaveHeading, "BOTTOMRIGHT", 0, -6)
	extra.note = pe:CreateParagraph(extra)
	extra.note:SetPoint("TOPLEFT", extra.gave, "BOTTOMLEFT", 0, -8)
	extra.note:SetPoint("TOPRIGHT", extra.gave, "BOTTOMRIGHT", 0, -8)
	return extra
end

--- Bars for an item destroyed more than once (one destroy has nothing to compare), then the yields.
function history.showDetailExtra(pe, extra, row)
	local withBars = row.entries ~= nil and #row.entries > 1
	extra.bars:SetShown(withBars)
	if withBars then
		extra.bars.strip.entries = row.entries
		paintBarsWhenSized(extra.bars.strip)
	end
	extra.gaveHeading:ClearAllPoints()
	extra.gaveHeading:SetPoint("TOPLEFT", withBars and extra.bars or extra, withBars and "BOTTOMLEFT" or "TOPLEFT", 0, withBars and -10 or 0)
	extra.gaveHeading:SetPoint("RIGHT", extra, "RIGHT", 0, 0)
	local heading, rows, note = gaveList(pe, row)
	extra.gaveHeading:SetText(heading or "")
	extra.gave:SetRows(rows)
	extra.gave:SetHeight(math.max(1, #rows * LIST_LINE_HEIGHT))
	extra.note:SetText(note)
end

local function choice(pe, viewRow, options, onChanged)
	options.onChanged = onChanged
	return pe:CreateSettingDropdown(viewRow, options)
end

--- The layout, period and action dropdowns at the right end of the view row, right to left. The
--- action one shows only on clients with more than one action (retail).
function history.buildChoices(pe, viewRow, onChanged)
	local days = {}
	for _, count in ipairs(DAY_CHOICES) do
		days[#days + 1] = { value = count, label = DAY_LABELS[count] }
	end
	local layoutChoice = choice(pe, viewRow, { setting = "salvage.historyLayout", default = "each", width = 120,
		choices = { { value = "each", label = L["Each destroy"] }, { value = "item", label = L["Per item"] } } }, onChanged)
	local daysChoice = choice(pe, viewRow, { setting = "salvage.historyDays", default = 30, width = 120, choices = days }, onChanged)
	local actionChoice = choice(pe, viewRow, { setting = "salvage.historyAction", default = "all", width = 120,
		getChoices = function()
			local choices = { { value = "all", label = L["All actions"] } }
			for _, action in ipairs(pe:GetSalvageActions()) do
				choices[#choices + 1] = { value = action, label = pe.SalvageActionLabel[action] }
			end
			return choices
		end }, onChanged)
	actionChoice.shownWhen = function() return #pe:GetSalvageActions() > 1 end
	layoutChoice:SetPoint("RIGHT")
	daysChoice:SetPoint("RIGHT", layoutChoice, "LEFT", -8, 0)
	actionChoice:SetPoint("RIGHT", daysChoice, "LEFT", -8, 0)
	return { layoutChoice, daysChoice, actionChoice }
end

table.insert(Tradewright.SalvageViews, history)
