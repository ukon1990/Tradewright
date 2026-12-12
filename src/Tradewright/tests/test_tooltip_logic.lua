-- Run with: lua5.1 tests/test_tooltip_logic.lua (from Tradewright root)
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
for _, file in ipairs({ "Tradewright_CoreHelpers.lua", "Tradewright_MarketSignals.lua", "Tradewright_TooltipLogic.lua" }) do
	local chunk, err = loadfile(root .. "/src/util/" .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
local TL = pe.TooltipLogic
assert(TL, "TooltipLogic missing")

-- Money as plain copper so the expected text is easy to read.
local function opts(detail)
	return {
		detail = detail,
		money = function(c) return tostring(c) .. "c" end,
		moneyShort = function(c) return tostring(c) .. "c" end,
		number = function(n) return tostring(math.floor(n + 0.5)) end,
	}
end
local function find(block, label)
	for _, line in ipairs(block.lines) do
		if line.label == label then
			return line
		end
	end
end

-- Owners
local maelis = { name = "Maelis", bags = { [1] = 200, [2] = 3 }, bank = {} }
local bankey = { name = "Bånkey", bags = { [1] = 240 }, bank = { [1] = 1000, [3] = 4 } }
local thalric = { name = "Thalric", bags = {}, bank = { [1] = 40 } }
local characters = { ["Maelis-R"] = maelis, ["Bankey-R"] = bankey, ["Thalric-R"] = thalric }
local owners, total = TL.Owners(characters, 1)
check("Owners: largest first", #owners == 3 and owners[1].name == "Bånkey" and owners[2].name == "Maelis")
check("Owners: split and total", owners[1].bags == 240 and owners[1].bank == 1000 and total == 1480)
check("Owners: nobody", #TL.Owners(characters, 99) == 0)
local others, othersTotal = TL.Owners(characters, 1, "Bankey-R")
check("Owners: skips one character", #others == 2 and othersTotal == 240)
check("Owners: no characters", #TL.Owners(nil, 1) == 0)

-- Age
check("Age: minutes", TL.AgeText(30) == "1 min ago" and TL.AgeText(600) == "10 min ago")
check("Age: hours", TL.AgeText(3 * 3600) == "3 h ago")
check("Age: days", TL.AgeText(3 * 86400) == "3 days ago")

-- Nothing to show
check("Block: no summary", TL.BuildLines(nil, opts()) == nil)
check("Block: nothing known", TL.BuildLines({ ownedAll = 5, vendor = 10 }, opts()) == nil)
check("Block: only own sales shows nothing until Shift", TL.BuildLines({ avgSale = 50 }, opts()) == nil)
do
	local block = TL.BuildLines({ routeHint = true }, opts())
	check("Block: an item looted somewhere says how to get its routes", block ~= nil and block.lines[#block.lines].label == "Ctrl-click for a route")
end
do
	local block = TL.BuildLines({ supplies = { { characterKey = "Brannoc-Stone", quantity = 20 }, { characterKey = "Tindra", quantity = 5 } } }, opts())
	local line = block and find(block, "Supplies")
	check("Block: an item on the supply list says who waits for how many", line ~= nil and line.value == "20 for Brannoc · 5 for Tindra")
end
check("Block: sale rate with Shift", find(TL.BuildLines({ saleRate = 0.62 }, opts(true)), "You sold").value == "62% of posted")
check("Block: sale rate hidden without Shift", TL.BuildLines({ saleRate = 0.5 }, opts()) == nil)
check("Block: own sales with Shift", find(TL.BuildLines({ avgSale = 50 }, opts(true)), "Your average sale").value == "50c")

-- Compact block
local ore = {
	price = 12000, priceAge = 3 * 3600, priceStale = false, average = 10500, low = 9000, high = 13000, trend = 14.3,
	usualDays = 14, listed = 4210, sellsPerDay = 800, ownedAll = 280, listedByYou = 40, vendor = 1200, vendorBeatsAh = false,
	craftCost = 9500, profit = 1900, margin = 20, avgSale = 11800, protection = { post = 20, mail = math.huge },
	owners = { { name = "Maelis", bags = 200, bank = 0 }, { name = "Bånkey", bags = 0, bank = 80, warband = 5 } },
	recipeUse = { usedCount = 6, professions = { "Alchemy", "Cooking" }, crafters = {} },
}
local compact = TL.BuildLines(ore, opts(false))
check("Compact: four lines and one per holder", #compact.lines == 6, #compact.lines)
check("Compact: holders without Shift", find(compact, "Maelis").value == "200 bags" and find(compact, "Bånkey").value == "80 bank · 5 warband")
local banked = TL.BuildLines({ ownedAll = 3, owners = { { name = "Me", bags = 1, bank = 2 } } }, opts())
check("Block: no price, but a banked copy", banked and find(banked, "Me").value == "1 bags · 2 bank")
check("Block: no price, held by another character",
	TL.BuildLines({ ownedAll = 3, owners = { { key = "Alt-R", name = "Alt", bags = 3, bank = 0 } } }, opts()) ~= nil)
check("Block: no price, only in own bags shows nothing",
	TL.BuildLines({ ownedAll = 3, owners = { { name = "Me", bags = 3, bank = 0 } } }, opts()) == nil)
check("Compact: header shows the source and age", compact.header.right == "Your scan, 3 h ago" and compact.header.tone == nil)
check("Compact: price with trend", compact.lines[1].label == "Price" and compact.lines[1].value == "12000c  +14% usual"
	and compact.lines[1].tone == "success", compact.lines[1].value)
check("Compact: usual with range", compact.lines[2].label == "Usual" and compact.lines[2].value == "10500c  (9000c – 13000c)")
check("Compact: listed with sales a day", compact.lines[3].value == "4210 · ~800 sold/day", compact.lines[3].value)
check("Compact: owned, worth and listed", compact.lines[4].value == "280 · worth 3360000c · 40 listed", compact.lines[4].value)
check("Compact: no craft or vendor line", not find(compact, "Craft cost") and not find(compact, "Vendor pays"))

-- Variations
local stale = TL.BuildLines({ price = 100, priceAge = 9 * 3600, priceStale = true }, opts())
check("Stale: orange age", stale.header.tone == "warning" and stale.header.right == "Your scan, 9 h ago")
local fromServer = TL.BuildLines({ price = 100, priceAge = 14 * 60, priceFromServer = true }, opts())
check("Server price: header names the server and its age", fromServer.header.right == "Server, 14 min ago")
local serverUsual = TL.BuildLines({ price = 100, average = 120, usualFromServer = true }, opts())
check("Server usual price: says so", find(serverUsual, "Usual") and find(serverUsual, "Usual").value == "120c · Server")
local estimate = TL.BuildLines({ estimate = 500, ownedAll = 2 }, opts())
check("Estimate: header says so", estimate.header.right == "estimate" and estimate.lines[1].value == "500c")
check("Estimate: worth uses it", find(estimate, "You own").value == "2 · worth 1000c")
local cheap = TL.BuildLines({ price = 100, trend = -20, average = 125, listed = 3, sellsPerDay = 2.5 }, opts())
check("Trend: below usual is info", cheap.lines[1].tone == "info" and cheap.lines[1].value == "100c  -20% usual")
check("Usual: 7-day label without a usual price, no range", cheap.lines[2].label == "7-day avg" and cheap.lines[2].value == "125c")
check("Listed: slow sellers keep a decimal", cheap.lines[3].value == "3 · ~2.5 sold/day", cheap.lines[3].value)
check("Owned: nothing owned, no line", not find(cheap, "You own"))
local onlyListed = TL.BuildLines({ price = 100, ownedAll = 0, listedByYou = 7 }, opts())
check("Owned: only listed", find(onlyListed, "You own").value == "0 · 7 listed")
local junk = TL.BuildLines({ price = 100, vendor = 150, vendorBeatsAh = true }, opts())
local vendorLine = find(junk, "Vendor pays")
check("Vendor: shown without Shift when it beats the AH", vendorLine and vendorLine.tone == "warning"
	and vendorLine.value == "150c · more than the AH")
junk = TL.BuildLines({ price = 100, vendor = 150, vendorBeatsAh = true }, opts(true))
local count = 0
for _, line in ipairs(junk.lines) do
	count = count + (line.label == "Vendor pays" and 1 or 0)
end
check("Vendor: not repeated with Shift", count == 1)

-- Detail block
local detail = TL.BuildLines(ore, opts(true))
check("Detail: craft cost and profit", find(detail, "Craft cost").value == "9500c"
	and find(detail, "Profit after cut").value == "+1900c  +20%" and find(detail, "Profit after cut").tone == "success")
check("Detail: protection", find(detail, "Protected from").value == "posting, keep 20 · mail")
check("Detail: vendor", find(detail, "Vendor pays").value == "1200c" and find(detail, "Vendor pays").tone == nil)
check("Detail: used in", find(detail, "Used in").value == "6 recipes (Alchemy, Cooking)")
check("Detail: no crafters, no line", not find(detail, "Crafted by"))
local function indexOf(block, label)
	for index, line in ipairs(block.lines) do
		if line.label == label then
			return index
		end
	end
end
check("Detail: groups in order, each under its heading", indexOf(detail, "Selling") < indexOf(detail, "Your average sale")
	and indexOf(detail, "Your average sale") < indexOf(detail, "Crafting it") and indexOf(detail, "Crafting it") < indexOf(detail, "Craft cost")
	and indexOf(detail, "Craft cost") < indexOf(detail, "Crafting with it") and indexOf(detail, "Crafting with it") < indexOf(detail, "Used in")
	and indexOf(detail, "Used in") < indexOf(detail, "Protected from") and find(detail, "Crafting it").tone == "heading")
local hiddenOpts = opts(true)
hiddenOpts.hidden = { crafting = true, market = true }
local trimmed = TL.BuildLines(ore, hiddenOpts)
check("Settings: a hidden group and its heading are left out", not find(trimmed, "Craft cost") and not find(trimmed, "Crafting it")
	and not find(trimmed, "Price") and find(trimmed, "Used in") ~= nil)
local short = TL.BuildLines(ore, opts())
local headings = 0
for _, line in ipairs(short.lines) do
	headings = headings + (line.tone == "heading" and 1 or 0)
end
check("Without Shift: no headings, no Shift-only lines", headings == 0 and not find(short, "Craft cost") and not find(short, "Used in"))
local loss = TL.BuildLines({ price = 100, craftCost = 150, profit = -55, margin = -36.7, protection = { post = math.huge } }, opts(true))
check("Detail: loss is danger", find(loss, "Profit after cut").tone == "danger" and find(loss, "Profit after cut").value == "-55c  -37%")
check("Detail: protected from posting", find(loss, "Protected from").value == "posting")
local many = { price = 100, ownedAll = 70, owners = {} }
for i = 1, 7 do
	many.owners[i] = { name = "Char" .. i, bags = 10, bank = 0 }
end
local manyBlock = TL.BuildLines(many, opts(true))
check("Holders: five characters, then the rest counted", find(manyBlock, "Char5") and not find(manyBlock, "Char6")
	and find(manyBlock, "and 2 more"))

-- Recipes
local use = TL.RecipeUse({
	usedBy = {
		{ recipeID = 1, professionName = "Alchemy" }, { recipeID = 1, professionName = "Alchemy" },
		{ recipeID = 2, professionName = "Alchemy" }, { recipeID = 3, professionName = "Cooking" },
	},
	producedBy = {
		{ characterLabel = "Maelis - Realm", professionName = "Mining" },
		{ characterLabel = "Maelis - Realm", professionName = "Mining" },
		{ characterKey = "Thalric-R", professionName = "Mining" },
	},
})
check("Recipes: a recipe known twice counts once", use.usedCount == 3)
check("Recipes: professions once each", #use.professions == 2 and use.professions[1] == "Alchemy")
check("Recipes: crafters by name", #use.crafters == 2 and use.crafters[1] == "Maelis (Mining)" and use.crafters[2] == "Thalric-R (Mining)",
	table.concat(use.crafters, "|"))
local single = TL.BuildLines({ price = 1, recipeUse = { usedCount = 1, professions = { "Cooking" }, crafters = { "Maelis (Mining)" } } }, opts(true))
check("Recipes: singular", find(single, "Used in").value == "1 recipe (Cooking)" and find(single, "Crafted by").value == "Maelis (Mining)")
check("Recipes: empty", TL.RecipeUse({}).usedCount == 0 and #TL.RecipeUse({}).crafters == 0)

-- Salvage value
do
	local block = TL.BuildLines({ salvage = {
		{ action = "disenchant", value = 150, basis = "researched", casts = 0 },
		{ action = "prospect", value = 200, perCast = 5, basis = "own", casts = 32 },
	} }, opts(false))
	check("Salvage: an item with only a salvage value still gets a block", block ~= nil)
	check("Salvage: researched yields read as an estimate", find(block, "Disenchant value").value == "150c · estimate")
	check("Salvage: a prospect is valued for the ore one cast takes, counted outcomes say how many and whose",
		find(block, "Prospecting value, for 5").value == "200c · 32 counted · Your data")
	check("Salvage: nothing known, no line", find(TL.BuildLines({ price = 10 }, opts(false)), "Disenchant value") == nil)
end

-- Where a milled or prospected item comes from
do
	local sources = {}
	for index, name in ipairs({ "Mageroyal", "Briarthorn", "Swiftthistle", "Bruiseweed" }) do
		sources[index] = { action = "mill", name = name, perCast = 5, quantity = 2.9, costEach = index < 4 and 100 * index or nil }
	end
	local block = TL.BuildLines({ salvageSources = sources }, opts(false))
	check("Sources: the herb, what one cast gives, and the cost of one", block.lines[1].label == "Milled from"
		and block.lines[1].value == "Mageroyal · 2.9 per 5 · 100c each", block.lines[1].value)
	check("Sources: at most three lines", #block.lines == 3)
	local unpriced = TL.BuildLines({ salvageSources = { { action = "prospect", name = "Copper Ore", perCast = 5, quantity = 0.5 } } }, opts(false))
	check("Sources: without a price for the ore, no cost", unpriced.lines[1].label == "Prospected from"
		and unpriced.lines[1].value == "Copper Ore · 0.5 per 5")
end

do
	local recipes = TL.RecipeUse({
		usedBy = { { recipeID = 1, professionName = "Smithing" }, { recipeID = 1, professionName = "Smithing" }, { recipeID = 2, professionName = "Mining" } },
		producedBy = { { recipeName = "Copper Bar", professionName = "Mining", outputQuantity = 2,
			reagents = { { itemId = 5, quantity = 3, name = "Copper Ore", cost = 90 } } } },
	})
	check("RecipeUse: recipes counted once", recipes.usedCount == 2 and recipes.usedRecipes[1] and recipes.usedRecipes[2])
	local top = TL.TopRecipes({
		{ recipeID = 1, outputName = "A", profit = 10 }, { recipeID = 2, outputName = "B", profit = 30 },
		{ recipeID = 3, outputName = "C", profit = 99 }, { recipeID = 1, outputName = "D", profit = -5 },
	}, recipes.usedRecipes)
	check("TopRecipes: only the item's recipes with a profit, best first", #top == 2 and top[1].name == "B" and top[2].name == "A")
	local fifteen = {}
	for index = 1, 15 do
		fifteen[index] = { recipeID = 1, outputName = "R" .. index, profit = index }
	end
	local prices = { [10] = 500, [11] = 40, [12] = 100 }
	local unlearned = TL.TopRecipes({}, {}, {
		{ recipeName = "Bolt", professionName = "Tailoring", outputItemID = 10, outputQuantity = 1, reagents = { { itemId = 11, quantity = 5 } } },
		{ recipeName = "Loss", outputItemID = 12, reagents = { { itemId = 11, quantity = 5 } } },
		{ recipeName = "No price", outputItemID = 99, reagents = {} },
	}, { sale = function(itemID) return prices[itemID] end, reagent = function(itemID) return prices[itemID] end })
	check("TopRecipes: unlearned recipes priced at market, losses and unpriced left out",
		#unlearned == 1 and unlearned[1].profit == 300 and unlearned[1].unlearned)
	local unlearnedBlock = TL.BuildLines({ price = 100, topRecipes = unlearned }, opts(true))
	check("Block: an unlearned use says so", find(unlearnedBlock, "   Bolt (Tailoring, not learned)") ~= nil)
	check("TopRecipes: at most ten", #TL.TopRecipes(fifteen, { [1] = true }) == 10)
	local block = TL.BuildLines({ price = 100, recipeUse = recipes, madeBy = recipes.madeBy, topRecipes = top }, opts(true))
	check("Block: made by with its reagents", find(block, "Made by") and find(block, "   3 × Copper Ore").value == "90c")
	check("Block: most profitable uses", find(block, "Most profitable uses") and find(block, "   B").value == "+30c")
	check("Block: Shift hint without Shift", TL.BuildLines({ price = 100 }, opts()).hint ~= nil and block.hint == nil)
end

if failed > 0 then
	print(string.format("%d failure(s)", failed))
	os.exit(1)
end
print("All tooltip logic checks passed")
