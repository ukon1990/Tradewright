-- Tradewright Data: data the Tradewright desktop app writes into this folder, for the other
-- Tradewright addons to read. It has no window and needs none of them.
--
-- The three data files call TradewrightData.Load once per entry:
--   Data_Market.lua     Load("market", marketKey, updatedAt, rows, nextUpdate)  one call per auction house
--   Data_History.lua    Load("history", marketKey, updatedAt, rows)       daily prices, one or more calls per house
--   Data_Community.lua  Load("community", gameVersion, updatedAt, store)  sightings of all players
--                       Load("recipes", gameVersion, updatedAt, { p = professions, r = recipes })  recipe catalogue
--   Data_Personal.lua   Load("personal", gameVersion, exportedAt, data)   a restore of the player's own data
--   Data_Cart.lua       Load("cart", gameVersion, updatedAt, { carts = { … } })  the player's carts on the website
-- The files are written by the app, so anything in them may be missing or malformed: a call this file
-- cannot use is ignored, and nothing here raises an error.
--
-- A market house's rows arrive as one packed string, which keeps the file far below the limit of
-- constants the game loads in one file: rows split by ";", fields by ",":
--   <itemKey>,<minBuyout>,<quantity>,<usualPrice>,<saleRatePermille>,<soldPerDayHundredths>
-- An empty field is unknown. A house is unpacked the first time someone asks for one of its items.
-- The server writes bare item ids (battle pets "<itemID>:0:0:<speciesID>"), the addon's item keys
-- may carry an item level and suffix, so a full key falls back to the server's.
-- Retail prices are per connected realm while the addon keys them by its own realm id: a market file
-- names every realm of the house with TradewrightData.Alias("<region>:<realmID>", "<region>:<connectedRealmID>").

-- A house's daily prices arrive the same way, rows "<itemKey>,<day>:<price>|<day>:<price>|…" where
-- day counts days since 1970-01-01 UTC; a house comes in several calls (its recent days, then the
-- days of the server's nightly rollup; a big house's split further), which add up per item and day.

-- A house's hourly prices of the last 48 hours are in Data_History.lua as well, Load("hours", …), rows
-- "<itemKey>,<hour>:<price>:<quantity>|…", oldest first, where hour counts hours since 1970-01-01 UTC.
-- "<first>-<last>" is a run of hours with the same figures; an empty price is the entry before's.
-- A row is only looked for when someone asks for its item, since unpacking a house would cost much memory.

-- The recipe catalogue arrives packed too, rows split by "\n", fields by tabs, unpacked on first read:
--   p: <professionID>\t<English name>            (base profession skill line, e.g. 164)
--   r: <recipeID>\t<professionID>\t<outputItemID>\t<outputQuantity>\t<reagents>\t<English name>
-- recipeID is the skillLineAbilityID the addon keys scanned recipes by; outputItemID 0 crafts no item;
-- reagents are "<itemID>:<quantity>" joined by ",", maybe none.

local markets = {} -- [marketKey] = { updatedAt, packed = rows text } until unpacked, then { updatedAt, rows }
local aliases = {} -- [marketKey] = the market key it reads
local histories = {} -- [marketKey] = { packed = { rows texts } } until unpacked, then { rows = { [itemKey] = days text or days } }
local hourly = {} -- [marketKey] = { texts = { rows text with ";" around it }, rows = { [itemKey] = hours, false when none } }
local communities = {} -- [gameVersion] = store
local personals = {} -- [gameVersion] = { data, exportedAt }
local carts = {} -- [gameVersion] = { data, updatedAt }
local recipeCatalogues = {} -- [gameVersion] = { updatedAt, packed = { p, r } } until unpacked, then { updatedAt, catalogue }
local anyLoaded = false

local function numberOrNil(text)
	return text ~= "" and tonumber(text) or nil
end

local function divided(text, by)
	local value = numberOrNil(text)
	return value and value / by or nil
end

