-- Run with: lua5.1 tests/test_recipe_cost.lua (from Tradewright root)
-- MaterialLogic.RecipeCost and CostSeries: a recipe priced from its reagents, now and over time
-- (item detail's "Made by" and its craft cost graph).
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local Tradewright = {}
assert(loadfile(root .. "/src/util/Tradewright_MaterialLogic.lua"))("Tradewright", Tradewright)
local MaterialLogic = Tradewright.MaterialLogic

local BAR, STONE, THREAD = 2841, 3470, 2320
local prices = { [BAR] = 300, [STONE] = 50 }
local function priceOf(itemID) return prices[itemID] end

do
	local lines, perItem = MaterialLogic.RecipeCost({ { itemId = BAR, quantity = 10 }, { itemId = STONE, quantity = 3 } }, priceOf, 1)
	check("Cost: a line per reagent", #lines == 2 and lines[1].cost == 3000 and lines[2].cost == 150)
	check("Cost: per item is the sum", perItem == 3150, perItem)
	local _, perTwo = MaterialLogic.RecipeCost({ { itemId = BAR, quantity = 10 } }, priceOf, 2)
	check("Cost: divided by what one craft makes", perTwo == 1500, perTwo)
	local missing, unknown = MaterialLogic.RecipeCost({ { itemId = BAR, quantity = 1 }, { itemId = THREAD, quantity = 1 } }, priceOf, 1)
	check("Cost: a reagent without a price has no cost, nor has the craft", missing[2].cost == nil and missing[1].cost == 300 and unknown == nil)
	local none, noCost = MaterialLogic.RecipeCost(nil, priceOf, 1)
	check("Cost: no reagents, no cost", #none == 0 and noCost == nil)
end

do
	local series = MaterialLogic.CostSeries({
		{ quantity = 10, points = { { at = 100, value = 3 }, { at = 300, value = 4 } } },
		{ quantity = 2, points = { { at = 200, value = 5 }, { at = 300, value = 6 } } },
	}, 2)
	check("Series: starts once every reagent has a price", #series == 2 and series[1].at == 200, #series)
	check("Series: each reagent's latest price then, per item", series[1].value == (10 * 3 + 2 * 5) / 2 and series[2].value == (10 * 4 + 2 * 6) / 2)
	check("Series: marked as from reagents", series[1].meta.reagents == true)
	check("Series: no reagents, no points", #MaterialLogic.CostSeries({}, 1) == 0)
	check("Series: a reagent without history, no points", #MaterialLogic.CostSeries({
		{ quantity = 1, points = { { at = 100, value = 3 } } }, { quantity = 1, points = {} },
	}, 1) == 0)
end

if failed > 0 then
	print(failed .. " recipe cost check(s) failed")
	os.exit(1)
end
print("All recipe cost checks passed")
