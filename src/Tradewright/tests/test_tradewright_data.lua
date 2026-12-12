-- Run with: lua5.1 tests/test_tradewright_data.lua (from Tradewright root); npm test runs it too.
-- The Tradewright_Data addon reads files the desktop app writes: market rows packed in one string per
-- auction house, the community sightings and a restore of the player's own data. Anything in them may
-- be malformed, and nothing may raise. A real market file must also load in the game, which refuses a
-- file with more than 262,143 constants; Lua 5.1 has the same limit, so loading one here proves it.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."
local dataAddon = root .. "/../Tradewright_Data/"

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

-- A fresh copy of the addon, as after a login.
local function loadAddon()
	_G.TradewrightData, _G.TradewrightDataDB = nil, nil
	local chunk, err = loadfile(dataAddon .. "Tradewright_Data.lua")
	assert(chunk, err)
	chunk("Tradewright_Data", {})
	return _G.TradewrightData
end

-- Shipped data files are comments only and load without the app.
do
	local data = loadAddon()
	for _, file in ipairs({ "Data_Market.lua", "Data_History.lua", "Data_Community.lua", "Data_Personal.lua", "Data_Cart.lua" }) do
		local chunk, err = loadfile(dataAddon .. file)
		check("Stub loads: " .. file, chunk ~= nil and pcall(chunk), err)
	end
	check("Stubs: no data", data.IsAvailable() == false)
	check("Stubs: every read is nil", data.GetMarket("3:1084", "2589") == nil and data.GetMarketUpdatedAt("3:1084") == nil
		and data.GetCommunity("retail") == nil and data.GetPersonal("retail") == nil and data.GetCart("retail") == nil
		and data.GetRecipes("retail") == nil)
end

-- Market rows: prices in copper, the sale rate in thousandths, the sales a day in hundredths.
do
	local data = loadAddon()
	data.Load("market", "3:1084", 1700000000,
		"2589,1234,500,1500,125,350;190396:415:0:0,99,,,,;;bad,1,2,3,4,5;12345,x,1;7,,,,;8")
	data.Load("market", "3", 1700000100, "2589,40,10000,45,900,12345")
	data.Load("market", "3:ah111:c", 1700000200, "2770,77,1,,,")
	check("Market: available after a load", data.IsAvailable())
	local row = data.GetMarket("3:1084", "2589")
	check("Market: fields", row and row.minBuyout == 1234 and row.quantity == 500 and row.usualPrice == 1500
		and row.saleRate == 0.125 and row.soldPerDay == 3.5 and row.updatedAt == 1700000000)
	check("Market: a number item key reads the same", data.GetMarket("3:1084", 2589) == row)
	local variant = data.GetMarket("3:1084", "190396:415:0:0")
	check("Market: item key with level, empty fields are nil", variant and variant.minBuyout == 99
		and variant.quantity == nil and variant.usualPrice == nil and variant.saleRate == nil and variant.soldPerDay == nil)
	check("Market: rows without an item key are skipped", data.GetMarket("3:1084", "bad") == nil)
	local broken = data.GetMarket("3:1084", "12345")
	check("Market: a field that is no number is nil", broken and broken.minBuyout == nil and broken.quantity == 1)
	check("Market: a row with the item key only", data.GetMarket("3:1084", "8") ~= nil and data.GetMarket("3:1084", "7") ~= nil)
	local commodity = data.GetMarket("3", "2589")
	check("Market: commodities are their own market", commodity and commodity.minBuyout == 40 and commodity.soldPerDay == 123.45)
	check("Market: Forever commodities", (data.GetMarket("3:ah111:c", "2770") or {}).minBuyout == 77)
	check("Market: updated at", data.GetMarketUpdatedAt("3") == 1700000100 and data.GetMarketUpdatedAt("1:1") == nil)
	check("Market: unknown market or item", data.GetMarket("1:1", "2589") == nil and data.GetMarket("3", "1") == nil)
	check("Market: nil item key", data.GetMarket("3", nil) == nil)
end

