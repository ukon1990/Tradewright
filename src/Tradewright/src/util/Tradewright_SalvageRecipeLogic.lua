local _, Tradewright = ...

--- Pure helpers for the Recipe view of a salvage recipe (Prospecting, Milling): the items the recipe
--- takes, each with what one cast of it costs and gives, and what one cast of one item gives.
--- No WoW API.
---
--- A yield is what SalvageLogic.Yield returns: its amounts are per destroyed item, its chances per
--- cast. One cast destroys `perCast` items, so every figure here is for one cast.
local SalvageRecipeLogic = {}
Tradewright.SalvageRecipeLogic = SalvageRecipeLogic

local function round(number)
	return math.floor(number + 0.5)
end

-- Highest first; rows without the number last, in the order `tieBreak` gives.
local function sortByNumber(rows, field, tieBreak)
	table.sort(rows, function(a, b)
		local left, right = a[field], b[field]
		if left ~= right and (left == nil or right == nil) then
			return left ~= nil
		end
		if left ~= right then
			return left > right
		end
		return tieBreak(a, b)
	end)
end

-- How many of a material a cast gives when it gives any: the middle of a researched range, or the
-- counted average.
local function amountWhenGiven(chance)
	if chance.min and chance.max then
		return (chance.min + chance.max) / 2
	end
	return chance.each
end

--- What one cast of an item gives, the most valuable material first:
--- `{ { itemID, chance, each, worth } }`. `chance` is the share of casts that give the material and
--- `each` how many it gives then; a yield without chances (plain averages) has no `chance`, and
--- `each` is then the average over all casts. `worth` is whole copper for one cast, nil when
--- `valueOfItem(itemID)` knows no value.
function SalvageRecipeLogic.ResultRows(yield, perCast, valueOfItem)
	local rows = {}
	for itemID, perInput in pairs(yield.perInput) do
		local averagePerCast = perInput * perCast
		local chance = yield.chances and yield.chances[itemID]
		local value = valueOfItem(itemID)
		rows[#rows + 1] = {
			itemID = itemID,
			chance = chance and chance.chance or nil,
			each = chance and amountWhenGiven(chance) or averagePerCast,
			worth = value and round(averagePerCast * value) or nil,
		}
	end
	sortByNumber(rows, "worth", function(a, b)
		return a.itemID < b.itemID
	end)
	return rows
end

-- What one cast is worth: its materials' worths added up, so the two tables always agree. nil
-- without a yield, or when none of its materials has a value.
local function castWorth(yield, perCast, valueOfItem)
	local worth
	for _, result in ipairs(yield and SalvageRecipeLogic.ResultRows(yield, perCast, valueOfItem) or {}) do
		if result.worth then
			worth = (worth or 0) + result.worth
		end
	end
	return worth
end

-- What the items of one cast cost at the AH price, nil without a price.
local function castCost(unitPrice, perCast)
	return unitPrice and round(unitPrice * perCast) or nil
end

-- Stands in for the yield of an item nothing is known about.
local NO_YIELD = { casts = 0 }

local function inputRow(recipe, itemID)
	local perCast = recipe.perCast
	local yield = recipe.yieldOf(itemID)
	local inBags = recipe.bagCountOf(itemID) or 0
	local cost = castCost(recipe.priceOf(itemID), perCast)
	local worth = castWorth(yield, perCast, recipe.valueOfItem)
	local source = yield or NO_YIELD
	return {
		itemID = itemID, name = recipe.nameOf(itemID), perCast = perCast,
		inBags = inBags, canPlace = inBags >= perCast,
		cost = cost, worth = worth, profit = cost and worth and (worth - cost) or nil,
		basis = source.basis, casts = source.casts,
	}
end

--- The items a salvage recipe takes, the most profitable first; items without a profit last, by name.
--- `recipe = { itemIDs, perCast, priceOf, yieldOf, valueOfItem, bagCountOf, nameOf }`: the accepted
--- items and how many one cast destroys, then per item id its AH price, its yield, the value of a
--- material it gives (all nil when not known), how many the character carries, and its name.
--- Each row is `{ itemID, name, perCast, inBags, canPlace, cost, worth, profit, basis, casts }`:
--- `cost` what the items of one cast cost at the AH price, `worth` what the cast gives, both whole
--- copper and nil when not known; `canPlace` whether the bags hold enough for one cast; `basis` and
--- `casts` where the yield comes from (see SalvageLogic.Yield).
function SalvageRecipeLogic.InputRows(recipe)
	local rows = {}
	for _, itemID in ipairs(recipe.itemIDs) do
		rows[#rows + 1] = inputRow(recipe, itemID)
	end
	sortByNumber(rows, "profit", function(a, b)
		if a.name ~= b.name then
			return tostring(a.name) < tostring(b.name)
		end
		return a.itemID < b.itemID
	end)
	return rows
end

--- The row of `itemID` in `rows`, or the first row when it is not among them (nil for no rows).
function SalvageRecipeLogic.PickedRow(rows, itemID)
	for _, row in ipairs(rows) do
		if row.itemID == itemID then
			return row
		end
	end
	return rows[1]
end
