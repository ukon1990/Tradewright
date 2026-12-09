-- Run with: lua5.1 tests/test_source_logic.lua (from Tradewright root)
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
for _, file in ipairs({
	"Tradewright_SourceLogic.lua", "Tradewright_NpcInfoLogic.lua", "Tradewright_DensityLogic.lua",
	"Tradewright_SourceShipping.lua", "Tradewright_SavedFormatLogic.lua",
}) do
	local chunk, err = loadfile(root .. "/src/util/" .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
local SL = pe.SourceLogic
assert(SL, "SourceLogic missing")

local THUNDER_BLUFF, MULGORE = 1456, 1412
local UNA, KODO = 3007, 2956
local LIGHT_LEATHER, FINE_THREAD, PATTERN = 2318, 2321, 5786

-- What a GUID stands for
do
	local kind, id = SL.SourceOfGUID("Creature-0-4460-1-12-3007-000012AB34")
	check("GUID: creature id", kind == "npc" and id == 3007)
	kind, id = SL.SourceOfGUID("GameObject-0-4460-1-12-1731-000012AB34")
	check("GUID: object id", kind == "object" and id == 1731)
	check("GUID: a player, an item and nothing give nil",
		SL.SourceOfGUID("Player-4460-0012AB34") == nil and SL.SourceOfGUID("Item-4460-0-40000012AB34") == nil and SL.SourceOfGUID(nil) == nil)
	local sourceKind, sourceID = SL.ParseSourceKey(SL.SourceKey("gather", 2956))
	check("Source key: round trip", sourceKind == "gather" and sourceID == 2956)
end

-- Places stay few
do
	local places = {}
	check("Place: first one is kept", SL.AddPlace(places, { mapID = MULGORE, x = 0.5012, y = 0.3 }) and #places == 1)
	check("Place: kept to a thousandth of the map", places[1][2] == 0.501)
	check("Place: one nearby is the same place", not SL.AddPlace(places, { mapID = MULGORE, x = 0.505, y = 0.305 }) and #places == 1)
	check("Place: the same spot on another map is another place", SL.AddPlace(places, { mapID = THUNDER_BLUFF, x = 0.5, y = 0.3 }))
	check("Place: no position, nothing kept", not SL.AddPlace(places, { mapID = MULGORE }) and not SL.AddPlace(places, nil))
	for step = 1, 30 do
		SL.AddPlace(places, { mapID = MULGORE, x = step * 0.03, y = 0.9 })
	end
	local onMulgore = 0
	for _, place in ipairs(places) do
		onMulgore = onMulgore + (place[1] == MULGORE and 1 or 0)
	end
	check("Place: a map holds at most 12", onMulgore == SL.PLACES_PER_MAP, onMulgore)
end

-- Vendors
do
	local store = SL.EnsureStore(nil, "me")
	local key = SL.RememberNpc(store, { npcID = UNA, name = "Una", faction = "Horde", place = { mapID = THUNDER_BLUFF, x = 0.42, y = 0.43 } })
	SL.RecordSold(store, key, { [FINE_THREAD] = { price = 100, seenAt = 10 }, [PATTERN] = { price = 550, limited = true, seenAt = 10 } })
	local sellers = SL.SellersOf({ store }, FINE_THREAD, "Horde")
	check("Sold: seller by name with price and place",
		sellers.Una and sellers.Una.price == 100 and sellers.Una.mapID == THUNDER_BLUFF and sellers.Una.x == 0.42)
	check("Sold: limited stock is passed on", SL.SellersOf({ store }, PATTERN, "Horde").Una.limited == true)
	check("Sold: the other faction's vendor is left out", next(SL.SellersOf({ store }, FINE_THREAD, "Alliance")) == nil)
	SL.RememberNpc(store, { npcID = UNA, name = "Una", faction = "Alliance" })
	check("Sold: a vendor met by both factions sells to both", SL.SellersOf({ store }, FINE_THREAD, "Alliance").Una ~= nil)
	check("Sold: unknown item", next(SL.SellersOf({ store }, 1, "Horde")) == nil)

	local shipped = SL.EnsureStore({})
	SL.RememberNpc(shipped, { npcID = UNA, name = "Una", faction = "Horde", place = { mapID = THUNDER_BLUFF, x = 0.42, y = 0.43 } })
	SL.RecordSold(shipped, UNA, { [FINE_THREAD] = { price = 90, seenAt = 1 } })
	check("Stores: the own sighting wins over the shipped one", SL.SellersOf({ shipped, store }, FINE_THREAD, "Horde").Una.price == 100)
	local own = SL.EnsureStore(nil, "me")
	check("Stores: shipped data answers alone", SL.SellersOf({ shipped, own }, FINE_THREAD, "Horde").Una.price == 90)
end

-- Trainers
do
	local store = SL.EnsureStore(nil, "me")
	local una = SL.RememberNpc(store, { npcID = UNA, name = "Una", faction = "Horde", place = { mapID = THUNDER_BLUFF, x = 0.42, y = 0.43 } })
	local karolek = SL.RememberNpc(store, { npcID = 3365, name = "Karolek", faction = "Horde", place = { mapID = 1454, x = 0.63, y = 0.44 } })
	SL.RecordTaught(store, "taught", una, { ["165"] = { ["Dusky Belt"] = { skillRequired = 170, cost = 2250, seenAt = 100 } } })
	SL.RecordTaught(store, "taught", karolek, { ["165"] = { ["Dusky Belt"] = { skillRequired = 170, cost = 2000, seenAt = 200 } } })
	SL.RecordTaught(store, "ranks", una, { ["165"] = { ["Expert Leatherworker"] = { skillRequired = 125, cost = 5000, seenAt = 100 } } })
	local belt = SL.TaughtOf({ store }, "taught", "165", "Horde")["Dusky Belt"]
	check("Taught: terms from the newer sighting", belt.cost == 2000 and belt.skillRequired == 170)
	check("Taught: every trainer with its place", belt.trainers.Una.mapID == THUNDER_BLUFF and belt.trainers.Karolek.x == 0.63)
	SL.RecordTaught(store, "taught", una, { ["165"] = { ["Dusky Belt"] = { skillRequired = 170, cost = 9999, seenAt = 50 } } })
	check("Taught: an older sighting does not change the terms", SL.TaughtOf({ store }, "taught", "165", "Horde")["Dusky Belt"].cost == 2000)
	check("Taught: rank training is kept apart", SL.TaughtOf({ store }, "ranks", "165", "Horde")["Expert Leatherworker"].cost == 5000
		and SL.TaughtOf({ store }, "taught", "165", "Horde")["Expert Leatherworker"] == nil)
	local forAlliance = SL.TaughtOf({ store }, "taught", "165", "Alliance")["Dusky Belt"]
	check("Taught: the other faction sees the terms but no trainer", forAlliance.cost == 2000 and next(forAlliance.trainers) == nil)
	check("Taught: another profession has nothing", next(SL.TaughtOf({ store }, "taught", "197", "Horde")) == nil)
end

-- Loot
local function looted(items, coin)
	return { items = items or {}, coin = coin }
end

do
	local bySource = SL.LootBySource({
		{ itemID = LIGHT_LEATHER, tallied = true, sources = { { guid = "a", quantity = 2 }, { guid = "b", quantity = 1 } } },
		{ itemID = 117, tallied = false, sources = { { guid = "a", quantity = 1 } } },
		{ coin = true, sources = { { guid = "a", quantity = 37 } } },
		{ itemID = nil, sources = { { guid = "c" } } },
	})
	check("Loot: each source of a slot gets its own amount", bySource.a.items[LIGHT_LEATHER] == 2 and bySource.b.items[LIGHT_LEATHER] == 1)
	check("Loot: an item that is not tallied is left out", bySource.a.items[117] == nil)
	check("Loot: coin goes to its source", bySource.a.coin == 37 and bySource.b.coin == 0)
	check("Loot: a source that held nothing of interest was still opened", bySource.c and next(bySource.c.items) == nil)

	check("Tallied: crafting items and recipes, priced or not", SL.IsTalliedItem({ classID = 7 }) and SL.IsTalliedItem({ classID = 9 }))
	check("Tallied: gear and junk once they sell", SL.IsTalliedItem({ classID = 4, sellPrice = 12 })
		and SL.IsTalliedItem({ classID = 15, hasAuctionPrice = true }) and not SL.IsTalliedItem({ classID = 4, sellPrice = 0 }))
	check("Holds anything: coin or a counted item, a quest object's loot holds nothing",
		SL.HoldsAnything({ coin = 5, items = {} }) and SL.HoldsAnything({ coin = 0, items = { [2770] = 1 } })
		and not SL.HoldsAnything(SL.LootBySource({ { itemID = 5000, tallied = false, sources = { { guid = "g", quantity = 1 } } } }).g))
	check("Tallied: never a quest item", not SL.IsTalliedItem({ classID = 12, sellPrice = 5 }))

	local store = SL.EnsureStore(nil, "me")
	SL.RememberNpc(store, { npcID = KODO, name = "Adult Plainstrider", place = { mapID = MULGORE, x = 0.5, y = 0.5 } })
	local gather = SL.SourceKey("gather", KODO)
	SL.RecordLoot(store, gather, looted({ [LIGHT_LEATHER] = 1 }))
	SL.RecordLoot(store, gather, looted())
	SL.RecordLoot(store, gather, looted({ [LIGHT_LEATHER] = 1 }))
	SL.RecordLoot(store, gather, looted())
	SL.RememberObject(store, 1731, { mapID = MULGORE, x = 0.2, y = 0.2 }, "Copper Vein")
	SL.RecordLoot(store, SL.SourceKey("object", 1731), looted({ [LIGHT_LEATHER] = 1 }))
	SL.RecordLoot(store, SL.SourceKey("fishing", MULGORE), looted({ [6291] = 1 }))
	check("Loot: one of an item per loot is saved as a plain number", store.tallies[1][gather].items[LIGHT_LEATHER] == 2)
	local drops = SL.DropSources({ store }, LIGHT_LEATHER)
	check("Drops: the likeliest source first", #drops == 2 and drops[1].kind == "object" and drops[1].share == 1)
	check("Drops: held out of opened", drops[2].held == 2 and drops[2].opened == 4 and drops[2].share == 0.5)
	check("Drops: a creature has its name and places", drops[2].kind == "gather" and drops[2].name == "Adult Plainstrider" and drops[2].places[1][1] == MULGORE)
	check("Drops: a node has its name and places", drops[1].name == "Copper Vein" and drops[1].places[1][2] == 0.2)
	local fish = SL.DropSources({ store }, 6291)[1]
	check("Drops: fishing names the map", fish.kind == "fishing" and fish.id == MULGORE and #fish.places == 0)
	check("Drops: never seen", #SL.DropSources({ store }, 1) == 0)

	check("Seal: closes the epoch that holds loot", SL.Seal(store) == 1 and store.epoch == 2)
	check("Seal: an empty epoch is not closed", SL.Seal(store) == nil and store.epoch == 2)
	SL.RecordLoot(store, gather, looted({ [LIGHT_LEATHER] = 1 }))
	SL.RecordLoot(store, gather, looted())
	local total = SL.DropSources({ store }, LIGHT_LEATHER)
	check("Drops: epochs add up", total[2].held == 3 and total[2].opened == 6)
	local shipped = SL.EnsureStore({})
	SL.RecordLoot(shipped, gather, looted({ [LIGHT_LEATHER] = 1 }))
	local withShipped = SL.DropSources({ shipped, store }, LIGHT_LEATHER)
	check("Drops: the store that opened a source most answers alone, never added up", withShipped[2].opened == 6
		and withShipped[2].held == 3 and withShipped[2].name == "Adult Plainstrider")

	SL.RecordLoot(store, gather, looted({ [FINE_THREAD] = 1 }))
	local thread = SL.DropSources({ store }, FINE_THREAD)[1]
	check("Drops: a share spans the epochs in which the item did not drop", thread.held == 1 and thread.opened == 7)
end

-- Amounts, coin and Pick Pocket
do
	local store = SL.EnsureStore(nil, "me")
	local kill, pick = SL.SourceKey("kill", KODO), SL.SourceKey("pickpocket", KODO)
	local kind, id = SL.ParseSourceKey(pick)
	check("Source key: a pickpocket round trip", kind == "pickpocket" and id == KODO)
	SL.RecordLoot(store, kill, looted({ [LIGHT_LEATHER] = 3 }, 25))
	SL.RecordLoot(store, kill, looted({ [LIGHT_LEATHER] = 1 }, 15))
	SL.RecordLoot(store, kill, looted({}, 0.4))
	local tally = SL.Tallies({ store })[kill]
	check("Amounts: loots that held it and how many", tally.items[LIGHT_LEATHER].held == 2 and tally.items[LIGHT_LEATHER].amount == 4)
	check("Amounts: saved as held and amount once they differ", store.tallies[1][kill].items[LIGHT_LEATHER].amount == 4)
	check("Coin: whole copper over all loots", tally.coin == 40 and store.tallies[1][kill].coin == 40 and tally.opened == 3)

	store.tallies[1][kill].items[FINE_THREAD] = 2 -- as saved before amounts were kept
	local old = SL.Tallies({ store })[kill].items[FINE_THREAD]
	check("Amounts: an old count reads as one item per loot", old.held == 2 and old.amount == 2)

	SL.RecordLoot(store, pick, looted({ [PATTERN] = 1 }, 12))
	SL.RecordLoot(store, kill, looted({ [PATTERN] = 1 }))
	local sources = SL.DropSources({ store }, PATTERN)
	check("Pick Pocket: its loot and the corpse's are two sources",
		#sources == 2 and (sources[1].kind == "pickpocket" or sources[2].kind == "pickpocket"))

	SL.Seal(store)
	local shipped = SL.ShipStore(nil, store)
	SL.ShipStore(shipped, SL.EnsureStore({ collectorID = "them", epoch = 2,
		tallies = { [1] = { [kill] = { opened = 1, items = { [LIGHT_LEATHER] = 1, [FINE_THREAD] = 1 } } } } }))
	local shippedTally = SL.Tallies({ shipped })[kill]
	check("Ship: amounts and coin add up", shippedTally.items[LIGHT_LEATHER].held == 3
		and shippedTally.items[LIGHT_LEATHER].amount == 5 and shippedTally.coin == 40 and shippedTally.opened == 5)
	check("Ship: old counts add to old counts as numbers", shipped.tallies[0][kill].items[FINE_THREAD] == 3)
end

-- Recipe items
do
	check("Recipe item: name after the colon", SL.RecipeNameOfItem("Pattern: Dusky Belt", 9) == "Dusky Belt")
	check("Recipe item: French space before the colon", SL.RecipeNameOfItem("Patron : ceinture sombre", 9) == "ceinture sombre")
	check("Recipe item: Chinese full-width colon", SL.RecipeNameOfItem("图样\239\188\154暗色腰带", 9) == "暗色腰带")
	check("Recipe item: nothing after the colon", SL.RecipeNameOfItem("Pattern: ", 9) == nil)
	check("Recipe item: another class is no recipe", SL.RecipeNameOfItem("Potion: Something", 0) == nil)
	check("Recipe item: a name without the form", SL.RecipeNameOfItem("Dusky Belt", 9) == nil)

	local store = SL.EnsureStore(nil, "me")
	check("Recipe source: item never seen", SL.RecipeSource({ store }, { name = "Dusky Belt" }, "Horde") == nil)
	store.recipeItems["Dusky Belt"] = PATTERN
	local key = SL.RememberNpc(store, { npcID = UNA, name = "Una", faction = "Horde", place = { mapID = THUNDER_BLUFF, x = 0.42, y = 0.43 } })
	SL.RecordSold(store, key, { [PATTERN] = { price = 550, limited = true, seenAt = 10 } })
	SL.RecordLoot(store, SL.SourceKey("kill", KODO), looted({ [PATTERN] = 1 }))
	local source = SL.RecipeSource({ store }, { name = "Dusky Belt" }, "Horde")
	check("Recipe source: vendor and drop of the recipe item",
		source.itemID == PATTERN and source.sellers.Una.price == 550 and source.drops[1].kind == "kill")
end

-- Sightings kept by name before the store existed
do
	local store = SL.EnsureStore(nil, "me")
	SL.MoveVendorSellers(store, { [FINE_THREAD] = { Una = { price = 100, mapID = THUNDER_BLUFF, x = 0.42, y = 0.43, seenAt = 5 } } })
	SL.MoveTrainerEntries(store, "taught", {
		["165"] = { ["Dusky Belt"] = { skillRequired = 170, cost = 2250, seenAt = 5, trainers = { Una = { mapID = THUNDER_BLUFF, x = 0.42, y = 0.43 } } } },
	}, "Horde")
	check("Move: vendor known by name", SL.SellersOf({ store }, FINE_THREAD, "Horde").Una.price == 100)
	check("Move: trainer known by name", SL.TaughtOf({ store }, "taught", "165", "Horde")["Dusky Belt"].trainers.Una.mapID == THUNDER_BLUFF)
	check("Move: nothing to move", pcall(SL.MoveVendorSellers, store, nil) and pcall(SL.MoveTrainerEntries, store, "ranks", nil, "Horde"))

	SL.RememberNpc(store, { npcID = UNA, name = "Una", faction = "Horde", place = { mapID = THUNDER_BLUFF, x = 0.421, y = 0.431 } })
	check("Move: meeting the NPC hands its sightings to the id", store.npcs["name:Una"] == nil and store.sold[FINE_THREAD][UNA] ~= nil
		and store.sold[FINE_THREAD]["name:Una"] == nil and store.taught["165"]["Dusky Belt"].npcs[UNA] == true)
	check("Move: the place is not kept twice", #store.npcs[UNA].places == 1)
	check("Move: readers answer as before", SL.SellersOf({ store }, FINE_THREAD, "Horde").Una.price == 100)
end

-- Shipping collected data, and dropping what is then kept twice
do
	local function collect(collectorID)
		local store = SL.EnsureStore(nil, collectorID)
		local una = SL.RememberNpc(store, { npcID = UNA, name = "Una", faction = "Horde", place = { mapID = THUNDER_BLUFF, x = 0.42, y = 0.43 } })
		SL.RecordSold(store, una, { [FINE_THREAD] = { price = 100, seenAt = 10 } })
		SL.RecordTaught(store, "taught", una, { ["165"] = { ["Dusky Belt"] = { skillRequired = 170, cost = 2250, seenAt = 10 } } })
		store.recipeItems["Dusky Belt"] = PATTERN
		SL.RememberNpc(store, { npcID = KODO, name = "Adult Plainstrider", place = { mapID = MULGORE, x = 0.5, y = 0.5 } })
		SL.RecordLoot(store, SL.SourceKey("gather", KODO), looted({ [LIGHT_LEATHER] = 1 }))
		SL.RecordLoot(store, SL.SourceKey("gather", KODO), looted())
		return store
	end
	local function gathered(stores)
		return SL.DropSources(stores, LIGHT_LEATHER)[1]
	end

	local mine = collect("me")
	SL.MoveVendorSellers(mine, { [FINE_THREAD] = { Wik = { price = 120, mapID = MULGORE, x = 0.1, y = 0.1 } } })
	local shipped = SL.ShipStore(nil, mine)
	check("Ship: facts are shipped", SL.SellersOf({ shipped }, FINE_THREAD, "Horde").Una.price == 100
		and SL.TaughtOf({ shipped }, "taught", "165", "Horde")["Dusky Belt"].trainers.Una ~= nil and shipped.recipeItems["Dusky Belt"] == PATTERN)
	check("Ship: an NPC known by name only waits for its id", SL.SellersOf({ shipped }, FINE_THREAD, "Horde").Wik == nil)
	check("Ship: an open epoch is not shipped", gathered({ shipped }) == nil and shipped.collected.me == 0)

	SL.Seal(mine)
	SL.ShipStore(shipped, mine)
	check("Ship: a closed epoch is shipped", gathered({ shipped }).opened == 2 and shipped.collected.me == 1)
	SL.ShipStore(shipped, mine)
	check("Ship: shipping the same store again adds nothing", gathered({ shipped }).opened == 2)

	local before = gathered({ shipped, mine }).opened
	SL.Prune(mine, shipped)
	check("Prune: own counts are inside the shipped ones, read from one store they never count twice", before == 2)
	check("Prune: the collector's shipped epochs are dropped", mine.tallies[1] == nil and gathered({ shipped, mine }).opened == 2)
	check("Prune: shipped facts are dropped", mine.sold[FINE_THREAD][UNA] == nil and mine.taught["165"] == nil
		and mine.recipeItems["Dusky Belt"] == nil and mine.npcs[UNA] == nil)
	check("Prune: what was not shipped stays", mine.sold[FINE_THREAD]["name:Wik"] ~= nil and mine.npcs["name:Wik"] ~= nil)
	check("Prune: readers answer as before", SL.SellersOf({ shipped, mine }, FINE_THREAD, "Horde").Una.price == 100
		and SL.SellersOf({ shipped, mine }, FINE_THREAD, "Horde").Wik.price == 120)
	SL.RecordLoot(mine, SL.SourceKey("gather", KODO), looted({ [LIGHT_LEATHER] = 1 }))
	check("Prune: new loot goes to a fresh epoch, the stronger shipped count answers", mine.epoch == 2
		and gathered({ shipped, mine }).opened == 2)

	local theirs = collect("them")
	SL.RecordSold(theirs, UNA, { [FINE_THREAD] = { price = 110, seenAt = 20 } })
	SL.RememberNpc(theirs, { npcID = UNA, name = "Una", faction = "Alliance", place = { mapID = MULGORE, x = 0.9, y = 0.9 } })
	SL.Prune(theirs, shipped)
	check("Prune: a player the shipped data was not built from keeps all their data", theirs.tallies[1] ~= nil
		and theirs.npcs[KODO] ~= nil and #theirs.npcs[UNA].places == 2 and theirs.sold[FINE_THREAD][UNA].price == 110
		and theirs.taught["165"] ~= nil and theirs.recipeItems["Dusky Belt"] == PATTERN)
	check("Prune: their counts tie the shipped ones and win the tie", gathered({ shipped, theirs }).opened == 2)
	check("Prune: the NPC met by the other faction still sells to it", SL.SellersOf({ shipped, theirs }, FINE_THREAD, "Alliance").Una.price == 110)
	shipped.collected.them = 0
	SL.Prune(theirs, shipped)
	check("Prune: a collector's NPC keeps only what the shipped data lacks",
		theirs.npcs[UNA] ~= nil and #theirs.npcs[UNA].places == 1 and theirs.npcs[UNA].places[1][1] == MULGORE)
	check("Prune: a collector's NPC the shipped data fully covers is dropped", theirs.npcs[KODO] == nil)

	local miner = SL.EnsureStore(nil, "miner")
	SL.RememberObject(miner, 1731, { mapID = MULGORE, x = 0.2, y = 0.2 }, "Copper Vein")
	local withVein = SL.ShipStore(nil, miner)
	check("Ship: a node's name is shipped", withVein.objects[1731].name == "Copper Vein")
	SL.Prune(miner, withVein)
	check("Prune: a node the shipped data names and places is dropped", miner.objects[1731] == nil)
end

-- Datasets are never added together: per entity the strongest store answers, a tie goes to the own data.
do
	local function storeWith(dataset, opened, places, seenAt)
		local store = SL.SetDataset(SL.EnsureStore(nil, dataset), dataset)
		for index = 1, places do
			SL.RememberNpc(store, { npcID = UNA, name = "Una " .. dataset, faction = "Horde",
				place = { mapID = THUNDER_BLUFF, x = index / 10, y = 0.5 } })
		end
		for _ = 1, opened do
			SL.RecordLoot(store, SL.SourceKey("kill", UNA), looted({ [LIGHT_LEATHER] = 1 }))
		end
		SL.RecordSold(store, UNA, { [FINE_THREAD] = { price = seenAt, seenAt = seenAt } })
		SL.RecordTaught(store, "taught", UNA, { ["165"] = { ["Dusky Belt"] = { cost = seenAt, seenAt = seenAt } } })
		SL.RememberObject(store, 1731, { mapID = MULGORE, x = places / 10, y = 0.2 }, "Vein " .. dataset)
		return store
	end
	local function readAll(stores)
		local drop = SL.DropSources(stores, LIGHT_LEATHER)[1]
		return drop.opened, drop.dataset, SL.Npc(stores, UNA).name, SL.SellersOf(stores, FINE_THREAD, "Horde")
	end
	local shipped, community = storeWith("shipped", 5, 1, 10), storeWith("community", 9, 3, 30)
	local opened, dataset, name, sellers = readAll({ shipped, community, storeWith("own", 4, 2, 20) })
	check("Strongest: weaker own data, the community answers", opened == 9 and dataset == "community" and name == "Una community")
	check("Strongest: a vendor's newest sighting", sellers["Una community"].price == 30)
	opened, dataset, name = readAll({ shipped, community, storeWith("own", 12, 4, 40) })
	check("Strongest: stronger own data answers", opened == 12 and dataset == "own" and name == "Una own")
	local tie = storeWith("own", 9, 3, 30)
	opened, dataset, name, sellers = readAll({ shipped, community, tie })
	check("Strongest: a tie goes to the own data", opened == 9 and dataset == "own" and name == "Una own" and sellers["Una own"].price == 30)
	check("Strongest: the same three places in two datasets stay three", #SL.Npc({ community, tie }, UNA).places == 3)
	check("Strongest: a node from one store", SL.DescribeSource({ shipped, community, tie }, "o1731").name == "Vein own"
		and #SL.DescribeSource({ shipped, community }, "o1731").places == 1)
	local offer = SL.TaughtOf({ shipped, community, storeWith("own", 1, 1, 25) }, "taught", "165", "Horde")["Dusky Belt"]
	check("Strongest: a trainer is read from the store that saw it last", offer.cost == 30 and offer.trainers["Una community"] ~= nil)
	check("Strongest: labels stay out of the saved table", tie.dataset == nil and SL.DatasetOf(tie) == "own")
end

do
	-- Saved before quest objects were skipped: a quest object (opened, nothing counted, in two
	-- epochs), a chest that gave coin once, and a vein in a dungeon difficulty.
	local saved = SL.EnsureStore(nil, "me")
	saved.objects = { [1] = { name = "Supply Crate", places = {} }, [2] = { name = "Chest", places = {} }, [3] = { places = {} } }
	saved.tallies = {
		[1] = { o1 = { opened = 2, items = {} }, o2 = { opened = 1, items = {} }, n7 = { opened = 1, items = {} } },
		[2] = { o1 = { opened = 1, items = {} }, o2 = { opened = 1, coin = 40, items = {} }, ["o3@1"] = { opened = 1, items = { [2770] = 1 } } },
	}
	local steps = pe.SavedFormatLogic.STEPS.TradewrightSourcesDB
	steps[2](saved)
	steps[2](saved)
	check("Cleanup: a quest object and its tallies are gone", saved.objects[1] == nil
		and saved.tallies[1].o1 == nil and saved.tallies[2].o1 == nil)
	check("Cleanup: objects that gave coin or items stay, with every tally", saved.objects[2] and saved.objects[3]
		and saved.tallies[1].o2 and saved.tallies[2].o2 and saved.tallies[2]["o3@1"])
	check("Cleanup: creature tallies are untouched", saved.tallies[1].n7 ~= nil)
end

do
	-- Kill loot counted again as gathered: alone, together with real skinning, and no longer separable.
	local saved = { formatVersion = 2, tallies = { [1] = {
		n1 = { opened = 2, coin = 72, items = { [10] = 1 } }, g1 = { opened = 2, coin = 72, items = { [10] = 1 } },
		["n2@1"] = { opened = 1, items = { [770] = 1 } },
		["g2@1"] = { opened = 8, items = { [770] = 1, [4234] = 5, [4304] = { held = 2, amount = 3 } } },
		n3 = { opened = 4, coin = 90, items = {} }, g3 = { opened = 4, coin = 50, items = {} },
		g4 = { opened = 1, items = { [2318] = 1 } },
		n5 = { opened = 1, items = {} }, g5 = { opened = 3, items = { [2318] = 2 } },
	} } }
	local steps = pe.SavedFormatLogic.STEPS.TradewrightSourcesDB
	pe.SavedFormatLogic.Migrate(saved, steps)
	steps[3](saved)
	local bucket = saved.tallies[1]
	check("Gathering: a copy of the kill loot goes, the kill loot stays", bucket.g1 == nil and bucket.n1.opened == 2)
	local skinned = bucket["g2@1"]
	check("Gathering: real skinning is kept without the copy", skinned.opened == 7 and skinned.items[770] == nil
		and skinned.items[4234] == 5 and skinned.items[4304].amount == 3)
	check("Gathering: a tally left with coin goes", bucket.g3 == nil)
	check("Gathering: skinning without kill loot is untouched", bucket.g4.opened == 1)
	check("Gathering: a second run takes out nothing more", bucket.g5.opened == 2)
end

-- Drop chances need enough loots
check("Chance: none under 10 loots, rough under 100", SL.ChanceConfidence(1) == "none" and SL.ChanceConfidence(9) == "none"
	and SL.ChanceConfidence(10) == "rough" and SL.ChanceConfidence(99) == "rough" and SL.ChanceConfidence(100) == "sure")
do
	local store = SL.EnsureStore({ tallies = { [1] = {
		n1 = { opened = 1, items = { [77] = 1 } }, n2 = { opened = 20, items = { [77] = 5 } },
	} } })
	check("Chance: one lucky loot does not come first", SL.DropSources({ store }, 77)[1].id == 2)
end

-- Bosses and dungeon wings
do
	local AMNENNAR, ENCOUNTER, TRASH = 7358, 422, 7341
	local store = SL.EnsureStore({}, "me")
	SL.RememberNpc(store, { npcID = TRASH, name = "Skeletal Summoner" })
	SL.RememberBosses(store, ENCOUNTER, "Amnennar the Coldbringer", { [AMNENNAR] = true })
	check("Boss: the fought NPC gets the encounter, trash does not",
		store.npcs[AMNENNAR].encounter == ENCOUNTER and store.npcs[TRASH].encounter == nil
		and store.encounters[ENCOUNTER] == "Amnennar the Coldbringer")
	SL.RememberWing(store, TRASH, "The Bone Pile")
	SL.RememberWing(store, TRASH, "")
	SL.RememberWing(store, 1, "Nowhere")
	check("Wing: kept on a known NPC, an empty one changes nothing",
		store.npcs[TRASH].wing == "The Bone Pile" and store.npcs[1] == nil)

	local shipped = SL.ShipStore(nil, store)
	check("Ship: boss, wing and encounter name are shipped", shipped.npcs[AMNENNAR].encounter == ENCOUNTER
		and shipped.npcs[TRASH].wing == "The Bone Pile" and shipped.encounters[ENCOUNTER] == "Amnennar the Coldbringer")
	SL.Prune(store, shipped)
	check("Prune: shipped boss and wing facts are dropped", store.npcs[AMNENNAR] == nil and store.npcs[TRASH] == nil
		and store.encounters[ENCOUNTER] == nil)

	local older = SL.EnsureStore({ collectorID = "me", npcs = { [TRASH] = { places = {}, wing = "The Bone Pile" } } })
	shipped = SL.ShipStore(nil, older)
	local newer = SL.EnsureStore({ npcs = { [TRASH] = { places = {}, wing = "Another Hall" } } })
	SL.Prune(newer, shipped)
	check("Prune: a wing the shipped data lacks is kept", newer.npcs[TRASH] ~= nil)
end

do
	local picked = SL.PickpocketedNpcs({ p1234 = {}, ["p77@2"] = {}, n55 = {}, g66 = {} })
	check("PickpocketedNpcs: only pockets, any difficulty", picked[1234] and picked[77] and not picked[55] and not picked[66])
end

-- Vendors looked up on the web
do
	local web = SL.EnsureStore({
		npcs = { ["name:Wulan"] = { name = "Wulan", faction = "Horde", places = { { 1443, 0.261, 0.697 } } } },
		sold = { [17062] = { ["name:Wulan"] = { price = 2200 } } },
		recipeItemBySpell = { [20916] = 17062 }, recipeSkill = { [17062] = 175 },
	})
	local own = SL.EnsureStore({})
	local recipe = { name = "Whatever the client calls it", spellID = 20916 }
	local found = SL.RecipeSource({ web, own }, recipe, "Horde")
	check("Web vendor: recipe found by its spell, with the skill it asks for",
		found and found.itemID == 17062 and found.skillRequired == 175 and found.sellers.Wulan.price == 2200)
	check("Web vendor: not for the other faction", next(SL.RecipeSource({ web, own }, recipe, "Alliance").sellers) == nil)
	own.npcs[12033] = { name = "Wulan", places = { { 1443, 0.26, 0.7 } } }
	own.sold[17062] = { [12033] = { price = 1980, seenAt = 5 } }
	check("Web vendor: the player's own sighting wins", SL.RecipeSource({ web, own }, recipe, "Horde").sellers.Wulan.price == 1980)
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All source logic checks passed")