-- Realms of a connected realm read its house; full item keys fall back to the server's bare ids.
do
	local data = loadAddon()
	data.Alias("3:1301", "3:1084")
	data.Load("market", "3:1084", 1700000000, "2589,100,,,,;190396,200,,,,;82800:0:0:39,300,,,,;82800,999,,,,")
	data.Alias("3:1302", "3:1084")
	check("Alias: given before the house", (data.GetMarket("3:1301", "2589") or {}).minBuyout == 100)
	check("Alias: given after the house", (data.GetMarket("3:1302", "2589") or {}).minBuyout == 100)
	check("Alias: updated at", data.GetMarketUpdatedAt("3:1301") == 1700000000)
	check("Alias: an unknown realm reads nothing", data.GetMarket("3:9999", "2589") == nil)
	check("Item key: level and suffix fall back to the item id",
		(data.GetMarket("3:1084", "190396:415:6:0") or {}).minBuyout == 200)
	check("Item key: a battle pet falls back to its species", (data.GetMarket("3:1084", "82800:25:0:39") or {}).minBuyout == 300)
	check("Item key: unknown variant of an unknown item", data.GetMarket("3:1084", "5:1:1:0") == nil)
	check("Alias: malformed calls ignored", pcall(data.Alias, nil, 3) and data.IsAvailable())
end

-- Calls that cannot be used are ignored, never raised.
do
	local data = loadAddon()
	local ok = pcall(function()
		data.Load("market", "3:1", 1, { "not", "a", "string" })
		data.Load("market", nil, 1, "1,2")
		data.Load("community", "retail", 1, "not a table")
		data.Load("personal", "retail", nil, {})
		data.Load("nonsense", "retail", 1, {})
		data.Load()
	end)
	check("Malformed calls: no error", ok)
	check("Malformed calls: nothing loaded", data.IsAvailable() == false and data.GetPersonal("retail") == nil)
	data.Load("market", "3:2", "not a time", "1,2")
	check("Malformed time: rows still load", (data.GetMarket("3:2", "1") or {}).minBuyout == 2 and data.GetMarketUpdatedAt("3:2") == nil)
end

-- Community and personal data per game version; a restore is merged once.
do
	local data = loadAddon()
	local community = { npcs = {}, collected = {} }
	data.Load("community", "forever", 1700000000, community)
	check("Community: per game version", data.GetCommunity("forever") == community and data.GetCommunity("retail") == nil)
	local personal = { characters = {} }
	data.Load("personal", "retail", 1700000500, personal)
	local got, exportedAt = data.GetPersonal("retail")
	check("Personal: table and export time", got == personal and exportedAt == 1700000500)
	data.MarkPersonalApplied("retail", exportedAt)
	check("Personal: gone once applied", data.GetPersonal("retail") == nil)
	check("Personal: remembered in the saved variables", TradewrightDataDB.personalApplied.retail == 1700000500)
	data.Load("personal", "retail", 1700000900, personal)
	check("Personal: a newer restore comes back", select(2, data.GetPersonal("retail")) == 1700000900)
	_G.TradewrightDataDB = "damaged"
	check("Personal: damaged saved variables do not raise", pcall(data.GetPersonal, "retail"))
end

-- Carts per game version, read at every login.
do
	local data = loadAddon()
	local carts = { carts = { { marketKey = "3:1084", lines = {} } } }
	data.Load("cart", "retail", 1700000000, carts)
	data.Load("cart", "forever", 1700000000, { lines = {} })
	data.Load("cart", "classic", 1700000000, "nonsense")
	local got, updatedAt = data.GetCart("retail")
	check("Cart: the carts and when they were written", got == carts and updatedAt == 1700000000 and data.IsAvailable())
	check("Cart: a payload without carts is ignored", data.GetCart("forever") == nil and data.GetCart("classic") == nil)
	check("Cart: read again, not used up", data.GetCart("retail") == carts)
	data.Alias("3:1305", "3:1084")
	check("Cart: a realm's key resolves to its connected realm's", data.ResolveMarketKey("3:1305") == "3:1084"
		and data.ResolveMarketKey("3:ah111") == "3:ah111")
end

-- A real-sized market file: three houses of 40,000 rows each, generated and loaded like the game does.
do
	local ROWS, HOUSES = 40000, 3
	local path = os.tmpname()
	local file = assert(io.open(path, "w"))
	for house = 1, HOUSES do
		local rows = {}
		for i = 1, ROWS do
			local itemID = 100000 + i
			local itemKey = i % 5 == 0 and string.format("%d:%d:0:0", itemID, 400 + i % 90) or tostring(itemID)
			rows[i] = string.format("%s,%d,%d,%d,%d,%d", itemKey, i * 37 + house, i % 997, i * 41, i % 1000, i % 10000)
		end
		file:write(string.format('TradewrightData.Load("market", "3:%d", %d, "%s")\n', 1000 + house, 1700000000 + house,
			table.concat(rows, ";")))
	end
	file:close()
	local data = loadAddon()
	local chunk, err = loadfile(path)
	os.remove(path)
	check("Large market file compiles under the constant limit", chunk ~= nil, err)
	check("Large market file runs", chunk and pcall(chunk))
	local row = data.GetMarket("3:1003", "140000:" .. (400 + 40000 % 90) .. ":0:0")
	check("Large market file: last row of the last house", row and row.minBuyout == 40000 * 37 + 3, row and row.minBuyout)
	check("Large market file: first house", (data.GetMarket("3:1001", "100001") or {}).usualPrice == 41)
