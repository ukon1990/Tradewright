-- Run with: lua5.1 tests/test_server_data.lua (from Tradewright root); npm test runs it too.
-- The pack reads the optional Tradewright_Data addon (data the desktop app writes from the website):
-- server prices as the usual-price baseline and as the price where the player has no own one, the
-- community sightings between the shipped and the player's own, and a restore of the player's saved
-- data merged once at login. Without that addon everything must work as before.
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

local function load(pe, path)
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

-- A fresh Tradewright_Data with `calls` made by its data files.
local function loadDataAddon(calls)
	_G.TradewrightData, _G.TradewrightDataDB = nil, nil
	local chunk = assert(loadfile(root .. "/../Tradewright_Data/Tradewright_Data.lua"))
	chunk("Tradewright_Data", {})
	for _, call in ipairs(calls) do
		TradewrightData.Load(unpack(call))
	end
end

local REALM, HOUSE_KEY = "3:1084", "3:ah111"
local function newPe(isForever)
	local pe = { IS_FOREVER = isForever, L = setmetatable({}, { __index = function(_, text) return text end }) }
	pe.messages = {}
	function pe:PrintMessage(text) self.messages[#self.messages + 1] = text end
	function pe:GetCharacterKey() return self.characterKey or "Ann-Realm" end
	function pe:GetAuctionMarketKey() return HOUSE_KEY end
	function pe:BuildAuctionStorageKey(itemID, scope)
		if scope == "commodity" then
			return "3:" .. itemID
		end
		return (self.IS_FOREVER and HOUSE_KEY or REALM) .. ":" .. itemID
	end
	for _, file in ipairs({ "Tradewright_ServerDataLogic.lua", "Tradewright_PersonalRestoreLogic.lua" }) do
		load(pe, "/src/util/" .. file)
	end
	load(pe, "/src/modules/Tradewright_ServerData.lua")
	return pe
end

-- Which server market a listing key belongs to.
do
	local SDL = newPe(false).ServerDataLogic
	local function market(storageKey, foreverMarketKey)
		local marketKey, itemKey = SDL.MarketOfListing(storageKey, foreverMarketKey)
		return tostring(marketKey) .. "|" .. tostring(itemKey)
	end
	check("Listing: retail realm item", market("3:1084:2589") == "3:1084|2589")
	check("Listing: item with level and suffix", market("3:1084:190396:415:0:0") == "3:1084|190396:415:0:0")
	check("Listing: retail commodity", market("3:2589") == "3|2589")
	check("Listing: Forever house item", market("3:ah111:2589", HOUSE_KEY) == "3:ah111|2589")
	check("Listing: Forever commodity belongs to the house", market("3:2770", HOUSE_KEY) == "3:ah111:c|2770")
	check("Listing: not a listing key", market("3:1084:table: 0x1") == "nil|nil" and market(nil) == "nil|nil")
	check("Game version", SDL.GameVersion(true) == "forever" and SDL.GameVersion(false) == "retail")
end

-- Without the data addon every read is nil and nothing is restored.
do
	_G.TradewrightData = nil
	local pe = newPe(false)
	check("Absent: no market row", pe:GetServerMarketRow("3:1084:2589") == nil)
	check("Absent: no server price", pe:GetServerItemPrice(2589) == nil)
	check("Absent: no community sightings", pe:GetCommunitySightings() == nil)
	check("Absent: restore does nothing", pcall(pe.ApplyPersonalRestore, pe) and #pe.messages == 0)
end

-- With it: the current market's row, realm listings before commodities.
do
	loadDataAddon({
		{ "market", REALM, 100, "2589,1200,5,1500,100,200;3000,,,800,," },
		{ "market", "3", 100, "2589,900,5,1000,,;4000,50,5,60,," },
		{ "market", HOUSE_KEY, 100, "2589,700,1,750,," },
		{ "market", HOUSE_KEY .. ":c", 100, "2770,33,1,,," },
	})
	local retail = newPe(false)
	check("Retail: realm row", (retail:GetServerMarketRow("3:1084:2589") or {}).minBuyout == 1200)
	check("Retail: commodity row", (retail:GetServerMarketRow("3:4000") or {}).minBuyout == 50)
	check("Retail price: realm listing first", retail:GetServerItemPrice(2589) == 1200)
	check("Retail price: usual price without a buyout", retail:GetServerItemPrice(3000) == 800)
	check("Retail price: commodity when the realm has none", retail:GetServerItemPrice(4000) == 50)
	check("Retail price: unknown item", retail:GetServerItemPrice(9) == nil)
	local forever = newPe(true)
	check("Forever price: the current house", forever:GetServerItemPrice(2589) == 700)
	check("Forever price: the house's commodities", forever:GetServerItemPrice(2770) == 33)
end

-- Market estimate (Tradewright_Integrations.lua): the fresher of the own scan and the server's
-- price, whole (price and quantity from the same side); a tie goes to the own scan.
do
	loadDataAddon({ { "market", REALM, 100, "2589,1200,5,1500,,;2590,10,1,,," } })
	local pe = newPe(false)
	load(pe, "/../Tradewright_Professions/src/modules/Tradewright_Integrations.lua")
	local ownPrices, seenAt = { [2589] = 500 }, 1
	function pe:GetItemEconomySummary(itemID)
		return { lastPrice = ownPrices[itemID], lastSeenAt = seenAt, snapshot = { sampleSize = 77 } }
	end
	local price, source, at, quantity = pe:GetMarketEstimateCopper(2589)
	check("Estimate: a fresher server price wins whole", price == 1200 and source == "server" and at == 100 and quantity == 5)
	seenAt = 100
	price, source, at, quantity = pe:GetMarketEstimateCopper(2589)
	check("Estimate: a tie goes to the own scan, whole", price == 500 and source == "cache:snapshot" and at == 100 and quantity == 77, source)
	seenAt = 101
	price, source = pe:GetMarketEstimateCopper(2589)
	check("Estimate: a fresher own scan wins", price == 500 and source == "cache:snapshot", source)
	price, source = pe:GetMarketEstimateCopper(2590)
	check("Estimate: server price where there is no own one", price == 10 and source == "server")
	_G.TradewrightData = nil
	check("Estimate: nothing without either", pe:GetMarketEstimateCopper(2590) == nil)
end

-- Deals compare with the own usual price, else the server's, else the 7-day average.
do
	_G.C_Timer = { After = function(_, callback) callback() end }
	_G.geterrorhandler = function() return print end
	local function insightsWith(serverRow, ownUsual)
		local pe = { ForeverLogic = {}, DebugLog = function() end, GiveWay = function() end }
		load(pe, "/src/util/Tradewright_ForeverLogic.lua")
		load(pe, "/src/util/Tradewright_ServerDataLogic.lua")
		load(pe, "/src/util/Tradewright_AuctionLogic.lua")
		load(pe, "/src/util/Tradewright_MarketLogic.lua")
		load(pe, "/src/util/Tradewright_CoreHelpers.lua")
		local state = {}
		local auction = { snapshot = { commodities = {}, items = { ["3:1084:2589"] = { p = 500, q = 3, n = 1, t = 990 } } }, history = {} }
		pe.GetState = function() return state end
		pe.GetSetting = function(_, _, default) return default end
		pe.GetAuctionCut = function() return 0.05 end
		pe.InitAuctionDB = function() return auction end
		pe.GetMarketListings = function() return auction.snapshot.commodities, auction.snapshot.items end
		pe.Now = function() return 1000 end
		pe.GetUsualPrice = function() return ownUsual end
		pe.GetEarlyUsualPrice = function() return ownUsual end
		pe.GetSellsPerDay = function() return nil end
		pe.GetPriceSteps = function() return nil end
		pe.GetUsualPriceWithServer = function(self, key)
			local row = self.GetServerMarketRow and self:GetServerMarketRow(key)
			return self.ServerDataLogic.PickUsualPrice(ownUsual, row and row.usualPrice)
		end
		pe.GetServerMarketRow = serverRow and function() return serverRow end or nil
		load(pe, "/../Tradewright_AuctionData/src/modules/Tradewright_MarketInsights.lua")
		pe:GetMarketInsights()
		return state.marketInsights.byItemID[2589]
	end
	local row = insightsWith({ usualPrice = 1000 })
	check("Baseline: server usual price", row.ref == 1000 and row.refFromServer and row.refSource == "server usual price")
	check("Baseline: a server baseline needs no own history", row.isDeal == true and row.discount == 0.5)
	row = insightsWith({ usualPrice = 1000 }, { usual = 800, low = 700, high = 900, days = 7 })
	check("Baseline: own usual price of 7 days wins", row.ref == 800 and not row.refFromServer)
	row = insightsWith({ usualPrice = 1000 }, { usual = 800, low = 700, high = 900, days = 6 })
	check("Baseline: the server's beats an own usual price of fewer days", row.ref == 1000 and row.refFromServer)
	row = insightsWith(nil, { usual = 800, low = 700, high = 900, days = 5 })
	check("Baseline: an own usual price of fewer days without a server one", row.ref == 800 and not row.refFromServer)
	row = insightsWith(nil)
	check("Baseline: without the data addon, no history, no deal", row.ref == nil and not row.isDeal)
end

-- The community sightings sit between the shipped ones and the player's own (Tradewright_Sources.lua).
do
	local ITEM, SHIPPED_NPC, COMMUNITY_NPC = 2320, 1, 2
	local function sourcesWith(community, ownPrice)
		_G.time = function() return 1000 end
		_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
		local pe = { L = setmetatable({}, { __index = function(_, text) return text end }), IS_RETAIL = true }
		pe.SALVAGE_DATA = { retail = {} }
		pe.SOURCE_DATA = {
			npcs = { [SHIPPED_NPC] = { name = "Shipped Vendor", places = { { 1, 0.1, 0.1 } } } },
			sold = { [ITEM] = { [SHIPPED_NPC] = { price = 100 } } },
			collected = {},
		}
		pe.GetCommunitySightings = function() return community end
		_G.TradewrightSourcesDB = ownPrice and { sold = { [ITEM] = { [SHIPPED_NPC] = { price = ownPrice } } } } or nil
		for _, file in ipairs({
			"/src/util/Tradewright_SourceLogic.lua", "/src/util/Tradewright_SalvageLogic.lua",
			"/src/util/Tradewright_NpcInfoLogic.lua", "/src/util/Tradewright_DensityLogic.lua",
			"/src/util/Tradewright_SourceShipping.lua", "/src/modules/Tradewright_Sources.lua",
		}) do
			load(pe, file)
		end
		return pe
	end
	local function sellersWith(community, ownPrice)
		return sourcesWith(community, ownPrice):GetSellers(ITEM)
	end
	local community = {
		npcs = { [COMMUNITY_NPC] = { name = "Community Vendor", places = { { 1, 0.2, 0.2 } } } },
		sold = { [ITEM] = { [SHIPPED_NPC] = { price = 200 }, [COMMUNITY_NPC] = { price = 250 } } },
		collected = {},
	}
	local sellers = sellersWith(nil)
	check("Community: absent, shipped only", sellers["Shipped Vendor"].price == 100 and sellers["Community Vendor"] == nil)
	sellers = sellersWith(community)
	check("Community: read after the shipped data", sellers["Shipped Vendor"].price == 200)
	check("Community: adds its own sellers", sellers["Community Vendor"] and sellers["Community Vendor"].price == 250)
	sellers = sellersWith(community, 300)
	check("Community: the player's own sighting wins", sellers["Shipped Vendor"].price == 300)

	-- The community file as the backend writes it: tables filled in chunks, loot under epoch 0.
	local communityFile = table.concat({
		"do local d = { npcs = {}, objects = {}, sold = {}, taught = {}, ranks = {}, recipeItems = {},",
		" tallies = { [0] = {} }, yields = { [0] = {} }, collected = {} }",
		";(function(t) t[2] = { name = \"Community Vendor\", faction = \"both\", places = { { 1412, 0.45, 0.5 } } }",
		" t[3] = { name = \"Plainstrider\", places = { { 1412, 0.4, 0.4 } } } end)(d.npcs)",
		";(function(t) t[2320] = { [2] = { price = 10 } } end)(d.sold)",
		";(function(t) t[\"n3\"] = { opened = 10, coin = 50, items = { [5469] = 4 } } end)(d.tallies[0])",
		";(function(t) t[\"p:2770\"] = { casts = 5, inputs = 25, items = { [774] = 2 } } end)(d.yields[0])",
		" TradewrightData.Load(\"community\", \"retail\", 1777634100, d) end",
	})
	loadDataAddon({})
	local chunk, err = loadstring(communityFile)
	check("Community file: compiles", chunk ~= nil, err)
	check("Community file: loads", chunk and pcall(chunk))
	local pe = sourcesWith(TradewrightData.GetCommunity("retail"))
	sellers = pe:GetSellers(ITEM)
	check("Community file: a seller of both factions", sellers["Community Vendor"] and sellers["Community Vendor"].price == 10
		and sellers["Community Vendor"].mapID == 1412)
	local drops = pe:GetDropSources(5469)
	check("Community file: loot counts of epoch 0", drops[1] and drops[1].name == "Plainstrider" and drops[1].share == 0.4)
	check("Community file: dungeons and runs absent, no error", pcall(pe.GetDungeon, pe, 1) and pcall(pe.GetSeenPlaces, pe, 3))

	-- The community holds the player's uploaded loot too: per source one dataset answers, never added up.
	local SL = pe.SourceLogic
	local function store(opened, dataset)
		return SL.SetDataset(SL.EnsureStore({ tallies = { [0] = { n3 = { opened = opened, items = { [5469] = opened } } } } }), dataset)
	end
	local merged = SL.Tallies({ store(10, "community"), store(5, "own") })
	check("Community tallies: stronger than the own data, the community answers alone", merged.n3.opened == 10
		and merged.n3.items[5469].held == 10 and merged.n3.dataset == "community")
	merged = SL.Tallies({ store(10, "community"), store(10, "own") })
	check("Community tallies: a tie goes to the own data", merged.n3.opened == 10 and merged.n3.dataset == "own")
	local dungeonOwn = SL.EnsureStore({ tallies = { [1] = { ["n3@1"] = { opened = 2, coin = 72, items = { [287013] = 1 } } } } })
	local dungeonCommunity = SL.EnsureStore({ tallies = { [0] = { n3 = { opened = 2, coin = 72, items = { [287013] = 1 } } } } })
	merged = SL.Tallies({ dungeonCommunity, dungeonOwn })
	check("Community tallies: a dungeon mob both know is one source", merged.n3.opened == 2 and merged["n3@1"] == nil)
	check("Community tallies: a source only the community knows", SL.Tallies({ SL.EnsureStore({}), store(7) }).n3.opened == 7)

	-- The same for prospect and mill outcomes, per input.
	local SV = pe.SalvageLogic
	local function yields(casts)
		return { yields = { [0] = { ["p:2770"] = { casts = casts, inputs = casts * 5, items = { [774] = casts } } } } }
	end
	local function castsOf(own, communityCasts)
		local sources = SV.SourcesOf({ yields(communityCasts or 0), yields(own) }, 774)
		return sources[1] and sources[1].casts
	end
	check("Community yields: the stronger dataset answers alone", castsOf(5, 10) == 10 and castsOf(12, 10) == 12)
	check("Community yields: an input only the community knows", castsOf(0, 7) == 7)
	check("Community yields: without the community", castsOf(5) == 5)
end

-- The restore adds only what the saved files lack, once.
local function savedFiles()
	return {
		professions = { characters = { ["Ann-Realm"] = { meta = { level = 70 } } } },
		inventory = {
			holdings = { ["Ann-Realm"] = { bags = { [2589] = 1 } } },
			salvageLog = { { t = 10, id = 2770, who = "Ann-Realm", n = 5, r = { [774] = 1 } } },
			ledger = {
				events = {
					{ characterKey = "Ann-Realm", ts = 20, kind = "sale", itemID = 2589, quantity = 2 },
					{ characterKey = "Ann-Realm", ts = 1764851234.5671234, kind = "mail", itemID = 2589, quantity = 3 },
				},
				income = { ["Ann-Realm"] = { [19000] = { auction = { gain = 5 } } } },
			},
		},
	}
end

local RESTORE = {
	characters = {
		["Ann-Realm"] = { meta = { level = 1 } },
		["Bob-Realm"] = { meta = { level = 60 }, professions = { ["164"] = {}, [171] = { recipes = { [2001] = { name = "x" } } } } },
	},
	holdings = {
		["Ann-Realm"] = { bags = { ["2589"] = 99 } },
		["Bob-Realm"] = { name = "Bob", bags = { ["2589"] = 4 }, bank = { ["2770"] = 20 } },
	},
	warbandBank = { name = "Warband bank", bank = { ["774"] = 3 } },
	ledger = {
		events = {
			{ characterKey = "Ann-Realm", ts = 20, kind = "sale", itemID = 2589, quantity = 2 },
			{ characterKey = "Ann-Realm", ts = 1764851234.567, kind = "mail", itemID = 2589, quantity = 3 },
			{ characterKey = "Ann-Realm", ts = 5, kind = "buy", itemID = 2589, quantity = 1 },
			{ characterKey = "Bob-Realm", ts = 30, kind = "sale", itemID = 2770, quantity = 1 },
		},
		income = {
			["Ann-Realm"] = { ["19000"] = { auction = { gain = 999 } }, ["19001"] = { auction = { gain = 7 } } },
			["Bob-Realm"] = { ["19002"] = { vendor = { gain = 1 } } },
		},
	},
	salvageLog = {
		{ t = 10, id = 2770, who = "Ann-Realm", n = 5, r = { ["774"] = 9 } },
		{ t = 15, id = 2771, who = "Bob-Realm", n = 5, r = { ["818"] = 2 }, p = { ["818"] = 40 } },
	},
}

do
	loadDataAddon({ { "personal", "retail", 1700000000, RESTORE } })
	local pe = newPe(false)
	local files = savedFiles()
	pe.professionsDb, pe.inventoryDb = files.professions, files.inventory
	function pe:InitLedger() return self.inventoryDb.ledger end
	pe:ApplyPersonalRestore()
	local characters, inventory = files.professions.characters, files.inventory
	local bobProfessions = characters["Bob-Realm"] and characters["Bob-Realm"].professions
	check("Restore: a missing character is added", bobProfessions and bobProfessions["164"])
	check("Restore: number profession and recipe keys become text", bobProfessions["171"] and bobProfessions[171] == nil
		and bobProfessions["171"].recipes["2001"] and bobProfessions["171"].recipes[2001] == nil)
	check("Restore: a saved character is kept", characters["Ann-Realm"].meta.level == 70)
	check("Restore: saved holdings are kept", inventory.holdings["Ann-Realm"].bags[2589] == 1)
	local bob = inventory.holdings["Bob-Realm"]
	check("Restore: holdings of a character without any, by item number", bob and bob.bags[2589] == 4 and bob.bank[2770] == 20
		and bob.bags["2589"] == nil and bob.name == "Bob")
	check("Restore: warband bank", inventory.warbandBank and inventory.warbandBank.bank[774] == 3)
	local events = inventory.ledger.events
	check("Restore: ledger events deduplicated, fractional times to the millisecond", #events == 4, #events)
	check("Restore: ledger events in time order", events[1].ts == 5 and events[2].ts == 20 and events[3].ts == 30)
	local annIncome = inventory.ledger.income["Ann-Realm"]
	check("Restore: the larger income of a day is kept", annIncome[19000].auction.gain == 999)
	check("Restore: missing income days added by day number", annIncome[19001] and annIncome["19001"] == nil
		and inventory.ledger.income["Bob-Realm"][19002] ~= nil)
	local log = inventory.salvageLog
	check("Restore: salvage log deduplicated", #log == 2 and log[1].r[774] == 1)
	check("Restore: salvage entry by item number", log[2].r[818] == 2 and log[2].p[818] == 40)
	check("Restore: one chat line", #pe.messages == 1 and pe.messages[1]:find("1 characters, 2 holdings, 2 ledger entries, 3 income days, 1 salvage", 1, true),
		pe.messages[1])
	pe:ApplyPersonalRestore()
	check("Restore: merged once", #pe.messages == 1 and #events == 4)
	check("Restore: export time remembered", TradewrightDataDB.personalApplied.retail == 1700000000)
end

do
	loadDataAddon({ { "personal", "forever", 1700000000, RESTORE } })
	local pe = newPe(false)
	local files = savedFiles()
	pe.professionsDb, pe.inventoryDb = files.professions, files.inventory
	function pe:InitLedger() return self.inventoryDb.ledger end
	pe:ApplyPersonalRestore()
	check("Restore: another game version's data is left alone", #pe.messages == 0 and files.professions.characters["Bob-Realm"] == nil)
end

-- Sync between computers: a "replace" restore replaces the characters it holds; the ledger stays a union.
do
	local replaceRestore = {
		mode = "replace",
		characters = { ["Ann-Realm"] = { meta = { level = 80 }, professions = { [164] = {}, [171] = {} } } },
		holdings = { ["Ann-Realm"] = { bags = { ["2770"] = 7 } } },
		warbandBank = { bank = { ["774"] = 9 } },
		ledger = { events = {
			{ characterKey = "Ann-Realm", ts = 1764851234.567, kind = "mail", itemID = 2589, quantity = 3 },
			{ characterKey = "Ann-Realm", ts = 40, kind = "sale", itemID = 2770, quantity = 1 },
		} },
	}
	loadDataAddon({ { "personal", "retail", 1700000000, replaceRestore } })
	local pe = newPe(false)
	local files = savedFiles()
	files.professions.characters["Dan-Realm"] = { meta = { level = 10 } }
	files.professions.characters["Ann-Realm"] = {
		meta = { level = 70, build = { interfaceVersion = 120005 } }, recipeCooldowns = { [5] = 9 },
		professions = { ["164"] = { skillLineID = 164, recipes = { ["2001"] = { learned = true } } } },
	}
	files.inventory.warbandBank = { bank = { [774] = 1 } }
	pe.professionsDb, pe.inventoryDb = files.professions, files.inventory
	function pe:InitLedger() return self.inventoryDb.ledger end
	pe:ApplyPersonalRestore()
	local characters, inventory = files.professions.characters, files.inventory
	local ann = characters["Ann-Realm"]
	check("Replace: the character's details are the restore's", ann.meta.level == 80)
	check("Replace: a profession saved here keeps its recipes", ann.professions["164"].recipes["2001"].learned == true)
	check("Replace: a profession only the restore has is added", ann.professions["171"] ~= nil)
	check("Replace: what only this computer saved stays", ann.meta.build.interfaceVersion == 120005 and ann.recipeCooldowns[5] == 9)
	check("Replace: the character's holdings are the restore's", inventory.holdings["Ann-Realm"].bags[2770] == 7
		and inventory.holdings["Ann-Realm"].bags[2589] == nil)
	check("Replace: the warband bank is the restore's", inventory.warbandBank.bank[774] == 9)
	check("Replace: characters the restore lacks stay", characters["Dan-Realm"].meta.level == 10)
	check("Replace: the ledger stays a union, deduplicated", #inventory.ledger.events == 3, #inventory.ledger.events)
end

-- Syncing combines both computers: the holdings seen last win, repeated events are kept, twice is the same as once.
do
	local pe = {}
	load(pe, "/src/util/Tradewright_PersonalRestoreLogic.lua")
	local function event() return { characterKey = "Ann-Realm", ts = 50, kind = "sell", itemID = 1, quantity = 1 } end
	local saved = { characters = {}, ledger = { events = { event() } }, inventory = {
		holdings = {
			Here = { seenAt = 200, bags = { [1] = 1 }, bank = { [5] = 1 }, bankSeenAt = 100 },
			There = { seenAt = 100, bags = { [1] = 1 }, bank = { [5] = 1 }, bankSeenAt = 90 },
			Bank = { seenAt = 100, bags = {}, bank = { [5] = 1 }, bankSeenAt = 90 },
			NewHere = { seenAt = 200, bags = { [1] = 1 }, bank = {} },
		},
		warbandBank = { bank = { [7] = 1 }, bankSeenAt = 999 },
	} }
	local function other(bank) return { seenAt = 150, bags = { ["2"] = 2 }, bank = bank } end
	local restore = { mode = "replace", warbandBank = { bank = { ["7"] = 2 } },
		holdings = { Here = other({}), There = other({ ["6"] = 3 }), Bank = other({}), NewHere = other({ ["6"] = 3 }) },
		ledger = { events = { event(), event(), event() } } }
	local logic = pe.PersonalRestoreLogic
	logic.Merge(saved, restore)
	local held = saved.inventory.holdings
	check("Sync: newer holdings of this computer stay", held.Here.bags[1] == 1 and held.Here.bags[2] == nil and not held.Here.fromSync)
	check("Sync: newer holdings of the other computer win", held.There.bags[2] == 2 and held.There.bags[1] == nil
		and held.There.bank[6] == 3 and held.There.fromSync)
	check("Sync: an empty bank replaces nothing", held.Bank.bags[2] == 2 and held.Bank.bank[5] == 1 and held.Bank.bankSeenAt == 90)
	check("Sync: a bank never opened here is taken", held.NewHere.bags[1] == 1 and held.NewHere.bank[6] == 3)
	check("Sync: a warband bank seen later here stays", saved.inventory.warbandBank.bank[7] == 1)
	check("Sync: repeated sales are all kept", #saved.ledger.events == 3, #saved.ledger.events)
	logic.Merge(saved, restore)
	check("Sync: merging again adds nothing", #saved.ledger.events == 3)
	local function vendored(quantity)
		return { characterKey = "Ann-Realm", ts = 60, kind = "vendor", itemID = 3, quantity = quantity, totalCopper = quantity * 2 }
	end
	saved.ledger.events[4] = vendored(10)
	logic.Merge(saved, { mode = "merge", ledger = { events = { vendored(5), vendored(10) } } })
	check("Sync: earlier uploads of a growing vendor sale are not added", #saved.ledger.events == 4)
	logic.Merge(saved, { mode = "merge", ledger = { events = { vendored(5), vendored(12) } } })
	check("Sync: a vendor sale grown on the other computer is raised", #saved.ledger.events == 4
		and saved.ledger.events[4].quantity == 12 and saved.ledger.events[4].totalCopper == 24)
	saved.inventory.warbandBank.bankSeenAt = 10
	logic.Merge(saved, restore)
	check("Sync: a warband bank seen later there wins", saved.inventory.warbandBank.bank[7] == 2)
	restore.mode = "merge"
	restore.holdings.Here = { seenAt = 150, bankSeenAt = 140, bags = {}, bank = { ["6"] = 8 } }
	restore.holdings.There = { seenAt = 160, bankSeenAt = 80, bags = { ["3"] = 1 }, bank = { ["9"] = 9 } }
	held.There.bankSeenAt = 90
	logic.Merge(saved, restore)
	held = saved.inventory.holdings
	check("Sync: a bank opened later there wins over newer bags here", held.Here.bags[1] == 1 and held.Here.bank[6] == 8)
	check("Sync: a bank opened later here stays with newer bags there", held.There.bags[3] == 1 and held.There.bank[9] == nil)
end

-- The inventory windows show a character synced from another computer from its holdings.
do
	local pe = { inventoryDb = { warbandBank = { bank = { [7] = 4 } }, holdings = {
		["Ann-Realm"] = { bags = { [1] = 2 }, bank = { [1] = 3 } },
		["Bob-Realm"] = { bags = { [2] = 9 }, bank = {} },
	} } }
	function pe:GetCharacterKey() return "Ann-Realm" end
	local createFrame = _G.CreateFrame
	_G.CreateFrame = function() return { SetScript = function() end, RegisterEvent = function() end } end
	load(pe, "/../Tradewright_Inventory/src/modules/Tradewright_Holdings.lua")
	_G.CreateFrame = createFrame
	local ann = pe:GetInventorySnapshot("Ann-Realm", { inventorySnapshot = { items = {} } })
	check("Inventory: an empty snapshot shows the holdings", ann.items["1"].total == 5 and ann.items["7"].warband == 4
		and ann.itemTypesWithStock == 2 and ann.totalQuantity == 9)
	local scanned = { inventorySnapshot = { items = { ["2"] = { total = 1 } } } }
	check("Inventory: a snapshot scanned here is used", pe:GetInventoryEntry("Bob-Realm", scanned, 2).total == 1)
	pe.inventoryDb.holdings["Bob-Realm"].fromSync = true
	check("Inventory: newer synced holdings win over it", pe:GetInventoryEntry("Bob-Realm", scanned, 2).total == 9)
	check("Inventory: the warband bank counts once", pe:GetInventoryEntry("Bob-Realm", scanned, 7) == nil)
end

-- A new alt of the same account (not in the restore, but Ann's saved data is) merges it.
do
	loadDataAddon({ { "personal", "retail", 1700000000, RESTORE } })
	local pe = newPe(false)
	pe.characterKey = "Zed-Realm"
	local files = savedFiles()
	pe.professionsDb, pe.inventoryDb = files.professions, files.inventory
	function pe:InitLedger() return self.inventoryDb.ledger end
	pe:ApplyPersonalRestore()
	check("Restore: a new alt of the account merges it", #pe.messages == 1 and files.professions.characters["Bob-Realm"] ~= nil)
	check("Restore: a new alt marks it applied", TradewrightData.GetPersonal("retail") == nil)
end

-- The install's data addon is shared by every WoW account: another account's restore is left for it.
do
	loadDataAddon({ { "personal", "retail", 1700000000, RESTORE } })
	local pe = newPe(false)
	pe.characterKey = "Zed-Realm"
	local files = savedFiles()
	files.professions.characters = { ["Yan-Realm"] = { meta = { level = 5 } } }
	files.inventory.holdings = { ["Yan-Realm"] = { bags = {} } }
	pe.professionsDb, pe.inventoryDb = files.professions, files.inventory
	function pe:InitLedger() return self.inventoryDb.ledger end
	pe:ApplyPersonalRestore()
	check("Restore: another account merges nothing", #pe.messages == 0 and files.professions.characters["Bob-Realm"] == nil)
	check("Restore: another account does not mark it applied", TradewrightData.GetPersonal("retail") == RESTORE)
end

-- The personal file as the backend writes it: lists filled in chunks, then one Load.
do
	local personalFile = table.concat({
		"do local d = { characters = {}, holdings = {}, ledger = { events = {}, income = {} }, salvageLog = {} }",
		";(function(t) t[\"Ann-Realm\"] = { meta = { level = 70 } } t[\"Cid-Realm\"] = { professions = { [164] = {} } } end)(d.characters)",
		";(function(t) t[#t + 1] = { characterKey = \"Cid-Realm\", ts = 100.25, kind = \"sale\", itemID = 1, quantity = 1 } end)(d.ledger.events)",
		";(function(t) t[#t + 1] = { characterKey = \"Cid-Realm\", ts = 200, kind = \"buy\", itemID = 2, quantity = 1 } end)(d.ledger.events)",
		";(function(t) t[\"Cid-Realm\"] = { [19003] = { vendor = { gain = 4 } } } end)(d.ledger.income)",
		" TradewrightData.Load(\"personal\", \"retail\", 1700000700, d) end",
	})
	loadDataAddon({})
	local chunk, err = loadstring(personalFile)
	check("Personal file: compiles", chunk ~= nil, err)
	check("Personal file: loads", chunk and pcall(chunk))
	local pe = newPe(false)
	local files = savedFiles()
	pe.professionsDb, pe.inventoryDb = files.professions, files.inventory
	function pe:InitLedger() return self.inventoryDb.ledger end
	pe:ApplyPersonalRestore()
	local ledger = files.inventory.ledger
	check("Personal file: merged in chunks", files.professions.characters["Cid-Realm"].professions["164"] ~= nil
		and #ledger.events == 4 and ledger.income["Cid-Realm"][19003] ~= nil, #ledger.events)
	check("Personal file: applied once", TradewrightData.GetPersonal("retail") == nil)
end

-- The app's daily prices: unpacked per house (several calls merge), read through aliases and the
-- item-id fallback, merged into an item's days where the player has none, own days winning.
do
	local DAY = 24 * 3600
	loadDataAddon({ { "history", "3:1403", 1, "25,20762:700|20763:800;2589,20763:50" }, { "history", "3:1403", 1, "2770,20760:9" } })
	TradewrightData.Alias(REALM, "3:1403")
	local days = TradewrightData.GetHistory(REALM, "25:415:0:0")
	check("History: days by day start, through alias and item id", days and days[20762 * DAY] == 700 and days[20763 * DAY] == 800)
	check("History: later call of the same house", (TradewrightData.GetHistory("3:1403", 2770) or {})[20760 * DAY] == 9)
	check("History: other house is nil", TradewrightData.GetHistory("9:9", 25) == nil)

	-- The app writes a house's recent days first, then its rollup days: they add up per item and day,
	-- the later call's price of a day winning.
	loadDataAddon({ { "history", "3:1403", 2, "25,20763:850|20764:900" }, { "history", "3:1403", 1, "25,20762:700|20763:800" } })
	local split = TradewrightData.GetHistory("3:1403", 25) or {}
	check("History: recent and rollup calls add up per day, the later wins",
		split[20762 * DAY] == 700 and split[20763 * DAY] == 800 and split[20764 * DAY] == 900)
	loadDataAddon({ { "history", "3:1403", 1, "25,20762:700|20763:800;2589,20763:50" }, { "history", "3:1403", 1, "2770,20760:9" } })
	TradewrightData.Alias(REALM, "3:1403")
	local pe = newPe(false)
	check("History: by listing key", (pe:GetServerPriceDays(REALM .. ":2589") or {})[20763 * DAY] == 50)

	local SDL = pe.ServerDataLogic
	local own = { [20763 * DAY] = { p = 1 } }
	SDL.AddServerDays(own, days, 20762 * DAY)
	check("Merge: own day wins", own[20763 * DAY].p == 1 and not own[20763 * DAY].server)
	check("Merge: missing day from the server", own[20762 * DAY].p == 700 and own[20762 * DAY].server)
	check("Merge: before fromTs left out", SDL.AddServerDays({}, days, 20763 * DAY)[20762 * DAY] == nil)
	local sells = SDL.SellsFromRow({ soldPerDay = 12.5 })
	check("Sells: server row", sells and sells.perDay == 12.5 and sells.confidence == "server")
	check("Sells: none without row", SDL.SellsFromRow(nil) == nil and SDL.SellsFromRow({}) == nil)
end

-- A full scan saves commodities under the realm (or house) key; the server has them in the
-- commodity market, so a realm key falls back there.
do
	local SDL = newPe(false).ServerDataLogic
	local function fallback(marketKey, itemKey)
		local key, id = SDL.CommodityFallback(marketKey, itemKey)
		return tostring(key) .. "|" .. tostring(id)
	end
	check("Fallback: retail realm to region", fallback("3:1403", "242725") == "3|242725")
	check("Fallback: Forever house to its commodities", fallback(HOUSE_KEY, "2770:0:0:0") == HOUSE_KEY .. ":c|2770")
	check("Fallback: region market has none", fallback("3", "1") == "nil|nil")
	loadDataAddon({ { "market", "3", 1, "242725,697500,1704,770934,148,48870" }, { "history", "3", 1, "242725,20762:700" } })
	local pe = newPe(false)
	local row = pe:GetServerMarketRow(REALM .. ":242725")
	check("Fallback: realm-keyed commodity finds the region row", row and row.usualPrice == 770934)
	check("Fallback: and its history", (pe:GetServerPriceDays(REALM .. ":242725") or {})[20762 * 86400] == 700)
end

-- At login the player hears when this house's server prices are missing or old, and nothing without the addon.
do
	local SDL = newPe(false).ServerDataLogic
	local now, DAY = 1000000000, 24 * 3600
	check("Freshness: missing", SDL.Freshness(nil, now) == "missing")
	check("Freshness: fresh", SDL.Freshness(now - DAY, now) == nil)
	local state, days = SDL.Freshness(now - 5 * DAY - 10, now)
	check("Freshness: stale in whole days", state == "stale" and days == 5, days)
	check("Newer than scan: app prices newer", SDL.NewerThanScan({ marketAt = now - 600 }, now - DAY) == now - 600)
	check("Newer than scan: no scan yet", SDL.NewerThanScan({ marketAt = now - 600 }, nil) == now - 600)
	check("Newer than scan: own scan newer", SDL.NewerThanScan({ marketAt = now - DAY }, now - 600) == nil)
	check("Newer than scan: stale app prices", SDL.NewerThanScan({ marketAt = now - 600, state = "stale" }, nil) == nil)
	check("Newer than scan: no data addon", SDL.NewerThanScan(nil, nil) == nil)

	_G.time = function() return now end
	_G.TradewrightData = nil
	local pe = newPe(false)
	pe:WarnStaleServerData()
	check("Stale: silent without the addon", #pe.messages == 0)
	loadDataAddon({ { "market", "9:999", now, "" } })
	pe = newPe(false)
	pe:WarnStaleServerData()
	check("Stale: other house only counts as missing", pe.messages[1] and pe.messages[1]:find("no prices") ~= nil)
	loadDataAddon({ { "market", REALM, now - 10 * DAY, "" }, { "market", "3", now - 4 * DAY, "" } })
	pe = newPe(false)
	pe:WarnStaleServerData()
	check("Stale: newest of realm and commodities", pe.messages[1] and pe.messages[1]:find("4 days") ~= nil, pe.messages[1])
	loadDataAddon({ { "market", HOUSE_KEY, now - DAY, "" } })
	pe = newPe(true)
	pe:WarnStaleServerData()
	check("Stale: fresh Forever house is silent", #pe.messages == 0)
end

-- ---------- Listings for the views that list every item ----------
do
	local now = 2000000000
	_G.time = function() return now end
	loadDataAddon({
		{ "market", REALM, now - 600, "2589,1200,5,,,;2590,300,1,,,;2591,,0,800,,;82800:0:0:39,900,1,,,", now },
		{ "market", "3", now - 600, "4000,50,10,,,;2589,1,1,,,", now },
	})
	local pe, own, scanAt = newPe(false), { [REALM .. ":2590"] = { p = 250, t = now - 60 } }, nil
	function pe:BuildAuctionStorageKey(itemID, scope, itemKey) -- luacheck: ignore 212
		return scope == "commodity" and "3:" .. itemID or REALM .. ":" .. (itemKey or itemID)
	end
	local state = { auctionDataRevision = 1 }
	local auction = { snapshot = { items = own, commodities = {} }, indexes = { byItemID = {} } }
	function pe:GetState() return state end -- luacheck: ignore 212
	function pe:InitAuctionDB() return auction end -- luacheck: ignore 212
	function pe:GetCurrentMarketRows(rows) return rows end -- luacheck: ignore 212
	function pe:GetLastFullAuctionScanAt() return scanAt end -- luacheck: ignore 212
	local _, items = pe:GetMarketListings()
	check("Listings: kept while nothing changed", select(2, pe:GetMarketListings()) == items)
	check("Listings: an item never scanned", (items[REALM .. ":2589"] or {}).p == 1200)
	check("Listings: a commodity under its item key", (items[REALM .. ":4000"] or {}).p == 50)
	check("Listings: a battle pet", (items[REALM .. ":82800:0:0:39"] or {}).p == 900)
	check("Listings: none for an item nobody sells", items[REALM .. ":2591"] == nil)
	check("Listings: the player's newer price stays", items[REALM .. ":2590"].p == 250)
	own[REALM .. ":2590"].t = now - 900
	state.auctionDataRevision = 2 -- as saving a scanned price does
	_, items = pe:GetMarketListings()
	check("Listings: the server's newer price wins", items[REALM .. ":2590"].p == 300)
	auction.indexes.byItemID = {} -- as removing listings does
	check("Listings: built again after listings were removed", select(2, pe:GetMarketListings()) ~= items)
	check("Listings: nothing goes into the saved data", own[REALM .. ":2589"] == nil and own[REALM .. ":2590"].p == 250)

	local at, fromApp = pe:GetLatestPricesAt()
	check("Prices: from the app without a full scan", at == now - 600 and fromApp)
	scanAt = now - 60
	at, fromApp = pe:GetLatestPricesAt()
	check("Prices: a newer full scan", at == now - 60 and not fromApp)
	_G.TradewrightData, scanAt = nil, nil
	check("Prices: neither", pe:GetLatestPricesAt() == nil)
end

-- ---------- Hourly prices ----------
do
	local HOUR = 3600
	local base = 555000
	local now = base * HOUR + 1800
	loadDataAddon({
		{ "hours", REALM, now, "12589," .. base .. ":9:9;2589," .. (base - 48) .. ":70:1|" .. (base - 3) .. "-" .. (base - 2) .. ":80:4|" .. base .. "::5" },
		{ "hours", REALM, now, "82800:0:0:39," .. base .. ":900:1" },
		{ "hours", "3", now, "4000," .. base .. ":50:10" },
	})
	local pe = newPe(false)
	function pe:Now() return now end -- luacheck: ignore 212
	local hours = TradewrightData.GetHours(REALM, "2589")
	check("Hours: not a longer id's row", hours[base * HOUR].price == 80 and hours[base * HOUR].quantity == 5)
	check("Hours: a run covers its hours only", hours[(base - 3) * HOUR].price == 80 and hours[(base - 2) * HOUR].quantity == 4
		and hours[(base - 1) * HOUR] == nil)
	check("Hours: a battle pet, a full item key, none", TradewrightData.GetHours(REALM, "82800:0:0:39") and TradewrightData.GetHours(REALM, "2589:71:0:0")
		and TradewrightData.GetHours(REALM, "9") == nil)
	local own = { [base * HOUR] = { l = 60, q = 2 } }
	local merged = pe:MergeServerHours(own, REALM .. ":2589")
	check("Hours: own scan wins", merged[base * HOUR].l == 60)
	check("Hours: the server fills the rest, marked", merged[(base - 2) * HOUR].l == 80 and merged[(base - 2) * HOUR].server)
	check("Hours: nothing older than 48 hours", merged[(base - 48) * HOUR] == nil)
	check("Hours: own data unchanged", own[(base - 2) * HOUR] == nil)
	check("Hours: a commodity's realm key", pe:MergeServerHours(nil, REALM .. ":4000")[base * HOUR].l == 50)
	_G.TradewrightData = nil
	check("Hours: own only without the data addon", pe:MergeServerHours(own, REALM .. ":2589") == own)
end

-- ---------- The window footer's status ----------
do
	local DAY = 24 * 3600
	local now = 2000000000
	_G.time = function() return now end
	_G.TradewrightData = nil
	check("Status: nil without the data addon", newPe(false):GetServerDataStatus() == nil)
	loadDataAddon({ { "market", "9:999", now, "" } })
	local status = newPe(false):GetServerDataStatus()
	check("Status: missing for another house", status and status.state == "missing" and status.marketAt == nil)
	loadDataAddon({
		{ "market", REALM, now - 600, "" },
		{ "history", REALM, now - 7200, "2589,1:1" },
		{ "history", REALM, now - 3600, "2590,1:1" },
		{ "market", "3", now - DAY, "" },
	})
	status = newPe(false):GetServerDataStatus()
	check("Status: newest prices and history of the house", status and status.state == nil
		and status.marketAt == now - 600 and status.historyAt == now - 3600, status and status.historyAt)
	loadDataAddon({ { "market", REALM, now - 5 * DAY, "" } })
	status = newPe(false):GetServerDataStatus()
	check("Status: stale with its days, no history", status and status.state == "stale" and status.days == 5 and status.historyAt == nil)
	loadDataAddon({ { "market", REALM, now - 600, "", now + 1800 }, { "market", "3", now - 600, "" } })
	status = newPe(false):GetServerDataStatus()
	check("Status: the next update from the market file", status and status.nextAt == now + 1800, status and status.nextAt)
	loadDataAddon({ { "market", REALM, now - 600, "", now + 300 }, { "market", "3", now - 600, "", now + 3000 } })
	check("Status: the later next update of realm and commodities", newPe(false):GetServerDataStatus().nextAt == now + 3000)
	loadDataAddon({ { "market", REALM, now - 600, "" } })
	check("Status: an old market file has no next update", newPe(false):GetServerDataStatus().nextAt == nil)

	local SDL = newPe(false).ServerDataLogic
	local grace = SDL.DUE_GRACE_SECONDS
	local kind, seconds = SDL.NextData(now + 1800, now)
	check("Next: in 30 min", kind == "next" and seconds == 1800)
	kind, seconds = SDL.NextData(now - 60, now)
	check("Next: within the grace it is any minute now", kind == "next" and seconds == 0)
	kind, seconds = SDL.NextData(now - grace - 60, now)
	check("Next: due after the grace, with the time since it was expected", kind == "due" and seconds == grace + 60)
	check("Next: nothing without a time", SDL.NextData(nil, now) == nil)
end

-- Faction-only stubs from a website restore get this client's build; characters that already have one keep it.
do
	local pe = {
		db = {
			characters = {
				["Ann-Realm"] = { meta = { faction = "Alliance" } },
				["Bob-Realm"] = { meta = { faction = "Horde", build = { interfaceVersion = 120005 } } },
				["NoMeta-Realm"] = { professions = {} },
			},
		},
	}
	function pe:GetBuildMetadata()
		return { interfaceVersion = 120107, version = "12.1.7", project = 1 }
	end
	load(pe, "/src/core/Tradewright_Data.lua")
	pe:StampMissingCharacterBuilds()
	local characters = pe.db.characters
	check("Stamp builds: a faction-only stub gets this client's build",
		characters["Ann-Realm"].meta.build.interfaceVersion == 120107)
	check("Stamp builds: an existing build is left alone",
		characters["Bob-Realm"].meta.build.interfaceVersion == 120005)
	check("Stamp builds: a character with no meta table gets one",
		characters["NoMeta-Realm"].meta.build.interfaceVersion == 120107)
end

if failed > 0 then
	print(failed .. " server data check(s) failed")
	os.exit(1)
end
print("All server data checks passed")
