-- Run with: lua5.1 tests/test_salvage_recipe_logic.lua (from Tradewright root)
-- The Recipe view of a salvage recipe lists the items it takes with cost, worth and profit of one
-- cast, and what one cast of the picked item gives.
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

local pe = {}
local chunk, err = loadfile(root .. "/src/util/Tradewright_SalvageRecipeLogic.lua")
assert(chunk, err)
chunk("Tradewright", pe)
local Logic = pe.SalvageRecipeLogic

local RICH_HERB, POOR_HERB, UNKNOWN_HERB, UNPRICED_HERB, PLAIN_HERB = 101, 102, 103, 104, 105
local COMMON_PIGMENT, RARE_PIGMENT, WORTHLESS_DUST = 201, 202, 203
local PER_CAST = 5

local names = { [RICH_HERB] = "Rich", [POOR_HERB] = "Poor", [UNKNOWN_HERB] = "Unknown", [UNPRICED_HERB] = "Alpha", [PLAIN_HERB] = "Plain" }
local prices = { [RICH_HERB] = 100, [POOR_HERB] = 90, [UNKNOWN_HERB] = 10, [PLAIN_HERB] = 20.4 }
local values = { [COMMON_PIGMENT] = 150, [RARE_PIGMENT] = 1000.6 }
local bags = { [RICH_HERB] = 12, [POOR_HERB] = 4, [PLAIN_HERB] = 5 }
local yields = {
	-- Per destroyed herb: 0.8 common and 0.05 rare; of 20 casts all gave common, 4 gave rare.
	[RICH_HERB] = { basis = "own", casts = 20, perInput = { [COMMON_PIGMENT] = 0.8, [RARE_PIGMENT] = 0.05, [WORTHLESS_DUST] = 1 },
		chances = { [COMMON_PIGMENT] = { chance = 1, each = 4 }, [RARE_PIGMENT] = { chance = 0.2, each = 1.25 } } },
	[POOR_HERB] = { basis = "researched", casts = 0, perInput = { [COMMON_PIGMENT] = 0.4 },
		chances = { [COMMON_PIGMENT] = { chance = 0.5, min = 3, max = 5 } } },
	[UNPRICED_HERB] = { basis = "counted", casts = 3, perInput = { [COMMON_PIGMENT] = 0.4 } },
	[PLAIN_HERB] = { basis = "researched", casts = 0, perInput = { [COMMON_PIGMENT] = 0.5 } },
}

local function recipe(itemIDs)
	return {
		itemIDs = itemIDs, perCast = PER_CAST,
		priceOf = function(itemID) return prices[itemID] end,
		yieldOf = function(itemID) return yields[itemID] end,
		valueOfItem = function(itemID) return values[itemID] end,
		bagCountOf = function(itemID) return bags[itemID] end,
		nameOf = function(itemID) return names[itemID] end,
	}
end

local function isWhole(number)
	return number == math.floor(number)
end

-- What one cast gives
do
	local results = Logic.ResultRows(yields[RICH_HERB], PER_CAST, function(itemID) return values[itemID] end)
	check("Results: the most valuable material first, one without a value last",
		#results == 3 and results[1].itemID == COMMON_PIGMENT and results[2].itemID == RARE_PIGMENT and results[3].itemID == WORTHLESS_DUST)
	check("Results: worth is for the items of one cast", results[1].worth == 600, results[1].worth)
	check("Results: worth is whole copper", results[2].worth == 250 and isWhole(results[2].worth), results[2].worth)
	check("Results: counted chance and the amount when it drops", results[2].chance == 0.2 and results[2].each == 1.25)
	check("Results: a material without a value has no worth", results[3].worth == nil)
	check("Results: no chance known for a material leaves the average of all casts",
		results[3].chance == nil and results[3].each == 5, results[3].each)

	local researched = Logic.ResultRows(yields[POOR_HERB], PER_CAST, function(itemID) return values[itemID] end)
	check("Results: a researched range shows its middle", researched[1].chance == 0.5 and researched[1].each == 4, researched[1].each)

	local plain = Logic.ResultRows(yields[PLAIN_HERB], PER_CAST, function(itemID) return values[itemID] end)
	check("Results: a yield without chances gives the average of a cast", plain[1].chance == nil and plain[1].each == 2.5, plain[1].each)
end

-- The items the recipe takes
do
	local rows = Logic.InputRows(recipe({ UNKNOWN_HERB, POOR_HERB, UNPRICED_HERB, RICH_HERB, PLAIN_HERB }))
	local order = {}
	for index, row in ipairs(rows) do
		order[index] = row.itemID
	end
	check("Inputs: most profitable first, then those without a profit by name",
		table.concat(order, ",") == table.concat({ RICH_HERB, PLAIN_HERB, POOR_HERB, UNPRICED_HERB, UNKNOWN_HERB }, ","), table.concat(order, ","))

	local rich = rows[1]
	check("Inputs: cost is the items of one cast at the AH price", rich.cost == 500, rich.cost)
	check("Inputs: worth adds up the materials of one cast", rich.worth == 850, rich.worth)
	check("Inputs: profit is worth minus cost", rich.profit == 350, rich.profit)
	check("Inputs: says where the yield comes from", rich.basis == "own" and rich.casts == 20)
	check("Inputs: enough in the bags for a cast", rich.canPlace and rich.inBags == 12)

	local plain = rows[2]
	check("Inputs: copper is whole", plain.cost == 102 and isWhole(plain.worth) and isWhole(plain.profit), plain.cost)

	local poor = rows[3]
	check("Inputs: a loss sorts below a profit and stays a number", poor.profit == 300 - 450, poor.profit)
	check("Inputs: fewer than one cast in the bags cannot be placed", not poor.canPlace and poor.inBags == 4)

	local unpriced = rows[4]
	check("Inputs: no price leaves cost and profit unknown, worth known",
		unpriced.cost == nil and unpriced.profit == nil and unpriced.worth == 300, unpriced.worth)

	local unknown = rows[5]
	check("Inputs: no yield leaves worth and profit unknown, cost known",
		unknown.worth == nil and unknown.profit == nil and unknown.cost == 50 and unknown.basis == nil and unknown.casts == 0)
	check("Inputs: none in the bags", unknown.inBags == 0 and not unknown.canPlace)
end

-- A yield whose materials all lack a value
do
	local rows = Logic.InputRows({
		itemIDs = { RICH_HERB }, perCast = PER_CAST,
		priceOf = function() return 100 end,
		yieldOf = function() return { basis = "own", casts = 1, perInput = { [WORTHLESS_DUST] = 1 } } end,
		valueOfItem = function() return nil end,
		bagCountOf = function() return 0 end,
		nameOf = function() return "Rich" end,
	})
	check("Inputs: nothing it gives has a value, so no worth", rows[1].worth == nil and rows[1].profit == nil)
end

-- The picked row
do
	local rows = Logic.InputRows(recipe({ POOR_HERB, RICH_HERB }))
	check("Pick: the row of the item", Logic.PickedRow(rows, POOR_HERB).itemID == POOR_HERB)
	check("Pick: the first row for an item the recipe does not take", Logic.PickedRow(rows, 999).itemID == RICH_HERB)
	check("Pick: none without rows", Logic.PickedRow({}, RICH_HERB) == nil)
end

if failed > 0 then
	os.exit(1)
end
