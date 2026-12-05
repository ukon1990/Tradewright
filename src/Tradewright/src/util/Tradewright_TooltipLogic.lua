local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Pure item-tooltip helpers: which lines the Tradewright block shows for an item, and who holds
-- it. No WoW API here, so the offline tests can load this file on its own.
local TooltipLogic = {}
Tradewright.TooltipLogic = TooltipLogic

local MAX_OWNER_LINES = 5
local MAX_NAMES = 3
local SEP = " · "

--- Who holds an item: { { key, name, bags, bank } } with the largest holder first, and the total.
--- `skipKey` leaves one character out (the logged-in one, which is counted live instead).
function TooltipLogic.Owners(characters, itemID, skipKey)
	local owners, total = {}, 0
	for key, snapshot in pairs(characters or {}) do
		local bags = snapshot.bags and snapshot.bags[itemID] or 0
		local bank = snapshot.bank and snapshot.bank[itemID] or 0
		if key ~= skipKey and bags + bank > 0 then
			owners[#owners + 1] = { key = key, name = snapshot.name or key, bags = bags, bank = bank }
			total = total + bags + bank
		end
	end
	table.sort(owners, function(a, b)
		local ta, tb = a.bags + a.bank, b.bags + b.bank
		if ta ~= tb then
			return ta > tb
		end
		return a.name < b.name
	end)
	return owners, total
end

--- "3 min ago", "5 h ago", "4 days ago".
function TooltipLogic.AgeText(seconds)
	seconds = math.max(0, tonumber(seconds) or 0)
	if seconds < 3600 then
		return string.format(L["%d min ago"], math.max(1, math.floor(seconds / 60)))
	end
	if seconds < 2 * 86400 then
		return string.format(L["%d h ago"], math.floor(seconds / 3600))
	end
	return string.format(L["%d days ago"], math.floor(seconds / 86400))
end

-- Which dataset a count comes from (SourceLogic.SetDataset; a salvage yield's `basis`).
TooltipLogic.DATASET_LABEL = { own = L["Your data"], community = L["Community"], shipped = L["Shipped"] }

--- "Your scan, 2 h ago" or "Server, 14 min ago": where a price comes from and how old it is.
--- `fromServer` for the server's price (Tradewright_Data), else the player's own scan.
function TooltipLogic.PriceSourceText(fromServer, ageSeconds)
	return string.format(fromServer and L["Server, %s"] or L["Your scan, %s"], TooltipLogic.AgeText(ageSeconds))
end

local function percentText(value)
	return string.format("%s%.0f%%", value >= 0 and "+" or "", value)
end

-- Unique values of `field` over `rows`, in order, at most MAX_NAMES; and how many were left out.
local function uniqueNames(rows, field)
	local seen, names, extra = {}, {}, 0
	for _, row in ipairs(rows) do
		local name = row[field]
		if name and not seen[name] then
			seen[name] = true
			if #names < MAX_NAMES then
				names[#names + 1] = name
			else
				extra = extra + 1
			end
		end
	end
	return names, extra
end

local function crafterNames(producedBy)
	local crafters = {}
	for _, row in ipairs(producedBy) do
		local label = tostring(row.characterLabel or row.characterKey or "?")
		local name = label:match("^(.-) %- ") or label
		crafters[#crafters + 1] = { text = string.format("%s (%s)", name, tostring(row.professionName or "?")) }
	end
	return (uniqueNames(crafters, "text"))
end

--- Sum up GetItemRecipeRelationships for the tooltip: how many different recipes use the item, in
--- which professions, and who crafts it ("Name (Profession)").
function TooltipLogic.RecipeUse(relationships)
	local usedBy = relationships.usedBy or {}
	local out = { usedCount = 0, crafters = crafterNames(relationships.producedBy or {}) }
	local recipes = {}
	for _, row in ipairs(usedBy) do
		if not recipes[row.recipeID] then
			recipes[row.recipeID] = true
			out.usedCount = out.usedCount + 1
		end
	end
	out.professions = uniqueNames(usedBy, "professionName")
	return out
end

local function add(lines, label, value, tone)
	lines[#lines + 1] = { label = label, value = value, tone = tone }
end

local function trendTone(trend)
	if not trend then
		return nil
	end
	return trend >= 10 and "success" or trend <= -10 and "info" or nil
end

local function priceLine(lines, g, f)
	local unit = g.price or g.estimate
	if unit then
		local trend = g.trend and ("  " .. string.format(L["%s usual"], percentText(g.trend))) or ""
		add(lines, "Price", f.money(unit) .. trend, trendTone(g.trend))
	end
end

local function usualLine(lines, g, f)
	if not g.average then
		return
	end
	local value = f.moneyShort(g.average)
	if (g.high or 0) > (g.low or math.huge) then
		value = value .. string.format("  (%s – %s)", f.moneyShort(g.low), f.moneyShort(g.high))
	end
	if g.usualFromServer then
		value = value .. SEP .. L["Server"]
	end
	add(lines, (g.usualDays or g.usualFromServer) and "Usual" or "7-day avg", value)
end

local function listedLine(lines, g, f)
	if (g.listed or 0) <= 0 then
		return
	end
	local value = f.number(g.listed)
	if g.sellsPerDay then
		local perDay = g.sellsPerDay >= 10 and f.number(g.sellsPerDay) or string.format("%.1f", g.sellsPerDay)
		value = value .. SEP .. string.format(L["~%s sold/day"], perDay)
	end
	add(lines, "Listed", value)
end

local function ownedLine(lines, g, f)
	local owned, listed = tonumber(g.ownedAll) or 0, tonumber(g.listedByYou) or 0
	if owned <= 0 and listed <= 0 then
		return
	end
	local parts = { f.number(owned) }
	local unit = g.price or g.estimate
	if unit and owned > 0 then
		parts[#parts + 1] = string.format(L["worth %s"], f.moneyShort(unit * owned))
	end
	if listed > 0 then
		parts[#parts + 1] = string.format(L["%s listed"], f.number(listed))
	end
	add(lines, L["You own"], table.concat(parts, SEP))
end

local function ownerText(owner, number)
	local parts = {}
	for _, place in ipairs({ "bags", "bank", "warband" }) do
		if (tonumber(owner[place]) or 0) > 0 then
			parts[#parts + 1] = number(owner[place]) .. " " .. place
		end
	end
	return table.concat(parts, SEP)
end

--- Where an item is held, one line per character: { { label = "Maelis", value = "200 bags · 80 bank" } },
--- at most MAX_OWNER_LINES and then "and 2 more". `owners` as from Owners; `number` formats a count.
function TooltipLogic.OwnerLines(owners, number)
	local lines = {}
	owners = owners or {}
	for i = 1, math.min(#owners, MAX_OWNER_LINES) do
		add(lines, owners[i].name, ownerText(owners[i], number))
	end
	if #owners > MAX_OWNER_LINES then
		add(lines, string.format(L["and %s more"], (#owners - MAX_OWNER_LINES)), "")
	end
	return lines
end

local function ownerLines(lines, g, f)
	for _, line in ipairs(TooltipLogic.OwnerLines(g.owners, f.number)) do
		lines[#lines + 1] = line
	end
end

local function craftLines(lines, g, f)
	if not g.craftCost then
		return
	end
	add(lines, L["Craft cost"], f.money(g.craftCost))
	if g.profit then
		local value = (g.profit >= 0 and "+" or "") .. f.money(g.profit) .. "  " .. percentText(g.margin or 0)
		add(lines, L["Profit after cut"], value, g.profit >= 0 and "success" or "danger")
	end
end

local function recipeLines(lines, g)
	local use = g.recipeUse
	if not use then
		return
	end
	if use.usedCount > 0 then
		local recipes = use.usedCount .. " " .. Tradewright:Plural(use.usedCount, "recipe")
		add(lines, L["Used in"], string.format("%s (%s)", recipes, table.concat(use.professions, ", ")))
	end
	if #use.crafters > 0 then
		add(lines, L["Crafted by"], table.concat(use.crafters, ", "))
	end
end

--- "62% of posted" for a sale rate of 0.62 (sold / posted).
function TooltipLogic.SaleRateText(rate)
	return string.format(L["%.0f%% of posted"], rate * 100)
end

local function ownSalesLines(lines, g, f)
	if g.saleRate then
		add(lines, L["You sold"], TooltipLogic.SaleRateText(g.saleRate))
	end
	if g.avgSale and g.avgSale > 0 then
		add(lines, L["Your average sale"], f.money(g.avgSale))
	end
end

-- "posting · mail, keep 60": what the protection rules keep the item from on this character.
-- protection = { mail = keep, post = keep }, each nil (not protected), math.huge (every unit) or a number.
local function protectionText(protection, f)
	local parts = {}
	for _, kind in ipairs({ { "post", L["posting"] }, { "mail", L["mail"] } }) do
		local keep = protection[kind[1]]
		if keep then
			parts[#parts + 1] = keep == math.huge and kind[2] or string.format(L["%s, keep %s"], kind[2], f.number(keep))
		end
	end
	return #parts > 0 and table.concat(parts, " · ") or nil
end

local function detailLines(lines, g, f)
	craftLines(lines, g, f)
	local protected = g.protection and protectionText(g.protection, f)
	if protected then
		add(lines, L["Protected from"], protected)
	end
	if g.vendor and not g.vendorBeatsAh then
		add(lines, L["Vendor pays"], f.money(g.vendor))
	end
	recipeLines(lines, g)
	ownSalesLines(lines, g, f)
end

-- "20 for Brannoc · 5 for Tindra": who still waits for the item on the supply list.
local function suppliesLine(lines, g, f)
	local parts = {}
	for _, waiting in ipairs(g.supplies or {}) do
		local name = tostring(waiting.characterKey):match("^[^%-]+") or tostring(waiting.characterKey)
		parts[#parts + 1] = string.format(L["%s for %s"], f.number(waiting.quantity), name)
	end
	if #parts > 0 then
		add(lines, L["Supplies"], table.concat(parts, SEP), "info")
	end
end

local SALVAGE_LABEL = { disenchant = L["Disenchant value"], prospect = L["Prospecting value"], mill = L["Milling value"] }
-- A prospect or mill destroys several items; the label says for how many the value is.
local SALVAGE_LABEL_FOR_SEVERAL = { prospect = L["Prospecting value, for %d"], mill = L["Milling value, for %d"] }

local function salvageLabel(salvage)
	local forSeveral = (salvage.perCast or 1) > 1 and SALVAGE_LABEL_FOR_SEVERAL[salvage.action]
	return forSeveral and string.format(forSeveral, salvage.perCast) or SALVAGE_LABEL[salvage.action]
end

-- "Prospecting value, for 5   62s · 32 counted": what one cast gives on average, and whether that
-- rests on researched yields ("estimate") or on counted outcomes.
local function salvageLines(lines, g, f)
	for _, salvage in ipairs(g.salvage or {}) do
		local origin = salvage.basis == "researched" and L["estimate"] or string.format(L["%s counted"], f.number(salvage.casts))
		origin = TooltipLogic.DATASET_LABEL[salvage.basis] and (origin .. SEP .. TooltipLogic.DATASET_LABEL[salvage.basis]) or origin
		add(lines, salvageLabel(salvage), f.money(salvage.value) .. SEP .. origin)
	end
end

local MAX_SALVAGE_SOURCES = 3
local SALVAGE_SOURCE_LABEL = { prospect = L["Prospected from"], mill = L["Milled from"] }

-- "Milled from   Mageroyal · 2.9 per 5 · 1g 20s each": where the item comes from, what one cast
-- gives on average, and what one of the item then costs. The list arrives cheapest first.
local function salvageSourceLines(lines, g, f)
	for index, source in ipairs(g.salvageSources or {}) do
		if index > MAX_SALVAGE_SOURCES then
			break
		end
		local value = source.name .. SEP .. string.format(L["%.1f per %d"], source.quantity, source.perCast)
		if source.costEach then
			value = value .. SEP .. string.format(L["%s each"], f.money(source.costEach))
		end
		add(lines, SALVAGE_SOURCE_LABEL[source.action], value)
	end
end

local function headerOf(g)
	if not g.price then
		if g.estimateSource == "server" then
			return { right = L["server price"] }
		end
		return { right = g.estimate and "estimate" or nil }
	end
	if not g.priceAge then
		return {}
	end
	return { right = TooltipLogic.PriceSourceText(g.priceFromServer, g.priceAge), tone = g.priceStale and "warning" or nil }
end

-- An item without any price still gets the block when a copy sits outside the logged-in character's
-- bags (bank, warband bank, another character): that is where the block tells something new.
local function heldOutOfReach(g)
	for _, owner in ipairs(g.owners or {}) do
		if owner.key or (tonumber(owner.bank) or 0) > 0 or (tonumber(owner.warband) or 0) > 0 then
			return true
		end
	end
	return false
end

local function hasNumbers(g)
	return (g.price or g.estimate or g.craftCost or g.avgSale or g.saleRate or g.salvage or g.salvageSources) ~= nil
end

local function hasData(g)
	return g ~= nil and (hasNumbers(g) or heldOutOfReach(g) or g.routeHint == true or (g.supplies ~= nil and #g.supplies > 0))
end

--- The Tradewright block for an item summary (BuildItemGoldSummary), or nil when there is
--- nothing worth showing. `opts`: detail (Shift held), money / moneyShort / number formatters.
--- Returns { header = { right, tone }, lines = { { label, value, tone } } }; a tone is a theme
--- colour name ("success", "danger", "warning", "info") or nil for the plain value colour.
function TooltipLogic.BuildLines(g, opts)
	if not hasData(g) then
		return nil
	end
	local lines = {}
	priceLine(lines, g, opts)
	usualLine(lines, g, opts)
	listedLine(lines, g, opts)
	ownedLine(lines, g, opts)
	ownerLines(lines, g, opts)
	suppliesLine(lines, g, opts)
	if g.vendorBeatsAh then
		add(lines, L["Vendor pays"], opts.money(g.vendor) .. SEP .. L["more than the AH"], "warning")
	end
	salvageLines(lines, g, opts)
	salvageSourceLines(lines, g, opts)
	if opts.detail then
		detailLines(lines, g, opts)
	end
	if g.routeHint then
		add(lines, L["Ctrl-click for a route"], "")
	end
	if #lines == 0 then
		return nil
	end
	return { header = headerOf(g), lines = lines }
end