-- One row, or nil when it has no item key. Prices are copper; the sale rate arrives in thousandths
-- and the sales a day in hundredths, so the file needs no decimal points.
local function unpackRow(rowText, updatedAt)
	local fields = {}
	for field in (rowText .. ","):gmatch("([^,]*),") do
		fields[#fields + 1] = field
	end
	local itemKey = fields[1]
	if not (itemKey and itemKey:match("^%d+[%d:]*$")) then
		return nil
	end
	return itemKey, {
		minBuyout = numberOrNil(fields[2] or ""),
		quantity = numberOrNil(fields[3] or ""),
		usualPrice = numberOrNil(fields[4] or ""),
		saleRate = divided(fields[5] or "", 1000),
		soldPerDay = divided(fields[6] or "", 100),
		updatedAt = updatedAt,
	}
end

-- Unpacking a big house takes tens of milliseconds. Asked from inside a coroutine (the Tradewright
-- addons' background work), it pauses every so many rows, so that work can spread it over frames.
-- Whoever asks meanwhile unpacks the house itself: the rows are only stored once complete.
local ROWS_BETWEEN_PAUSES = 100

local function pauseNow(count)
	if count % ROWS_BETWEEN_PAUSES == 0 and coroutine.running() then
		coroutine.yield()
	end
end

local function unpackHouse(house)
	local rows, count, packed = {}, 0, house.packed
	for rowText in packed:gmatch("[^;]+") do
		local itemKey, row = unpackRow(rowText, house.updatedAt)
		if itemKey then
			rows[itemKey] = row
		end
		count = count + 1
		pauseNow(count)
	end
	house.rows, house.packed = rows, nil
	return rows
end

-- The market behind `marketKey`, through its alias. Aliases may come before or after their house.
local function houseOf(marketKey)
	return markets[marketKey] or markets[aliases[marketKey]]
end

-- The key the server writes for an item key: "<itemID>", or "<itemID>:0:0:<speciesID>" for a battle pet.
local function serverItemKey(itemKey)
	local itemID, pet = itemKey:match("^(%d+):%d+:%d+:(%d+)$")
	if pet and pet ~= "0" then
		return itemID .. ":0:0:" .. pet
	end
	return itemKey:match("^%d+")
end

-- One item's days text as `{ [dayStartEpochSeconds] = price }`.
local function unpackDays(daysText)
	local days = {}
	for day, price in daysText:gmatch("(%d+):(%d+)") do
		days[tonumber(day) * 86400] = tonumber(price)
	end
	return days
end

local function unpackHistory(history)
	local rows, count = {}, 0
	for _, packed in ipairs(history.packed) do
		for itemKey, daysText in packed:gmatch("(%d[%d:]*),([^;]*)") do
			-- An item in several loads (the app writes a house's recent days, then its rollup days):
			-- its days add up, a later load's price of a day winning when they are unpacked.
			rows[itemKey] = rows[itemKey] and (rows[itemKey] .. "|" .. daysText) or daysText
			count = count + 1
			pauseNow(count)
		end
	end
	history.rows, history.packed = rows, nil
	return rows
end

-- One item's hours text as `{ [hourStartEpochSeconds] = { price, quantity } }`.
local function unpackHours(hoursText)
	local hours, price = {}, nil
	for first, last, priceText, quantity in hoursText:gmatch("(%d+)%-?(%d*):(%d*):(%d+)") do
		price = numberOrNil(priceText) or price
		first = tonumber(first)
		-- The server sends 48 hours; the cap keeps a malformed run from filling memory.
		for hour = first, math.min(tonumber(last) or first, first + 47) do
			hours[hour * 3600] = price and { price = price, quantity = tonumber(quantity) } or nil
		end
	end
	return hours
end

-- An item's hours in a house's packed rows, or false.
local function findHours(house, itemKey)
	for _, text in ipairs(house.texts) do
		local _, rowStart = text:find(";" .. itemKey .. ",", 1, true)
		if rowStart then
			return unpackHours(text:sub(rowStart + 1, text:find(";", rowStart, true) - 1))
		end
	end
	return false
end

local function unpackReagents(reagentsText)
	local reagents = {}
	for itemID, quantity in reagentsText:gmatch("(%d+):(%d+)") do
		reagents[#reagents + 1] = { itemId = tonumber(itemID), quantity = tonumber(quantity) }
	end
	return reagents
end

-- One recipe row, or nil when it is malformed.
local function unpackRecipe(rowText)
	local id, professionID, outputItemID, outputQuantity, reagentsText, name =
		rowText:match("^(%d+)\t(%d+)\t(%d+)\t(%d*)\t([^\t]*)\t([^\t\r]*)")
	if not id then
		return nil
	end
	return {
		id = tonumber(id),
		professionId = tonumber(professionID),
		outputItemId = outputItemID ~= "0" and tonumber(outputItemID) or nil,
		outputQty = tonumber(outputQuantity) or 1,
		reagents = unpackReagents(reagentsText),
		name = name,
	}
end

-- Lists the recipe under each item it uses; an item in two of its slots counts once, quantities added.
local function indexReagents(byReagent, recipe)
	for _, reagent in ipairs(recipe.reagents) do
		local uses = byReagent[reagent.itemId] or {}
		local last = uses[#uses]
		if last and last.recipe == recipe then
			last.quantity = last.quantity + reagent.quantity
		else
			uses[#uses + 1] = { recipe = recipe, quantity = reagent.quantity }
		end
		byReagent[reagent.itemId] = uses
	end
end

local function unpackCatalogue(packed)
	local catalogue = { professions = {}, byOutput = {}, byReagent = {} }
	for id, name in (type(packed.p) == "string" and packed.p or ""):gmatch("(%d+)\t([^\n\r]*)") do
		catalogue.professions[tonumber(id)] = name
	end
	for rowText in packed.r:gmatch("[^\n]+") do
		local recipe = unpackRecipe(rowText)
		if recipe then
			if recipe.outputItemId then
				local makers = catalogue.byOutput[recipe.outputItemId] or {}
				makers[#makers + 1] = recipe
				catalogue.byOutput[recipe.outputItemId] = makers
			end
			indexReagents(catalogue.byReagent, recipe)
		end
	end
	return catalogue
end

local loaders = {}

function loaders.history(key, updatedAt, payload)
	if type(payload) ~= "string" then
		return false
	end
	local history = histories[key] or { packed = {} }
	if not history.packed then
		return false
	end
	history.packed[#history.packed + 1] = payload
	history.updatedAt = math.max(history.updatedAt or 0, tonumber(updatedAt) or 0)
	histories[key] = history
	return true
end

function loaders.hours(key, _, payload)
	if type(payload) ~= "string" then
		return false
	end
	local house = hourly[key] or { texts = {}, rows = {} }
	house.texts[#house.texts + 1] = ";" .. payload .. ";"
	hourly[key] = house
	return true
end

function loaders.market(key, updatedAt, payload, nextUpdate)
	if type(payload) ~= "string" then
		return false
	end
	markets[key] = { updatedAt = updatedAt, packed = payload, nextUpdate = tonumber(nextUpdate) }
	return true
end

function loaders.community(key, _, payload)
	if type(payload) ~= "table" then
		return false
	end
	communities[key] = payload
	return true
end

function loaders.personal(key, exportedAt, payload)
	if type(payload) ~= "table" or not exportedAt then
		return false
	end
	personals[key] = { data = payload, exportedAt = exportedAt }
	return true
end

function loaders.cart(key, updatedAt, payload)
	if type(payload) ~= "table" or type(payload.carts) ~= "table" then
		return false
	end
	carts[key] = { data = payload, updatedAt = tonumber(updatedAt) }
	return true
end

function loaders.recipes(key, updatedAt, payload)
	if type(payload) ~= "table" or type(payload.r) ~= "string" then
		return false
	end
	recipeCatalogues[key] = { updatedAt = updatedAt, packed = payload }
	return true
end

local function savedApplied()
	if type(TradewrightDataDB) ~= "table" then
		TradewrightDataDB = {}
	end
	if type(TradewrightDataDB.personalApplied) ~= "table" then
		TradewrightDataDB.personalApplied = {}
	end
	return TradewrightDataDB.personalApplied
end

TradewrightData = {}

--- Used by the data files only. `key` is the market key or the game version ("retail", "forever"); a
--- market file's fifth argument is when the server expects the house's next snapshot.
function TradewrightData.Load(kind, key, updatedAt, payload, nextUpdate)
	local loader = loaders[kind]
	if not loader or type(key) ~= "string" then
		return
	end
	if loader(key, tonumber(updatedAt), payload, nextUpdate) then
		anyLoaded = true
	end
end

--- Used by the market file: GetMarket(fromKey, ...) reads the market `toKey`.
function TradewrightData.Alias(fromKey, toKey)
	if type(fromKey) == "string" and type(toKey) == "string" then
		aliases[fromKey] = toKey
	end
end

--- The market key `marketKey` reads through its alias: a retail realm's key gives its connected
--- realm's, which the website files carts under. Any other key comes back as it is.
function TradewrightData.ResolveMarketKey(marketKey)
	return aliases[marketKey] or marketKey
end

--- True when any data file brought data.
function TradewrightData.IsAvailable()
	return anyLoaded
end

--- One item on one market: `{ minBuyout, quantity, usualPrice, saleRate, soldPerDay, updatedAt }`
--- (any of them nil when unknown), or nil. The table is shared: read it, do not change it.
function TradewrightData.GetMarket(marketKey, itemKey)
	local house = houseOf(marketKey)
	if not house or itemKey == nil then
		return nil
	end
	local rows = house.rows or unpackHouse(house)
	itemKey = tostring(itemKey)
	return rows[itemKey] or rows[serverItemKey(itemKey) or ""]
end

--- Every item of one market, `{ [itemKey] = row }` with rows as GetMarket gives them, or nil. The
--- table is shared: read it, do not change it.
function TradewrightData.GetMarketRows(marketKey)
	local house = houseOf(marketKey)
	return house and (house.rows or unpackHouse(house))
end

--- When the server last updated a market's prices (epoch seconds), or nil.
function TradewrightData.GetMarketUpdatedAt(marketKey)
	local house = houseOf(marketKey)
	return house and house.updatedAt
end

--- When the server expects the market's next snapshot (epoch seconds), or nil.
function TradewrightData.GetMarketNextUpdate(marketKey)
	local house = houseOf(marketKey)
	return house and house.nextUpdate
end

--- When the server last wrote a market's price history (the newest of its calls), or nil.
function TradewrightData.GetHistoryUpdatedAt(marketKey)
	local history = histories[marketKey] or histories[aliases[marketKey]]
	return history and history.updatedAt and history.updatedAt > 0 and history.updatedAt or nil
end

--- One item's daily average prices on one market: `{ [dayStartEpochSeconds] = copper }` over the last
--- 30 days, or nil. Same aliases and item-id fallback as GetMarket. The table is shared: do not change it.
function TradewrightData.GetHistory(marketKey, itemKey)
	local history = histories[marketKey] or histories[aliases[marketKey]]
	if not history or itemKey == nil then
		return nil
	end
	local rows = history.rows or unpackHistory(history)
	itemKey = tostring(itemKey)
	local found = rows[itemKey] and itemKey or serverItemKey(itemKey)
	local days = found and rows[found]
	if type(days) == "string" then
		days = unpackDays(days)
		rows[found] = days
	end
	return days
end

--- One item's hourly prices on one market, `{ [hourStartEpochSeconds] = { price, quantity } }` over the
--- 48 hours before the app's data, or nil. Same aliases and item-id fallback as GetMarket. The table is
--- shared: do not change it.
function TradewrightData.GetHours(marketKey, itemKey)
	local house = hourly[marketKey] or hourly[aliases[marketKey]]
	local key = house and itemKey ~= nil and serverItemKey(tostring(itemKey))
	if not key then
		return nil
	end
	if house.rows[key] == nil then
		house.rows[key] = findHours(house, key)
	end
	return house.rows[key] or nil
end

--- Sightings of all players for a game version, in the shape of the addon's sightings store, or nil.
function TradewrightData.GetCommunity(gameVersion)
	return communities[gameVersion]
end

--- The player's own data restored from the website: the table and when it was exported. nil when
--- there is none, or once it has been merged (MarkPersonalApplied with that export time).
function TradewrightData.GetPersonal(gameVersion)
	local personal = personals[gameVersion]
	if not personal or savedApplied()[gameVersion] == personal.exportedAt then
		return nil
	end
	return personal.data, personal.exportedAt
end

--- Remembers that the restore exported at `exportedAt` was merged, so it is merged only once.
function TradewrightData.MarkPersonalApplied(gameVersion, exportedAt)
	if type(gameVersion) == "string" and tonumber(exportedAt) then
		savedApplied()[gameVersion] = tonumber(exportedAt)
	end
end

--- The player's carts on the website for a game version (`{ carts = { { marketKey, realmName,
--- updatedAt, groups, lines, removed } } }`, see the cart contract in the website's docs) and when the
--- app wrote them; nil when there are none. Read again at every login: the addon merges it by uid.
function TradewrightData.GetCart(gameVersion)
	local cart = carts[gameVersion]
	if not cart then
		return nil
	end
	return cart.data, cart.updatedAt
end

--- The server's recipe catalogue for a game version, or nil: `{ professions = { [professionID] =
--- English name }, byOutput = { [itemID] = { recipe, … } }, byReagent = { [itemID] = { { recipe,
--- quantity }, … } } }`, a recipe `{ id, professionId, outputItemId (nil when it crafts no item),
--- outputQty, reagents = { { itemId, quantity }, … }, name }`. Unpacked on the first call; the
--- tables are shared: read them, do not change them.
function TradewrightData.GetRecipes(gameVersion)
	local entry = recipeCatalogues[gameVersion]
	if not entry then
		return nil
	end
	if entry.packed then
		entry.catalogue, entry.packed = unpackCatalogue(entry.packed), nil
	end
	return entry.catalogue
end
