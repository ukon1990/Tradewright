-- Run with: lua5.1 tests/test_route_logic.lua (from Tradewright root)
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
for _, file in ipairs({ "Tradewright_SourceLogic.lua", "Tradewright_RouteLogic.lua", "Tradewright_RouteBrowseLogic.lua" }) do
	local chunk, err = loadfile(root .. "/src/util/" .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
local SL, RL = pe.SourceLogic, pe.RouteLogic

local WINTERSPRING, UNGORO = 1452, 1449
local STALKER, MAULER, RAVASAUR, VEIN = 7431, 7445, 6505, 324
local LEATHER, FANG, ORE, LINEN = 8170, 4582, 10620, 2589
local VALUE = { [LEATHER] = 200, [FANG] = 30, [ORE] = 1000, [LINEN] = 10 }
local SUBCLASS = { [LEATHER] = 6, [ORE] = 7 }

local function valueOf(itemID)
	return VALUE[itemID] or 0
end

local function subclassOf(itemID)
	return SUBCLASS[itemID]
end

-- `count` loots of one source, each holding `items` and `coin`.
local function loot(store, sourceKey, count, items, coin)
	for _ = 1, count do
		SL.RecordLoot(store, sourceKey, { items = items or {}, coin = coin })
	end
end

local skinner = { professions = { skinning = true }, picksPockets = false }
local minerSkinner = { professions = { skinning = true, mining = true }, picksPockets = false }

-- Worth per loot
do
	local store = SL.EnsureStore(nil, "me")
	loot(store, "n" .. STALKER, 3, { [FANG] = 2 }, 30)
	loot(store, "n" .. STALKER, 1, {}, 10)
	local worth = RL.SourceWorth(SL.Tallies({ store })["n" .. STALKER], valueOf)
	check("Worth: coin per loot is the coin over every loot", worth.coinPerLoot == 25)
	check("Worth: an item's part is its amount per loot times its value", worth.items[1].itemID == FANG
		and worth.items[1].amountPerLoot == 1.5 and worth.items[1].value == 45 and worth.items[1].share == 0.75)
	check("Worth: the parts add up", worth.perLoot == 70)
end

-- Which loot counts for the character
do
	check("Counts: kill loot always", RL.SourceCounts("kill", nil, skinner))
	check("Counts: skinning for a skinner", RL.SourceCounts("gather", "skinning", skinner))
	check("Counts: no skinning without the profession", not RL.SourceCounts("gather", "skinning", { professions = {} }))
	check("Counts: a vein only for a miner", RL.SourceCounts("object", "mining", minerSkinner) and not RL.SourceCounts("object", "mining", skinner))
	check("Counts: a chest for everyone", RL.SourceCounts("object", nil, { professions = {} }))
	check("Counts: a pocket only for a pickpocket", RL.SourceCounts("pickpocket", nil, { professions = {}, picksPockets = true })
		and not RL.SourceCounts("pickpocket", nil, skinner))
	check("Counts: fishing never makes a route", not RL.SourceCounts("fishing", nil, skinner))

	local store = SL.EnsureStore(nil, "me")
	loot(store, "o" .. VEIN, 2, { [ORE] = 1 })
	loot(store, "o" .. VEIN, 1, { [LEATHER] = 1 })
	check("Gathering: a node is what most of its loots held", RL.GatheringProfession(SL.Tallies({ store })["o" .. VEIN], subclassOf) == "mining")
end

-- Routes for an item
local function routeStore()
	local store = SL.EnsureStore(nil, "me")
	SL.RememberNpc(store, { npcID = STALKER, name = "Frostsaber Stalker", place = { mapID = WINTERSPRING, x = 0.6, y = 0.4 } })
	SL.RememberNpc(store, { npcID = STALKER, place = { mapID = WINTERSPRING, x = 0.65, y = 0.45 } })
	SL.RememberNpc(store, { npcID = MAULER, name = "Shardtooth Mauler", place = { mapID = WINTERSPRING, x = 0.3, y = 0.3 } })
	SL.RememberNpc(store, { npcID = RAVASAUR, name = "Ravasaur Runner", place = { mapID = UNGORO, x = 0.5, y = 0.5 } })
	SL.RememberObject(store, VEIN, { mapID = UNGORO, x = 0.2, y = 0.2 }, "Small Thorium Vein")
	loot(store, "n" .. STALKER, 30, { [FANG] = 1 }, 20)
	loot(store, "g" .. STALKER, 30, { [LEATHER] = 2 })
	loot(store, "n" .. MAULER, 10, { [LINEN] = 1 })
	loot(store, "g" .. MAULER, 10, { [LEATHER] = 1 })
	loot(store, "n" .. RAVASAUR, 5, {})
	loot(store, "g" .. RAVASAUR, 5, { [LEATHER] = 1 })
	loot(store, "o" .. VEIN, 25, { [ORE] = 1 })
	return store
end

local function routesFor(store, itemID, character, onTheWay)
	return RL.ItemRoutes({
		itemID = itemID, tallies = SL.Tallies({ store }), character = character, onTheWay = onTheWay,
		valueOf = valueOf, subclassOf = subclassOf,
		describe = function(target)
			return SL.DescribeSource({ store }, (target.type == "npc" and "n" or "o") .. target.id)
		end,
	})
end

do
	local store = routeStore()
	local routes = routesFor(store, LEATHER, skinner)
	check("Routes: one per zone the item was looted in", #routes == 2 and routes[1].mapID == WINTERSPRING and routes[2].mapID == UNGORO)
	local winterspring = routes[1]
	check("Routes: the zone's mobs that gave it, the best first", #winterspring.entries == 2
		and winterspring.entries[1].name == "Frostsaber Stalker" and #winterspring.entries[1].places == 2)
	check("Routes: a mob's worth adds its kill loot and its skinning", winterspring.entries[1].target.perLoot == 20 + 30 + 400)
	check("Routes: leather per mob, weighted by loots seen", math.abs(winterspring.wantedPerLoot - (2 * 30 + 1 * 10) / 40) < 1e-9)
	check("Routes: loots and spots", winterspring.loots == 40 and winterspring.spots == 3)
	check("Routes: rated Good with enough loots, Few loots under the limit", winterspring.rating == "good" and routes[2].rating == "few")

	local unskilled = routesFor(store, LEATHER, { professions = {} })
	check("Routes: skinning loot counts only for a skinner", #unskilled == 0)

	local ore = routesFor(store, ORE, minerSkinner, true)
	check("Routes: a vein for a miner", #ore == 1 and ore[1].entries[1].name == "Small Thorium Vein")
	check("Routes: Mobs on the way adds the zone's mobs to a node route",
		#ore[1].onTheWay == 1 and ore[1].onTheWay[1].name == "Ravasaur Runner" and ore[1].spots == 2)
	check("Routes: without it, only the nodes", #routesFor(store, ORE, minerSkinner, false)[1].onTheWay == 0)
	check("Routes: no vein for a skinner who does not mine", #routesFor(store, ORE, skinner) == 0)
end

-- Browsing every mob, node and item
local function browseInput(store, character, mapID)
	return {
		tallies = SL.Tallies({ store }), character = character, mapID = mapID, valueOf = valueOf, subclassOf = subclassOf,
		describe = function(target)
			return SL.DescribeSource({ store }, (target.type == "npc" and "n" or "o") .. target.id)
		end,
	}
end

do
	local store = routeStore()
	SL.RememberObject(store, 9001, { mapID = UNGORO, x = 0.4, y = 0.4 }, "Battered Chest")
	loot(store, "o9001", 2, { [LINEN] = 3 }, 500)
	local targets = RL.BrowseTargets(browseInput(store, minerSkinner))
	local sorted = true
	for index = 2, #targets do
		sorted = sorted and targets[index - 1].perLoot >= targets[index].perLoot
	end
	check("Browse targets: every mob and node that counts, best worth first", #targets == 5 and sorted)
	local byName = {}
	for _, entry in ipairs(targets) do
		byName[entry.name] = entry
	end
	check("Browse targets: mob, node or chest", byName["Frostsaber Stalker"].kind == "mob"
		and byName["Small Thorium Vein"].kind == "node" and byName["Battered Chest"].kind == "chest")
	check("Browse targets: few loots seen is rated Few loots, however much it gives",
		byName["Battered Chest"].rating == "few" and byName["Battered Chest"].perLoot > byName["Frostsaber Stalker"].perLoot)
	local drops, coin = RL.TargetDrops(byName["Frostsaber Stalker"].target)
	check("Browse targets: drops over kill loot and skinning, worth most first", drops[1].itemID == LEATHER and drops[2].itemID == FANG and coin == 20)

	local inUngoro = RL.BrowseTargets(browseInput(store, minerSkinner, UNGORO))
	check("Browse targets: one zone keeps only what was looted there", #inUngoro == 3 and inUngoro[1].places[1][1] == UNGORO)
	local seenInput = browseInput(store, minerSkinner, -1)
	seenInput.seenNpcs = { [byName["Frostsaber Stalker"].target.id] = false }
	local seenHere = RL.BrowseTargets(seenInput)
	check("Browse targets: a mob looted elsewhere and seen here keeps its loot", #seenHere == 1 and seenHere[1].mapID == -1 and seenHere[1].loots > 0)
	check("Looted npcs: mobs only, wherever looted", RL.LootedNpcs(seenInput.tallies)[byName["Frostsaber Stalker"].target.id]
		and not RL.LootedNpcs(seenInput.tallies)[9001])
	check("Browse targets: what does not count for the character is left out", #RL.BrowseTargets(browseInput(store, skinner, UNGORO)) == 2)

	local items = RL.BrowseItems(browseInput(store, minerSkinner))
	local byID = {}
	for _, item in ipairs(items) do
		byID[item.itemID] = item
	end
	check("Browse items: each item under its best mob or node", byID[LEATHER].best.name == "Frostsaber Stalker"
		and #byID[LEATHER].entries == 3 and byID[LEATHER].perLoot == byID[LEATHER].best.perLoot)
	check("Browse items: how the best one gives it", byID[LEATHER].way == "skinning" and byID[FANG].way == "kill"
		and byID[ORE].way == "mining")
	local joined = RL.TargetDrops({ parts = {
		{ worth = { coinPerLoot = 1, items = { { itemID = 7, amountPerLoot = 1, share = 0.2, loots = 30, value = 5 } } } },
		{ worth = { coinPerLoot = 2, items = { { itemID = 7, amountPerLoot = 2, share = 0.5, loots = 12, value = 10 } } } },
	} })
	check("Drops: an item from kill and pocket is one drop", #joined == 1 and joined[1].amountPerLoot == 3
		and joined[1].value == 15 and joined[1].share == 0.5 and joined[1].loots == 12)
	check("Browse items: amount and share at the best one", byID[LEATHER].wantedPerLoot == 2 and byID[LEATHER].share == 1)
	check("Browse items: best worth a loot first", items[1].perLoot >= items[#items].perLoot)
end

-- Rating
do
	local routes = { { loots = 100, perLoot = 100 }, { loots = 50, perLoot = 80 }, { loots = 40, perLoot = 50 }, { loots = 5, perLoot = 900 } }
	RL.RateRoutes(routes)
	check("Rating: Good near the best, Ok below, Few loots never Good",
		routes[1].rating == "good" and routes[2].rating == "good" and routes[3].rating == "ok" and routes[4].rating == "few")
end

-- Matching the typed item name
do
	local names = { [2589] = "Linen Cloth", [4234] = "Light Leather", [2318] = "Light Leather Strip", [99] = false }
	check("Name match: exact, ignoring case", RL.BestNameMatch(names, "light leather") == 4234)
	check("Name match: part of a name, the shortest that holds it", RL.BestNameMatch(names, "leath") == 4234
		and RL.BestNameMatch(names, "strip") == 2318)
	check("Name match: none, or nothing typed", RL.BestNameMatch(names, "ore") == nil and RL.BestNameMatch(names, "") == nil)
end

-- Spots
do
	local spots = { { x = 0.9, y = 0.9, n = "far" }, { x = 0.1, y = 0.1, n = "near" }, { x = 0.5, y = 0.5, n = "middle" } }
	local ordered = RL.OrderSpots(spots, { x = 0, y = 0 })
	check("Spots: nearest first, then the nearest one left", ordered[1].n == "near" and ordered[2].n == "middle" and ordered[3].n == "far")
	check("Spots: the list given stays as it was", spots[1].n == "far" and #spots == 3)
	check("Spots: without a start, from the first", RL.OrderSpots(spots)[1].n == "far")
	check("Spots: reached when close on the same map", RL.IsSpotReached({ mapID = 1, x = 0.5, y = 0.5 }, { mapID = 1, x = 0.505, y = 0.5 })
		and not RL.IsSpotReached({ mapID = 1, x = 0.5, y = 0.5 }, { mapID = 2, x = 0.5, y = 0.5 })
		and not RL.IsSpotReached({ mapID = 1, x = 0.5, y = 0.5 }, { mapID = 1, x = 0.6, y = 0.5 }))

	local run = {}
	RL.AddRunSpot(run, { mapID = 1, x = 0.501, y = 0.501 }, "n1")
	RL.AddRunSpot(run, { mapID = 1, x = 0.505, y = 0.505 }, "o2")
	check("Run spots: loots near a kept spot join it", #run == 1 and run[1].sources.n1 and run[1].sources.o2)
	check("Run spots: kept at the middle of the grid cell", run[1][2] == 0.51 and run[1][3] == 0.51)
	check("Run spots: no place, no spot (an instance)", not RL.AddRunSpot(run, {}, "n1") and #run == 1)
	for index = 1, 500 do
		RL.AddRunSpot(run, { mapID = 1, x = (index % 50) / 50, y = math.floor(index / 50) / 50 }, "n1")
	end
	check("Run spots: capped however long the run", #run == RL.SPOTS_PER_RUN)

	local farm = RL.FarmRoute({ { spots = run, sources = { n1 = 3 } }, { spots = { { 1, 0.5, 0.5, sources = { o9 = true } } }, sources = { n1 = 2, o9 = 1 } } })
	check("Farm route: runs together, still capped", #farm.spots == RL.SPOTS_PER_RUN and farm.sources.n1 == 5 and farm.spots[1].sources.o9)
end

-- A saved farm on a route
do
	local store = routeStore()
	local route = routesFor(store, LEATHER, skinner)[1]
	local farmHere = { name = "Winterspring leather", activeSeconds = 3600,
		route = RL.FarmRoute({ { spots = { { WINTERSPRING, 0.6, 0.4, sources = { ["g" .. STALKER] = true } } }, sources = { ["g" .. STALKER] = 20 } } }) }
	local farmElsewhere = { name = "Un'Goro", activeSeconds = 9000,
		route = RL.FarmRoute({ { spots = { { UNGORO, 0.6, 0.4, sources = { ["g" .. STALKER] = true } } }, sources = { ["g" .. STALKER] = 20 } } }) }
	local otherMobs = { name = "Mauler only", activeSeconds = 9000,
		route = RL.FarmRoute({ { spots = { { WINTERSPRING, 0.3, 0.3, sources = { ["n" .. MAULER] = true } } }, sources = { ["n" .. MAULER] = 9 } } }) }
	check("Farm match: the farm that looted most of the route's mobs in its zone", RL.MatchFarm(route, { farmHere, farmElsewhere, otherMobs }) == farmHere)
	check("Farm match: another zone or other mobs lend no rate", RL.MatchFarm(route, { farmElsewhere, otherMobs }) == nil)
	check("Farm match: coverage is the share of loots", RL.FarmCoverage(route, otherMobs.route) == 10 / 40)
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All route logic checks passed")
