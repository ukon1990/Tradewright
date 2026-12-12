local _, Tradewright = ...

-- Flip rows for the Opportunities tab, built from the market insights of the last scans.

local FULL_DAYS, EARLY_DAYS = 5, 2

local function allowEarly(pe)
	return pe:GetSetting("opportunities.allowEarly", false) == true
end

-- The usual price the lists go by: the full one or, with `early` allowed, the one from however many
-- days there are once that is 2 or more. Returns it, or nil, and whether it is early.
local function usualForLists(full, partial, early)
	if full or not early then
		return full, false
	end
	if partial and partial.days >= EARLY_DAYS then
		return partial, true
	end
	return nil, false
end

--- Usual price for the Opportunities lists: the full one (GetUsualPriceWithServer: your own from 5+ days,
--- or the server's) or, with early rows allowed in Settings, your own from 2 to 4 days. Returns the
--- usual price, or nil, and whether it is early.
function Tradewright:GetOpportunityUsual(storageKey)
	return usualForLists(self:GetUsualPriceWithServer(storageKey), self:GetEarlyUsualPrice(storageKey), allowEarly(self))
end

-- Days of prices behind one item (early ones included), and 1 when it has a full usual price and sales a day.
local function itemHistory(pe, storageKey)
	local full = pe:GetUsualPrice(storageKey)
	local usual = full or (pe.GetEarlyUsualPrice and pe:GetEarlyUsualPrice(storageKey))
	local sells = full and pe:GetSellsPerDay(storageKey)
	return usual and usual.days or 0, sells and 1 or 0
end

--- How many items of the last scan have enough days of prices (`FlipLogic.HistoryCoverage`), plus
--- `withSells`: those with a full usual price that also have a sales-a-day estimate. Cached per scan.
function Tradewright:GetHistoryCoverage(insights)
	local state = self:GetState()
	if state.historyCoverageAt ~= insights.builtAt then
		local dayCounts, withSells = {}, 0
		for _, row in pairs(insights.byItemID or {}) do
			self.GiveWay()
			local days, sells = itemHistory(self, row.storageKey)
			dayCounts[#dayCounts + 1] = days
			withSells = withSells + sells
		end
		state.historyCoverage = self.FlipLogic.HistoryCoverage(dayCounts, FULL_DAYS, EARLY_DAYS)
		state.historyCoverage.withSells = withSells
		state.historyCoverageAt = insights.builtAt
	end
	return state.historyCoverage
end

--- Thresholds for flips, from Settings. `minProfit` is in copper.
function Tradewright:GetFlipOptions()
	local minSells = self.FlipLogic.DEFAULT_MIN_SELLS_PER_DAY
	return {
		minDiscount = tonumber(self:GetSetting("opportunities.minDiscount", 0.25)) or 0.25,
		minProfit = tonumber(self:GetSetting("opportunities.minProfitCopper", 10000)) or 10000,
		minSellsPerDay = tonumber(self:GetSetting("opportunities.minSellsPerDay", minSells)) or minSells,
		dayShare = tonumber(self:GetSetting("opportunities.dayShare", 0.34)) or 0.34,
		cut = self:GetAuctionCut(),
		allowEarly = allowEarly(self),
	}
end

-- The funnel of a list that is turned off in Settings: one step nothing passes.
local TURNED_OFF = { { key = "off", count = 0 } }

-- Deposit lost per sale on average, for an item whose deposit is known because the player has posted
-- it before: the deposit weighed by the player's own sale chance for it. 0 when the deposit is unknown.
local function expectedDepositLoss(pe, itemID)
	local deposit = tonumber(pe:InitAuctionDB().itemDepositPerUnit[tostring(itemID)])
	if not deposit then
		return 0
	end
	-- The ledger lives in the Inventory module; without it the sale chance counts as unknown.
	local tally = pe.GetLedgerItemTally and pe:GetLedgerItemTally(itemID)
	return pe.FlipLogic.ExpectedDepositLoss(deposit, pe.IncomeLogic.SaleChance(tally))
end

-- One candidate per scanned item that has a usual price and a sales-a-day estimate, and how many items
-- were scanned and had a usual price (for the funnel).
local function flipCandidates(pe, insights, opts)
	local items, counts = {}, { scanned = 0, withUsual = 0 }
	for itemID, row in pairs(insights.byItemID or {}) do
		pe.GiveWay()
		local usual, early = usualForLists(row.usualPrice, row.earlyUsualPrice, opts.allowEarly)
		local sells = usual and row.sells
		counts.scanned = counts.scanned + 1
		counts.withUsual = counts.withUsual + (usual and 1 or 0)
		if sells then
			items[#items + 1] = pe.FlipLogic.SetSells({
				itemID = itemID, storageKey = row.storageKey, price = row.price, usual = usual.usual,
				usualLow = usual.low, usualHigh = usual.high, usualDays = usual.days, early = early or nil,
				confidence = sells.confidence, steps = row.steps,
				depositLoss = expectedDepositLoss(pe, itemID),
			}, sells)
		end
	end
	counts.withSells = #items
	return items, counts
end

local function optionsKey(opts)
	return table.concat({ opts.minDiscount, opts.minProfit, opts.minSellsPerDay, opts.dayShare, opts.cut, tostring(opts.allowEarly) }, ":")
end

-- The candidates that became rows: all the flip plan needs to rebuild them with smaller amounts.
local function candidatesOfRows(candidates, rows)
	local isListed, kept = {}, {}
	for _, row in ipairs(rows) do
		isListed[row.itemID] = true
	end
	for _, item in ipairs(candidates) do
		if isListed[item.itemID] then
			kept[#kept + 1] = item
		end
	end
	return kept
end

-- Every flip whatever it costs, most profit first. Cached until the insights or the thresholds change.
local function allFlipRows(pe, insights)
	local state = pe:GetState()
	local opts = pe:GetFlipOptions()
	local revision = tostring(insights.builtAt) .. ":" .. optionsKey(opts)
	if state.flipRowsRevision ~= revision then
		local candidates, counts = flipCandidates(pe, insights, opts)
		local drops = {}
		local rows = pe.FlipLogic.CarryOver(pe.FlipLogic.BuildFlipRows(candidates, opts, drops, pe.GiveWay), candidates)
		for _, row in ipairs(rows) do
			row._rowIdentity = tostring(row.itemID)
		end
		state.flipRows, state.flipRowsRevision = rows, revision
		state.flipCandidates = candidatesOfRows(candidates, rows)
		state.flipFunnel = pe.FlipLogic.FlipFunnel(counts, drops, #rows)
	end
	return state.flipRows, state.flipFunnel
end

local COPPER_PER_GOLD = 10000
local DEFAULT_FLIP_SHARE = 0.34

-- The cart's hand-added items (they come from the Opportunities lists): what they will cost, which
-- items they are, and `key`, a text that changes whenever the set of items does.
local function cartFromOpportunities(pe)
	local copper, itemIDs, isInCart = 0, {}, {}
	for itemID, extra in pairs(pe:GetState().auctionCartExtras or {}) do
		local stillToBuy = extra.quantity - (tonumber(pe:GetAuctionCartEffectiveHave(itemID)) or 0)
		copper = copper + math.max(0, stillToBuy) * (tonumber(extra.unitPrice) or 0)
		itemIDs[#itemIDs + 1] = tostring(itemID)
		isInCart[itemID] = true
	end
	table.sort(itemIDs)
	return { copper = copper, key = table.concat(itemIDs, ","), isInCart = isInCart }
end

--- What the flip plan may spend, all in copper: `{ gold, limit, unsold, cart, available, maxPerFlip }`
--- (see `FlipLogic.SpendingRoom`). `limit` is nil when the player set none.
function Tradewright:GetFlipBudget()
	local gold = GetMoney()
	local limitGold = tonumber(self:GetSetting("opportunities.budgetGold", nil))
	local limit = limitGold and limitGold > 0 and limitGold * COPPER_PER_GOLD or nil
	-- Flip results live in the Inventory module; without it nothing counts as unsold.
	local unsold = self.GetUnsoldFlipCost and self:GetUnsoldFlipCost() or 0
	local cart = cartFromOpportunities(self)
	local share = tonumber(self:GetSetting("opportunities.flipShare", DEFAULT_FLIP_SHARE)) or DEFAULT_FLIP_SHARE
	local available, maxPerFlip = self.FlipLogic.SpendingRoom(gold, limit, unsold, cart.copper, share)
	return { gold = gold, limit = limit, unsold = unsold, cart = cart, available = available, maxPerFlip = maxPerFlip }
end

-- The flips that fit the gold at hand: `{ rows, cost, budget, allCount, funnel }`. Items already in the
-- cart are left out, or the plan would offer them a second time. Cached until the flips or the budget change.
local function flipPlan(pe)
	local state, budget = pe:GetState(), pe:GetFlipBudget()
	local revision = table.concat({ state.flipRowsRevision, budget.available, budget.maxPerFlip, budget.cart.copper, budget.cart.key }, ":")
	if state.flipPlanRevision ~= revision then
		local candidates = {}
		for _, item in ipairs(state.flipCandidates) do
			if not budget.cart.isInCart[item.itemID] then
				candidates[#candidates + 1] = item
			end
		end
		local opts = pe:GetFlipOptions()
		opts.maxPerFlip = budget.maxPerFlip
		local rows, cost = pe.FlipLogic.PlanWithinBudget(candidates, opts, budget.available)
		for _, row in ipairs(pe.FlipLogic.CarryOver(rows, candidates)) do
			row._rowIdentity = tostring(row.itemID)
		end
		local funnel = { unpack(state.flipFunnel) }
		funnel[#funnel + 1] = { key = "budget", count = #rows }
		state.flipPlan = { rows = rows, cost = cost, allCount = #state.flipRows, funnel = funnel }
		state.flipPlanRevision = revision
	end
	-- The same plan can stand while the gold at hand or in unsold flips moves; the tiles show both.
	state.flipPlan.budget = budget
	return state.flipPlan
end

--- The plan behind the rows `GetFlipRows` last returned (see `flipPlan`), or nil when the list shows
--- every flip instead.
function Tradewright:GetFlipPlan()
	return self:GetSetting("opportunities.fitBudget", true) and self:GetState().flipPlan or nil
end

--- Flip rows, most profit first, the insights and the funnel (`FlipLogic.FlipFunnel`), or nil while the
--- market insights are still being built (`onReady` then fires once they are). With "Fit my gold" on,
--- only the flips that together fit the gold the player can spend.
function Tradewright:GetFlipRows(onReady)
	local insights = self:GetMarketInsights(onReady)
	if not insights then
		return nil
	end
	local rows, funnel = allFlipRows(self, insights)
	if self:GetSetting("opportunities.fitBudget", true) then
		local plan = flipPlan(self)
		rows, funnel = plan.rows, plan.funnel
	end
	return rows, insights, funnel
end

-- The lists whose rows are bought whole, and what each may spend: `room(budget)` returns the copper
-- for the list and the most one row may take. Price gaps are a gamble like flips, so they share the
-- spending limit. Items under vendor price are sold at once without risk: only the gold at hand counts.
local WHOLE_LISTS = {
	gaps = { score = "GapReturnPerDay", room = function(budget) return budget.available, budget.maxPerFlip end },
	vendor = { score = "VendorReturn", room = function(budget) return math.max(0, budget.gold - budget.cart.copper) end },
}

-- The rows that fit `room`, skipping items in the cart, and the funnel with that step added: `{ rows,
-- cost, funnel }`. Kept per list until its rows, the room or the cart change: each refresh asks for
-- every list (the view buttons count them), and the fit sorts the whole list.
local function fittedWholeRows(pe, listID, rows, funnel, budget)
	local state, list = pe:GetState(), WHOLE_LISTS[listID]
	local room, maxPerRow = list.room(budget)
	state.wholeFits = state.wholeFits or {}
	local kept = state.wholeFits[listID]
	if kept and kept.from == rows and kept.room == room and kept.maxPerRow == maxPerRow and kept.cartKey == budget.cart.key then
		return kept, room
	end
	local offered = {}
	for _, row in ipairs(rows) do
		if not budget.cart.isInCart[row.itemID] then
			offered[#offered + 1] = row
		end
	end
	local fitted, cost = pe.FlipLogic.PickWithinBudget(offered, room, maxPerRow, pe.FlipLogic[list.score])
	local fittedFunnel = { unpack(funnel) }
	fittedFunnel[#fittedFunnel + 1] = { key = "budget", count = #fitted }
	kept = { from = rows, room = room, maxPerRow = maxPerRow, cartKey = budget.cart.key, rows = fitted, cost = cost, funnel = fittedFunnel }
	state.wholeFits[listID] = kept
	return kept, room
end

-- With "Fit my gold" on, the rows of `listID` that together fit the gold, and the funnel with that
-- step added; otherwise both as they came. Items already in the cart are not offered a second time.
local function fitWholeRows(pe, listID, rows, funnel)
	local state = pe:GetState()
	state.wholePlans = state.wholePlans or {}
	state.wholePlans[listID] = nil
	if not pe:GetSetting("opportunities.fitBudget", true) then
		return rows, funnel
	end
	local budget = pe:GetFlipBudget()
	local fit, room = fittedWholeRows(pe, listID, rows, funnel, budget)
	state.wholePlans[listID] = { cost = fit.cost, allCount = #rows, budget = budget, room = room }
	return fit.rows, fit.funnel
end

--- What the Price gaps (`"gaps"`) or Sure things (`"vendor"`) list last fitted to the gold:
--- `{ cost, allCount, budget, room }`, or nil when the list shows every row instead.
function Tradewright:GetWholePlan(listID)
	local plans = self:GetState().wholePlans
	return plans and plans[listID] or nil
end

local function rowOfItem(rows, itemID)
	for _, row in ipairs(rows or {}) do
		if tonumber(row.itemID) == itemID then
			return row
		end
	end
	return nil
end

local function listsItem(rows, itemID)
	return rowOfItem(rows, itemID) ~= nil
end

--- The most to pay per item for `itemID` as an opportunity of this session, in copper, or nil when no
--- list names it: a flip up to the price that still counts as one, a price gap's cheap listings (all
--- under the next price), an item under vendor price while it stays under it.
function Tradewright:GetOpportunityBuyMaxEach(itemID)
	local state = self:GetState()
	itemID = tonumber(itemID)
	local flip, gap, sure = rowOfItem(state.flipRows, itemID), rowOfItem(state.gapRows, itemID), rowOfItem(state.vendorRows, itemID)
	if flip then
		return math.floor(flip.limitPrice)
	elseif gap then
		return gap.nextPrice - 1
	end
	return sure and sure.vendorSell - 1 or nil
end

--- True when buying `itemID` now counts as a flip: the Flips or Price gaps list of this session names
--- it, whatever the player buys it for. The list of items below vendor price does not count: those go
--- to a vendor, not back on the auction house.
function Tradewright:IsFlipPurchase(itemID)
	local state = self:GetState()
	itemID = tonumber(itemID)
	return listsItem(state.flipRows, itemID) or listsItem(state.gapRows, itemID)
end

-- One candidate per scanned item listed under the vendor price the client already knows, and the
-- funnel counts: items scanned, items whose vendor price is known.
local function vendorCandidates(pe, insights)
	local items, scanned, known = {}, 0, 0
	for itemID, row in pairs(insights.byItemID or {}) do
		pe.GiveWay()
		local vendorSell = pe:GetItemVendorSellCopper(itemID)
		scanned, known = scanned + 1, known + (vendorSell and 1 or 0)
		if vendorSell and row.price < vendorSell then
			items[#items + 1] = {
				itemID = itemID, storageKey = row.storageKey, price = row.price, vendorSell = vendorSell,
				steps = row.steps,
			}
		end
	end
	return items, { { key = "scanned", count = scanned }, { key = "vendorKnown", count = known }, { key = "under", count = #items } }
end

--- Items listed under their vendor price, most gain first, or nil while the market insights are being
--- built. With "Fit my gold" on, only those that together fit the gold at hand. Vendor prices load on
--- demand, so the list is rebuilt at most every 30 seconds to pick up items whose price was not known yet.
function Tradewright:GetVendorRows(onReady)
	local insights = self:GetMarketInsights(onReady)
	if not insights or not self:GetSetting("opportunities.showVendor", true) then
		return insights and {} or nil, insights, TURNED_OFF
	end
	local state = self:GetState()
	local stamp = math.floor(self:Now() / 30)
	local revision = tostring(insights.builtAt) .. ":" .. stamp
	if state.vendorRowsRevision ~= revision then
		local candidates, funnel = vendorCandidates(self, insights)
		local rows = self.FlipLogic.BuildVendorRows(candidates, { minGain = 1000 })
		for _, row in ipairs(rows) do
			row._rowIdentity = tostring(row.itemID)
		end
		funnel[#funnel + 1] = { key = "worth", count = #rows }
		state.vendorRows, state.vendorRowsRevision, state.vendorFunnel = rows, revision, funnel
	end
	local rows, fittedFunnel = fitWholeRows(self, "vendor", state.vendorRows, state.vendorFunnel)
	return rows, insights, fittedFunnel
end

--- Thresholds for price gaps, from Settings. `maxCost` is in copper.
function Tradewright:GetGapOptions()
	return {
		minGapPct = 0.25,
		maxCost = (tonumber(self:GetSetting("opportunities.gapMaxCostGold", 100)) or 100) * 10000,
		minSellsPerDay = tonumber(self:GetSetting("opportunities.gapMinSellsPerDay", 5)) or 5,
		cut = self:GetAuctionCut(),
	}
end

-- One candidate per scanned item that has price steps, a usual price and a sales-a-day estimate.
local function gapCandidates(pe, insights, early)
	local items, scanned, withSteps = {}, 0, 0
	for itemID, row in pairs(insights.byItemID or {}) do
		pe.GiveWay()
		local steps = row.steps
		scanned, withSteps = scanned + 1, withSteps + (steps and 1 or 0)
		local usual, isEarly
		if steps then
			usual, isEarly = usualForLists(row.usualPrice, row.earlyUsualPrice, early)
		end
		local sells = usual and row.sells
		if sells then
			items[#items + 1] = pe.FlipLogic.SetSells({
				itemID = itemID, storageKey = row.storageKey, steps = steps,
				usualHigh = usual.high, early = isEarly or nil, usualDays = usual.days,
			}, sells)
		end
	end
	return items, { { key = "scanned", count = scanned }, { key = "steps", count = withSteps }, { key = "known", count = #items } }
end

--- Price gaps, most gain first, or nil while the market insights are being built. Cached until the
--- insights or the thresholds change. With "Fit my gold" on, only those that together fit the gold the
--- player can spend.
function Tradewright:GetGapRows(onReady)
	local insights = self:GetMarketInsights(onReady)
	if not insights or not self:GetSetting("opportunities.showGaps", true) then
		return insights and {} or nil, insights, TURNED_OFF
	end
	local state = self:GetState()
	local opts = self:GetGapOptions()
	local revision = table.concat({ tostring(insights.builtAt), opts.maxCost, opts.minSellsPerDay, opts.cut, tostring(allowEarly(self)) }, ":")
	if state.gapRowsRevision ~= revision then
		local candidates, funnel = gapCandidates(self, insights, allowEarly(self))
		local rows = self.FlipLogic.CarryOver(self.FlipLogic.BuildGapRows(candidates, opts, self.GiveWay), candidates)
		for _, row in ipairs(rows) do
			row._rowIdentity = tostring(row.itemID)
		end
		funnel[#funnel + 1] = { key = "worth", count = #rows }
		state.gapRows, state.gapRowsRevision, state.gapFunnel = rows, revision, funnel
	end
	local rows, fittedFunnel = fitWholeRows(self, "gaps", state.gapRows, state.gapFunnel)
	return rows, insights, fittedFunnel
end
