local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
--- Pure helpers for crafting materials: the cheapest way to get one, counts per storage location and
--- classic reagent slots. No WoW API.
local MaterialLogic = {}
Tradewright.MaterialLogic = MaterialLogic

--- The cheapest of `candidates = { { cost, source }, … }`: `cost, source`. Entries without a positive
--- cost are skipped; on a tie the earlier entry wins, so list the preferred source first.
function MaterialLogic.CheapestSource(candidates)
	local bestCost, bestSource
	for _, candidate in ipairs(candidates or {}) do
		local cost = tonumber(candidate[1])
		if cost and cost > 0 and (not bestCost or cost < bestCost) then
			bestCost, bestSource = cost, candidate[2]
		end
	end
	return bestCost, bestSource
end

--- Covers `missing` units from other characters' stock before buying. `holders` is
--- { { characterKey, quantity }, … }. Returns fromHolders, toBuy and the holders with stock, the
--- largest first (ties by character key).
function MaterialLogic.CoverFromHolders(missing, holders)
	missing = math.max(0, tonumber(missing) or 0)
	local sorted, stock = {}, 0
	for _, holder in ipairs(holders or {}) do
		local quantity = tonumber(holder.quantity) or 0
		if quantity > 0 then
			sorted[#sorted + 1] = holder
			stock = stock + quantity
		end
	end
	table.sort(sorted, function(a, b)
		if a.quantity ~= b.quantity then
			return a.quantity > b.quantity
		end
		return tostring(a.characterKey) < tostring(b.characterKey)
	end)
	local fromHolders = math.min(missing, stock)
	return fromHolders, missing - fromHolders, sorted
end

--- How many times a recipe can be made from what `have(itemID)` returns. `plan` is a queued craft's
--- reagent plan: `{ { itemID, quantityRequired, slotOptional }, … }`. Optional slots do not count.
--- Returns nil when the plan names no required material, so the caller cannot tell.
function MaterialLogic.CraftableCount(plan, have)
	local count
	for _, slot in ipairs(plan or {}) do
		local required = tonumber(slot.quantityRequired) or 0
		if slot.itemID and required > 0 and not slot.slotOptional then
			local times = math.floor((tonumber(have(slot.itemID)) or 0) / required)
			count = math.min(count or times, times)
		end
	end
	return count
end

-- Material cost of one unit of a craft row's output, or nil when the row cannot say.
local function unitCostOf(row)
	local cost = tonumber(row.fullMatCost) or tonumber(row.matCost)
	local itemID = tonumber(row.outputItemID)
	if not (cost and itemID) or cost <= 0 or row.matMissingPrice or row.hasCooldown then
		return nil
	end
	return itemID, cost / math.max(1, tonumber(row.outputQty) or 1)
end

--- Cheapest material cost per unit for every item the player's characters can craft, from evaluated
--- craft rows: `{ [itemID] = { cost, crafter, row, outputQty } }`, `row` being the craft row that
--- makes it cheapest. Rows with a missing material price or a cooldown are left out: a cooldown's
--- output is capped, so it is not a way to get materials in bulk.
function MaterialLogic.UnitCostIndex(rows)
	local index = {}
	for _, row in ipairs(rows or {}) do
		local itemID, cost = unitCostOf(row)
		if itemID and (not index[itemID] or cost < index[itemID].cost) then
			index[itemID] = {
				cost = cost, crafter = row.bestCharacterKey, row = row, outputQty = math.max(1, tonumber(row.outputQty) or 1),
			}
		end
	end
	return index
end

--- Crafts whose material cost is not known in full, for items `complete` (MaterialLogic.UnitCostIndex)
--- has no entry for: `{ [itemID] = { cost, crafter, row, outputQty, missingPrice = true } }`. `cost`
--- counts only the priced materials, so it is the least the craft costs. Cooldowns are left out.
function MaterialLogic.PartialCostIndex(rows, complete)
	local index = {}
	local function wanted(row, itemID)
		return itemID and row.matMissingPrice and not row.hasCooldown and not (complete[itemID] or index[itemID])
	end
	for _, row in ipairs(rows or {}) do
		local itemID = tonumber(row.outputItemID)
		if wanted(row, itemID) then
			local outputQty = math.max(1, tonumber(row.outputQty) or 1)
			index[itemID] = { cost = (tonumber(row.fullMatCost) or tonumber(row.matCost) or 0) / outputQty,
				crafter = row.bestCharacterKey, row = row, outputQty = outputQty, missingPrice = true }
		end
	end
	return index
end

--- The crafts that make the materials of `count` crafts whose reagent plan prices them as crafted
--- ("Craft"): `{ { row, crafts } }`, one entry per such material, from `unitCostIndex`
--- (MaterialLogic.UnitCostIndex). Stock already owned is not taken off: the queue shows that itself.
function MaterialLogic.MaterialCraftsNeeded(reagentPlan, count, unitCostIndex)
	local needed = {}
	for _, slot in ipairs(reagentPlan or {}) do
		local source = slot.priceSource == "Craft" and unitCostIndex[tonumber(slot.itemID)]
		local units = (tonumber(slot.quantityRequired) or 0) * count
		if source and units > 0 then
			needed[#needed + 1] = { row = source.row, crafts = math.ceil(units / source.outputQty) }
		end
	end
	return needed
end

--- How many to make: enough for `days` of sales, less what is already owned and listed, capped at `cap`.
--- `opts = { sellsPerDay, days, owned, listed, cap, profit, minProfit }`. Returns 0 when the craft's
--- profit is below `minProfit` (default: any loss), and nil when it is not known to sell.
function MaterialLogic.RestockQuantity(opts)
	local sells = tonumber(opts.sellsPerDay)
	if not sells then
		return nil
	end
	if (tonumber(opts.profit) or 0) <= (tonumber(opts.minProfit) or 0) then
		return 0
	end
	local target = math.floor(sells * (tonumber(opts.days) or 1) + 0.5)
	local make = target - (tonumber(opts.owned) or 0) - (tonumber(opts.listed) or 0)
	return math.max(0, math.min(make, tonumber(opts.cap) or make))
end

--- State of a recipe cooldown that ends at `readyAt` (nil when the recipe has none on record):
--- `{ state = "none" | "ready" | "waiting", secondsLeft }`.
function MaterialLogic.CooldownState(readyAt, now)
	readyAt = tonumber(readyAt)
	if not readyAt then
		return { state = "none", secondsLeft = 0 }
	end
	local left = readyAt - (tonumber(now) or 0)
	if left <= 0 then
		return { state = "ready", secondsLeft = 0 }
	end
	return { state = "waiting", secondsLeft = left }
end

--- Every recipe cooldown on record, across characters: `cooldownsByCharacter = { [characterKey] =
--- { [recipeID] = readyAt } }`. Returns `{ ready = { { characterKey, recipeID } }, nextIn }`:
--- the cooldowns that are ready, and the seconds until the next one is (nil when none is waiting).
function MaterialLogic.SummarizeCooldowns(cooldownsByCharacter, now)
	local summary = { ready = {} }
	for characterKey, cooldowns in pairs(cooldownsByCharacter or {}) do
		for recipeID, readyAt in pairs(cooldowns) do
			local cooldown = MaterialLogic.CooldownState(readyAt, now)
			if cooldown.state == "ready" then
				summary.ready[#summary.ready + 1] = { characterKey = characterKey, recipeID = recipeID }
			elseif cooldown.state == "waiting" then
				summary.nextIn = math.min(summary.nextIn or cooldown.secondsLeft, cooldown.secondsLeft)
			end
		end
	end
	return summary
end

--- "1 cooldown ready · next in 1 day 4 hours" for a cooldown summary, nil when none is on record.
function MaterialLogic.CooldownFooter(summary)
	local parts = {}
	if #summary.ready > 0 then
		parts[#parts + 1] = string.format(L["%d %s ready"], #summary.ready, Tradewright:Plural(#summary.ready, "cooldown"))
	end
	if summary.nextIn then
		parts[#parts + 1] = string.format(L["next in %s"], MaterialLogic.FormatCooldown(summary.nextIn))
	end
	return #parts > 0 and table.concat(parts, " · ") or nil
end

--- "1 day 4 hours", "3 hours", "20 minutes" for a cooldown's remaining seconds.
function MaterialLogic.FormatCooldown(seconds)
	local minutes = math.ceil((tonumber(seconds) or 0) / 60)
	local days, hours = math.floor(minutes / 1440), math.floor(minutes % 1440 / 60)
	local function unit(count, name)
		return count .. " " .. Tradewright:Plural(count, name)
	end
	if days > 0 then
		return hours > 0 and (unit(days, "day") .. " " .. unit(hours, "hour")) or unit(days, "day")
	elseif hours > 0 then
		return unit(hours, "hour")
	end
	return unit(math.max(1, minutes), "minute")
end

--- Resolve bags/bank/warband when warband API may be missing (Forever).
--- withWarband may be nil when the 5-arg GetItemCount form failed.
function MaterialLogic.ResolveLocationCounts(bags, withBank, withWarband)
	bags = math.max(0, tonumber(bags) or 0)
	withBank = math.max(bags, tonumber(withBank) or bags)
	local bank = math.max(0, withBank - bags)
	local warband = 0
	if withWarband ~= nil then
		withWarband = math.max(bags, tonumber(withWarband) or bags)
		warband = math.max(0, withWarband - bags)
	end
	return bags, bank, warband, bags + bank + warband
end

--- How many of `total` owned copies can be sold, given how many are soulbound or worn.
function MaterialLogic.SellableCount(total, unsellable)
	return math.max(0, (tonumber(total) or 0) - (tonumber(unsellable) or 0))
end

-- Classic recipe reagent slot from (itemID, quantity).
function MaterialLogic.MakeClassicReagentSlot(slotIndex, itemID, quantity)
	itemID = tonumber(itemID)
	quantity = tonumber(quantity) or 0
	if not itemID or itemID <= 0 or quantity <= 0 then
		return nil
	end
	return {
		slotIndex = slotIndex,
		dataSlotIndex = slotIndex,
		reagentType = 1,
		quantityRequired = quantity,
		required = true,
		optional = false,
		reagents = {
			{
				reagentIndex = 1,
				itemID = itemID,
				quantity = quantity,
			},
		},
	}
end

--- The one reagent slot of a salvage recipe (Prospecting, Milling), which destroys an item of the
--- player's choice: any one of `itemIDs`, `quantity` of it per craft. Reagent planning then picks the
--- cheapest, as for any slot that takes one of several items. nil without a usable item.
function MaterialLogic.MakeSalvageSlot(itemIDs, quantity)
	local reagents = {}
	for _, itemID in ipairs(itemIDs or {}) do
		itemID = tonumber(itemID)
		if itemID and itemID > 0 then
			reagents[#reagents + 1] = { reagentIndex = #reagents + 1, itemID = itemID, quantity = quantity }
		end
	end
	if #reagents == 0 then
		return nil
	end
	return {
		slotIndex = 1, dataSlotIndex = 1, reagentType = 1, quantityRequired = quantity,
		required = true, optional = false, salvage = true, reagents = reagents,
	}
end

--- How much of a material still has to be bought when crafts in the craft queue make some of it:
--- `toBuy, fromQueue`. What the character already has is used first; `queuedOutput` is what the
--- queued crafts make of the material in total.
function MaterialLogic.ToBuyAfterQueuedCrafts(needed, have, queuedOutput)
	local missing = math.max(0, (needed or 0) - (have or 0))
	local fromQueue = math.min(missing, queuedOutput or 0)
	return missing - fromQueue, fromQueue
end

--- Copper the reward items of a crafting order are worth; rewards without a price (bound items,
--- currencies) count as nothing.
local function orderRewardValue(rewards, priceOf)
	local value = 0
	for _, reward in ipairs(type(rewards) == "table" and rewards or {}) do
		local itemID = type(reward.itemLink) == "string" and tonumber(reward.itemLink:match("item:(%d+)"))
		local unitPrice = itemID and tonumber(priceOf(itemID))
		if unitPrice and unitPrice > 0 then
			value = value + unitPrice * (tonumber(reward.count) or 1)
		end
	end
	return value
end

--- Profit of filling a crafting order: the commission after the game's cut, plus reward items that
--- have a price, minus the reagents the crafter supplies. `order` is { tipAmount, consortiumCut,
--- npcOrderRewards }, `crafterReagents` is { { itemID, quantityRequired }, … } (what the customer
--- provides is not in it) and `priceOf(itemID)` gives a unit price or nil. Nil when a reagent has
--- no price.
function MaterialLogic.OrderProfit(order, crafterReagents, priceOf)
	local profit = (tonumber(order.tipAmount) or 0) - (tonumber(order.consortiumCut) or 0)
	for _, slot in ipairs(crafterReagents or {}) do
		local need = tonumber(slot.quantityRequired) or 0
		if need > 0 then
			local unitPrice = tonumber(priceOf(tonumber(slot.itemID)))
			if not unitPrice or unitPrice <= 0 then
				return nil
			end
			profit = profit - unitPrice * need
		end
	end
	return profit + orderRewardValue(order.npcOrderRewards, priceOf)
end

local function reagentLine(reagent, unitPrice)
	local unit = tonumber(unitPrice(reagent.itemId))
	return { itemId = reagent.itemId, quantity = reagent.quantity, cost = unit and unit > 0 and unit * reagent.quantity or nil }
end

--- One craft priced from its reagents (`{ itemId, quantity }`) at `unitPrice(itemId)`: the lines
--- (`{ itemId, quantity, cost }`, cost nil for an item without a price) and the cost per crafted item
--- (total ÷ outputQuantity), nil unless every reagent has a price.
function MaterialLogic.RecipeCost(reagents, unitPrice, outputQuantity)
	local lines, total = {}, 0
	for _, reagent in ipairs(reagents or {}) do
		lines[#lines + 1] = reagentLine(reagent, unitPrice)
		total = total and lines[#lines].cost and total + lines[#lines].cost
	end
	if not total or #lines == 0 then
		return lines, nil
	end
	return lines, total / math.max(1, tonumber(outputQuantity) or 1)
end

-- Every time any part has a point at, sorted.
local function seriesTimes(parts)
	local times, seen = {}, {}
	for _, part in ipairs(parts) do
		for _, point in ipairs(part.points) do
			if not seen[point.at] then
				seen[point.at] = true
				times[#times + 1] = point.at
			end
		end
	end
	table.sort(times)
	return times
end

-- Moves `state` (`{ index, value }`) to the part's latest point at or before `at`; returns its value.
local function valueAt(points, state, at)
	while points[state.index] and points[state.index].at <= at do
		state.value = points[state.index].value
		state.index = state.index + 1
	end
	return state.value
end

--- Craft cost over time from its reagents' price series: `parts = { { quantity, points } }`, points
--- `{ at, value }` by time. One point at every time a reagent has one, from each reagent's latest
--- price then, once every reagent has one; per crafted item (÷ outputQuantity).
function MaterialLogic.CostSeries(parts, outputQuantity)
	local states, out = {}, {}
	for index = 1, #parts do
		states[index] = { index = 1 }
	end
	local divisor = math.max(1, tonumber(outputQuantity) or 1)
	for _, at in ipairs(#parts > 0 and seriesTimes(parts) or {}) do
		local total = 0
		for index, part in ipairs(parts) do
			local value = valueAt(part.points, states[index], at)
			total = total and value and total + value * part.quantity
		end
		if total then
			out[#out + 1] = { at = at, value = total / divisor, meta = { reagents = true } }
		end
	end
	return out
end

return MaterialLogic