end

-- The recipe catalogue: rows split by newlines, fields by tabs, unpacked once on the first read.
do
	local data = loadAddon()
	data.Load("recipes", "retail", 1700000000, {
		p = "164\tBlacksmithing\n197\tTailoring",
		r = table.concat({
			"1001\t197\t2580\t1\t2589:3,2592:1\tBolt of Linen Cloth",
			"1002\t197\t0\t1\t2589:2,2589:1\tCloth Enchant",
			"1003\t164\t2850\t5\t\tSomething From Nothing",
			"broken row",
			"1004\t164\t2851\t\t2770:4\tBronze Bar",
		}, "\n"),
	})
	data.Load("recipes", "forever", 1700000000, { p = "", r = 7 })
	local catalogue = data.GetRecipes("retail")
	check("Recipes: professions", catalogue and catalogue.professions[164] == "Blacksmithing" and catalogue.professions[197] == "Tailoring")
	local bolt = catalogue and catalogue.byOutput[2580] and catalogue.byOutput[2580][1]
	check("Recipes: a recipe by its output", bolt and bolt.id == 1001 and bolt.professionId == 197 and bolt.outputItemId == 2580
		and bolt.outputQty == 1 and bolt.name == "Bolt of Linen Cloth" and #bolt.reagents == 2
		and bolt.reagents[1].itemId == 2589 and bolt.reagents[1].quantity == 3)
	local linenUses = catalogue and catalogue.byReagent[2589] or {}
	check("Recipes: uses of a reagent with their quantity, one per recipe", #linenUses == 2 and linenUses[1].recipe == bolt
		and linenUses[1].quantity == 3 and linenUses[2].recipe.id == 1002 and linenUses[2].quantity == 3)
	check("Recipes: output 0 crafts no item", linenUses[2] and linenUses[2].recipe.outputItemId == nil and catalogue.byOutput[0] == nil)
	local empty = catalogue and catalogue.byOutput[2850] and catalogue.byOutput[2850][1]
	check("Recipes: no reagents", empty and #empty.reagents == 0 and empty.outputQty == 5)
	check("Recipes: a missing quantity is one", catalogue and catalogue.byOutput[2851][1].outputQty == 1)
	check("Recipes: unpacked once", data.GetRecipes("retail") == catalogue)
	check("Recipes: unknown game version, malformed payload", data.GetRecipes("classic") == nil and data.GetRecipes("forever") == nil)
end

-- A big house unpacked inside background work pauses every 100 rows. Whoever asks meanwhile unpacks
-- it alone and gets every row: half-unpacked rows are never handed out.
do
	local data = loadAddon()
	local parts = {}
	for itemID = 1, 250 do
		parts[#parts + 1] = itemID .. "," .. itemID * 10 .. ",,,,"
	end
	data.Load("market", "3:1084", 1700000000, table.concat(parts, ";"))
	local pauses, rows = 0, nil
	local routine = coroutine.create(function() rows = data.GetMarketRows("3:1084") end)
	coroutine.resume(routine)
	while coroutine.status(routine) ~= "dead" do
		pauses = pauses + 1
		if pauses == 1 then
			local meanwhile, count = data.GetMarketRows("3:1084"), 0
			for _ in pairs(meanwhile) do
				count = count + 1
			end
			check("Pauses: a read while the background unpack waits gets every row", count == 250, count)
		end
		coroutine.resume(routine)
	end
	check("Pauses: background unpacking pauses every 100 rows", pauses == 2, pauses)
	check("Pauses: background unpacking gives the same rows", rows and rows["250"] and rows["250"].minBuyout == 2500)
	local plain = loadAddon()
	plain.Load("market", "3:1084", 1700000000, table.concat(parts, ";"))
	check("Pauses: outside background work it unpacks in one go", plain.GetMarketRows("3:1084")["1"].minBuyout == 10)
end

if failed > 0 then
	print(failed .. " Tradewright_Data check(s) failed")
	os.exit(1)
end
print("All Tradewright_Data checks passed")
